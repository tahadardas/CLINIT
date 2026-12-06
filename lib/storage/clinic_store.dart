import 'dart:convert';
import 'dart:io';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../domain/audit.dart';
import '../domain/canonical.dart';
import '../domain/license.dart';
import '../domain/models.dart';
import '../domain/rules.dart';
import '../services/auth_service.dart';
import '../services/device_identity.dart';
import 'database.dart';

part 'store_admin.dart';
part 'store_clinical.dart';
part 'store_finance.dart';
part 'store_orthopedics.dart';
part 'store_sync.dart';

/// Single source of truth for the clinic. Every mutating use case runs inside one
/// SQLite transaction together with its audit event and outbox operation.
class ClinicStore extends ChangeNotifier {
  ClinicStore({required this.database, required this.identity});

  final ClinicDatabase database;
  final DeviceIdentity identity;

  static const uuid = Uuid();
  static const minimumProtocolVersion = 1;
  static const protocolVersion = 1;

  String get newId => uuid.v4();
  String get now => DateTime.now().toUtc().toIso8601String();
  String get clinicId => getSetting('clinic_id') ?? '';
  String get clinicName => getSetting('clinic_name') ?? '';
  String get ownerName => getSetting('owner_name') ?? '';
  String get currency => getSetting('currency') ?? 'USD';
  String get reportingCurrency => getSetting('reporting_currency') ?? currency;
  String get reportingRate => getSetting('reporting_rate') ?? '1';
  int reportMinor(int ledgerMinor) =>
      MoneyRules.convertForDisplay(ledgerMinor, reportingRate);
  String get timezone => getSetting('timezone') ?? 'local';
  String get clinicSpecialty => getSetting('specialty') ?? 'all';
  String get activeSpecialty =>
      getSetting('active_specialty') ?? clinicSpecialty;
  int get policyVersion =>
      int.tryParse(getSetting('policy_version') ?? '1') ?? 1;
  bool get configured => clinicName.isNotEmpty;
  bool get syncEnabled => getSetting('sync_enabled') == '1';
  String get coordinatorDeviceId =>
      getSetting('coordinator_device_id') ?? identity.deviceId;
  bool get isCoordinator => coordinatorDeviceId == identity.deviceId;
  int get coordinatorEpoch =>
      int.tryParse(getSetting('coordinator_epoch') ?? '1') ?? 1;

  String _currentUserId = '';
  String _verifiedLicenseId = '';
  String _verifiedLicensePayload = '';
  String _verifiedLicenseSignature = '';
  String _verifiedLicenseIssuerKey = '';
  User? _currentUser;
  User? get currentUser => _currentUser;
  String get currentUserId => _currentUserId;
  String get currentRole => _currentUser?.role ?? '';
  bool get isOwner => currentRole == 'owner';
  bool get isLoggedIn => _currentUser != null;

  int _revision = 0;
  int get revision => _revision;
  void updated() {
    _revision++;
    notifyListeners();
  }

  static Future<ClinicStore> boot(
    DatabaseGateway gateway, {
    String? deviceName,
  }) async {
    final database = await ClinicDatabase.open(gateway);
    final name =
        deviceName ??
        (Platform.isWindows
            ? 'Windows — ${Platform.localHostname}'
            : Platform.isAndroid
            ? 'Android — جهاز العيادة'
            : 'جهاز العيادة');
    final identity = await DeviceIdentity.load(gateway, name: name);
    final store = ClinicStore(database: database, identity: identity);
    await store.verifyInstalledLicense();
    if (store.configured) store.registerSelfDevice();
    return store;
  }

  /// Test/boot helper for an already-open database.
  static ClinicStore attach(ClinicDatabase database, DeviceIdentity identity) =>
      ClinicStore(database: database, identity: identity);

  void close() => database.close();

  // ------------------------------------------------------------------ settings

  String? getSetting(String key) {
    final rows = database.query('SELECT v FROM settings WHERE k=?', [key]);
    return rows.isEmpty ? null : rows.first['v'] as String;
  }

  void setSetting(String key, String value) {
    database.execute(
      'INSERT INTO settings(k,v) VALUES(?,?) ON CONFLICT(k) DO UPDATE SET v=excluded.v',
      [key, value],
    );
    updated();
  }

  void setActiveSpecialty(String specialty) {
    setSetting('active_specialty', specialty);
  }

  bool isSpecialtyActive(String moduleId) {
    final active = activeSpecialty;
    return active == 'all' || active == 'multi' || active == moduleId;
  }

  // ------------------------------------------------------------------ session

  List<({String id, String name, String role})> get loginCandidates => database
      .query(
        'SELECT id,name,role FROM users WHERE active=1 ORDER BY created_at',
      )
      .map(
        (r) => (
          id: r['id'] as String,
          name: r['name'] as String,
          role: r['role'] as String,
        ),
      )
      .toList();

  Future<User> login(String userId, String password) async {
    final rows = database.query('SELECT * FROM users WHERE id=?', [userId]);
    if (rows.isEmpty) throw StateError('المستخدم غير موجود');
    final user = User.fromRow(rows.first);
    if (!user.active) throw StateError('هذا الحساب موقوف');
    if (user.isLocked) {
      throw StateError(
        'الحساب مقفل مؤقتاً بسبب محاولات فاشلة. حاول بعد ${DateFmt.time(user.lockedUntil!)}',
      );
    }
    final iterations =
        (rows.first['pass_iterations'] as num?)?.toInt() ??
        PasswordService.legacyIterations;
    final hash = await PasswordService.derive(
      password,
      rows.first['pass_salt'] as String,
      iterations: iterations,
    );
    if (!PasswordService.same(hash, rows.first['pass_hash'] as String)) {
      final attempts = user.failedAttempts + 1;
      final locked = attempts >= PasswordService.maxFailedAttempts
          ? DateTime.now()
                .add(const Duration(minutes: PasswordService.lockoutMinutes))
                .toUtc()
                .toIso8601String()
          : null;
      database.execute(
        'UPDATE users SET failed_attempts=?,locked_until=? WHERE id=?',
        [attempts, locked, userId],
      );
      audit('auth.failed', userId, details: 'attempts=$attempts');
      updated();
      throw StateError(
        locked == null
            ? 'كلمة المرور غير صحيحة'
            : 'تم قفل الحساب لمدة ${PasswordService.lockoutMinutes} دقيقة',
      );
    }
    database.execute(
      'UPDATE users SET failed_attempts=0,locked_until=NULL,last_login_at=? WHERE id=?',
      [now, userId],
    );
    _currentUserId = userId;
    _currentUser = User.fromRow(
      database.query('SELECT * FROM users WHERE id=?', [userId]).first,
    );
    audit('auth.login', userId);
    updated();
    return _currentUser!;
  }

  void logout() {
    if (_currentUserId.isNotEmpty) audit('auth.logout', _currentUserId);
    _currentUserId = '';
    _currentUser = null;
    updated();
  }

  bool can(String resource, String action, {String? userId}) {
    final id = userId ?? _currentUserId;
    if (id.isEmpty) return false;
    final rows = database.query(
      'SELECT role FROM users WHERE id=? AND active=1',
      [id],
    );
    if (rows.isEmpty) return false;
    final role = rows.first['role'] as String;
    final ov = database.query(
      'SELECT allowed FROM permission_overrides WHERE user_id=? AND resource=? AND action=?',
      [id, resource, action],
    );
    return AccessRules.permitted(
      role,
      resource,
      action,
      override: ov.isEmpty ? null : ov.first['allowed'] == 1,
    );
  }

  void require(String resource, String action) {
    if (!can(resource, action)) {
      throw StateError(
        'ليس لديك صلاحية: ${resources[resource] ?? resource} / $action',
      );
    }
  }

  bool get seesClinical => can('encounters', 'view');

  // ------------------------------------------------------------------ audit

  void audit(
    String event,
    String target, {
    String details = '',
    String? actor,
  }) {
    final rows = database.query(
      'SELECT hash FROM audit_events ORDER BY rowid DESC LIMIT 1',
    );
    final prev = rows.isEmpty
        ? AuditChain.genesis
        : rows.first['hash'] as String;
    final id = newId;
    final at = now;
    final actorId = actor ?? _currentUserId;
    final hash = AuditChain.compute(
      prevHash: prev,
      id: id,
      actorId: actorId,
      deviceId: identity.deviceId,
      event: event,
      targetId: target,
      createdAt: at,
      details: details,
    );
    database.execute(
      'INSERT INTO audit_events(id,actor_id,event,target_id,created_at,details,device_id,prev_hash,hash) VALUES(?,?,?,?,?,?,?,?,?)',
      [id, actorId, event, target, at, details, identity.deviceId, prev, hash],
    );
  }

  List<AuditEvent> auditEvents({int limit = 200, String? search}) {
    require('audit', 'view');
    final rows = database
        .query(
          'SELECT a.*,u.name AS actor_name FROM audit_events a LEFT JOIN users u ON u.id=a.actor_id ORDER BY a.rowid DESC LIMIT ?',
          [limit],
        )
        .map(AuditEvent.fromRow)
        .toList();
    if (search == null || search.trim().isEmpty) return rows;
    return rows
        .where(
          (e) =>
              ArabicSearch.matches(search, [e.event, e.details, e.actorName]),
        )
        .toList();
  }

  /// Returns null when the chain is intact.
  String? verifyAuditChain() {
    final rows = database.query('SELECT * FROM audit_events ORDER BY rowid');
    var prev = AuditChain.genesis;
    for (final raw in rows) {
      final id = raw['id'] as String;
      if (raw['prev_hash'] != prev) return 'انقطاع سلسلة التدقيق عند الحدث $id';
      final expected = AuditChain.compute(
        prevHash: prev,
        id: id,
        actorId: raw['actor_id'] as String,
        deviceId: raw['device_id'] as String? ?? '',
        event: raw['event'] as String,
        targetId: raw['target_id'] as String,
        createdAt: raw['created_at'] as String,
        details: raw['details'] as String? ?? '',
      );
      if (expected != raw['hash']) return 'تلاعب مكتشف في الحدث $id';
      prev = expected;
    }
    return null;
  }

  // ------------------------------------------------------------------ outbox

  void enqueueOperation({
    required String entity,
    required String entityId,
    required String action,
    required Map<String, Object?> payload,
    int baseVersion = 0,
  }) {
    final opId = newId;
    final envelope = <String, Object?>{
      'protocol_version': protocolVersion,
      'op_id': opId,
      'clinic_id': clinicId,
      'aggregate_type': entity,
      'aggregate_id': entityId,
      'action': action,
      'base_version': baseVersion,
      'actor_user_id': _currentUserId,
      'origin_device_id': identity.deviceId,
      'policy_version': policyVersion,
      'schema_version': ClinicDatabase.latestSchemaVersion,
      'coordinator_epoch': coordinatorEpoch,
      'created_at_utc': now,
      'payload': payload,
    };
    // Signature is attached asynchronously by sealPendingOperations().
    database.execute(
      'INSERT INTO outbox(id,entity,entity_id,action,created_at,delivery_state,payload,actor_id,device_id,policy_version,base_version) VALUES(?,?,?,?,?,?,?,?,?,?,?)',
      [
        opId,
        entity,
        entityId,
        action,
        now,
        'pending',
        canonicalJson(envelope),
        _currentUserId,
        identity.deviceId,
        policyVersion,
        baseVersion,
      ],
    );
  }

  /// Signs queued operations with the device key and appends them to the commit log.
  /// Safe to call repeatedly; the log is the ordered source peers replay from.
  Future<int> sealPendingOperations() async {
    final rows = database.query(
      "SELECT id,payload,signature FROM outbox WHERE delivery_state IN ('pending','failed') "
      "AND (signature='' OR id NOT IN (SELECT op_id FROM sync_log)) ORDER BY created_at LIMIT 1000",
    );
    for (final r in rows) {
      final opId = r['id'] as String;
      final payload = r['payload'] as String;
      var signature = r['signature'] as String;
      if (signature.isEmpty) {
        signature = await identity.sign(utf8.encode(payload));
        database.execute('UPDATE outbox SET signature=? WHERE id=?', [
          signature,
          opId,
        ]);
      }
      final wire = canonicalJson({
        ...jsonDecode(payload) as Map<String, Object?>,
        'signature': signature,
      });
      database.execute(
        'INSERT OR IGNORE INTO sync_log(op_id,envelope,committed_at,committed_by) VALUES(?,?,?,?)',
        [opId, wire, now, identity.deviceId],
      );
    }
    return rows.length;
  }

  List<Map<String, Object?>> pendingOperations({
    int limit = 500,
  }) => database.query(
    "SELECT * FROM outbox WHERE delivery_state IN ('pending','failed') ORDER BY created_at LIMIT ?",
    [limit],
  );

  int get pendingOperationCount =>
      (database
              .query(
                "SELECT COUNT(*) AS c FROM outbox WHERE delivery_state IN ('pending','failed')",
              )
              .first['c']
          as int);

  /// Critical rows a partition left unconfirmed. The UI must never report these as
  /// committed until the coordinator's confirmation operation arrives.
  int get pendingCommitCount {
    require('dashboard', 'view');
    var total = 0;
    for (final table in const [
      'appointments',
      'invoices',
      'payments',
      'refunds',
      'patients',
    ]) {
      final column = table == 'patients' ? 'registration_state' : 'commit_state';
      total += database.query(
        "SELECT COUNT(*) AS c FROM $table WHERE $column='pending'",
      ).first['c'] as int;
    }
    return total;
  }

  Map<String, Object?>? operationById(String opId) {
    final rows = database.query('SELECT * FROM outbox WHERE id=?', [opId]);
    return rows.isEmpty ? null : rows.first;
  }

  void markOperationSent(String opId, {String? error}) {
    database.execute(
      "UPDATE outbox SET delivery_state=?,sent_at=?,attempts=attempts+1,last_error=? WHERE id=?",
      [error == null ? 'sent' : 'failed', now, error ?? '', opId],
    );
  }

  void markEntityCommitted(String entity, String entityId) {
    if (entity == 'patient') {
      final existing = database.query('SELECT registration_state FROM patients WHERE id=?', [entityId]);
      if (existing.isEmpty) throw StateError('المريض غير موجود لتأكيد التسجيل');
      if (existing.single['registration_state'] == 'committed') return;
      if (!isCommercialLicensed &&
          totalPatientsCount >= ClinicStoreClinical.freeTierMaxPatients) {
        throw StateError('لا يمكن تأكيد تسجيل مريض فوق حد النسخة المجانية');
      }
      database.execute("UPDATE patients SET registration_state='committed' WHERE id=?", [entityId]);
      return;
    }
    final table = switch (entity) {
      'appointment' => 'appointments',
      'invoice' => 'invoices',
      'payment' => 'payments',
      'refund' => 'refunds',
      _ => null,
    };
    if (table == null) return;
    database.execute("UPDATE $table SET commit_state='committed' WHERE id=?", [
      entityId,
    ]);
    if (entity == 'payment' || entity == 'refund') {
      final rows = database.query('SELECT invoice_id FROM $table WHERE id=?', [
        entityId,
      ]);
      if (rows.isNotEmpty) {
        _recomputeInvoiceBalance(rows.first['invoice_id'] as String);
      }
    }
  }

  bool get hasRemotePeers =>
      (database.query(
            "SELECT COUNT(*) AS c FROM devices WHERE status='active' AND id!=?",
            [identity.deviceId],
          ).first['c']
          as int) >
      0;

  /// Only the elected coordinator (or a lone device) may commit critical rows.
  /// Everyone else keeps them pending until the coordinator confirms (REQ-SYN-005/011).
  bool get isCommitAuthority => !hasRemotePeers || isCoordinator;

  String initialCommitState() => isCommitAuthority ? 'committed' : 'pending';

  /// Short issuing-device namespace for human readable business numbers.
  String get deviceTag {
    final clean = identity.deviceId
        .replaceAll(RegExp(r'[^A-Za-z0-9]'), '')
        .toUpperCase();
    return clean.length <= 6 ? clean : clean.substring(clean.length - 6);
  }

  // Two partitions must never mint the same MRN/invoice/receipt, so the serial is
  // namespaced per issuing device as soon as the clinic has peers.
  String _numberHead(String prefix) =>
      hasRemotePeers ? '$prefix-$deviceTag-' : '$prefix-';

  String documentNumber(String prefix, int serial) =>
      '${_numberHead(prefix)}${serial.toString().padLeft(6, '0')}';

  int nextDocumentSerial(String table, String column, String prefix) {
    final head = _numberHead(prefix);
    final rows = database.query(
      'SELECT COALESCE(MAX(CAST(SUBSTR($column,?) AS INTEGER)),0) AS m FROM $table WHERE $column LIKE ?',
      [head.length + 1, '$head%'],
    );
    return (rows.first['m'] as int) + 1;
  }

  // ------------------------------------------------------------------ attachments

  Future<String> attachmentDirectory() async {
    final dir = Directory(
      '${File(database.path).parent.path}${Platform.pathSeparator}attachments',
    );
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir.path;
  }

  Future<SecretKey> get _attachmentKey async =>
      SecretKey(hexDecode(database.keyHex));

  static const int maxAttachmentBytes = 25 * 1024 * 1024;

  /// Desktop/test convenience: reads [filePath] and imports it through
  /// [addAttachmentBytes]. Android pickers must call [addAttachmentBytes] directly
  /// because content:// documents have no usable file path.
  Future<Map<String, Object?>> addAttachment({
    required String patientId,
    required String filePath,
  }) async {
    final file = File(filePath);
    if (!await file.exists()) throw StateError('الملف غير موجود');
    final size = await file.length();
    if (size > maxAttachmentBytes) throw StateError('حجم المرفق يتجاوز 25MB');
    final name = file.uri.pathSegments.isEmpty
        ? 'attachment'
        : file.uri.pathSegments.last;
    return addAttachmentBytes(
      patientId: patientId,
      filename: name,
      bytes: await file.readAsBytes(),
    );
  }

  /// Imports an attachment from in-memory bytes (picker bytes/stream), encrypting it
  /// into the attachment store. The ciphertext is written to a temp file and renamed,
  /// so a crash or app kill never leaves a truncated `<sha>.enc` that would later be
  /// mistaken for an existing, valid file.
  Future<Map<String, Object?>> addAttachmentBytes({
    required String patientId,
    required String filename,
    required List<int> bytes,
    String? mime,
    String category = 'clinical',
  }) async {
    if (!const {'clinical', 'administrative'}.contains(category)) {
      throw ArgumentError('تصنيف مرفق غير صالح');
    }
    final normalizedMime = (mime ?? _mimeFor(filename)).toLowerCase();
    if (category == 'administrative' &&
        (normalizedMime == 'application/dicom' ||
            filename.toLowerCase().endsWith('.dcm'))) {
      throw StateError('ملفات DICOM سريرية ولا يمكن تصنيفها إدارياً');
    }
    final createResource = _attachmentResource(category);
    if (!can(createResource, 'create')) {
      audit('attachment.add.denied', patientId);
      require(createResource, 'create');
    }
    if (bytes.isEmpty) throw StateError('الملف فارغ');
    if (bytes.length > maxAttachmentBytes) {
      throw StateError('حجم المرفق يتجاوز 25MB');
    }
    final safeName = _safeFilename(filename);
    final digest = await Sha256().hash(bytes);
    final sha = hexEncode(digest.bytes);
    final dir = await attachmentDirectory();
    final ref = '$sha.enc';
    final target = File('$dir${Platform.pathSeparator}$ref');
    var needsWrite = !await target.exists();
    if (!needsWrite && await target.length() < 28) {
      needsWrite = true; // repair truncated leftovers
    }
    if (needsWrite) {
      final box = await AesGcm.with256bits().encrypt(
        bytes,
        secretKey: await _attachmentKey,
      );
      final payload = <int>[...box.nonce, ...box.mac.bytes, ...box.cipherText];
      final tmp = File('${target.path}.$newId.tmp');
      await tmp.writeAsBytes(payload, flush: true);
      await tmp.rename(target.path);
    }
    final id = newId;
    database.transaction(() {
      database.execute(
        'INSERT INTO attachments(id,patient_id,filename,mime,sha256,size_bytes,storage_ref,created_by,created_at,category) VALUES(?,?,?,?,?,?,?,?,?,?)',
        [
          id,
          patientId,
          safeName,
          mime ?? _mimeFor(safeName),
          sha,
          bytes.length,
          ref,
          _currentUserId,
          now,
          category,
        ],
      );
      audit(
        'attachment.add',
        id,
        details: 'patient=$patientId bytes=${bytes.length}',
      );
    });
    updated();
    return {
      'id': id,
      'filename': safeName,
      'sha256': sha,
      'size_bytes': bytes.length,
    };
  }

  /// Strips directory components and control characters from picker-supplied names.
  String _safeFilename(String name) {
    var n = name
        .replaceAll('\\', '/')
        .split('/')
        .last
        .replaceAll(RegExp(r'[\u0000-\u001F]'), '')
        .trim();
    if (n.isEmpty) n = 'attachment';
    return n.length > 120 ? n.substring(n.length - 120) : n;
  }

  List<Map<String, Object?>> attachmentsFor(String patientId) {
    final clinical = can('attachments_clinical', 'view');
    final administrative = can('attachments_administrative', 'view');
    if (!clinical && !administrative) {
      audit('attachment.list.denied', patientId);
      throw StateError('ليس لديك صلاحية عرض المرفقات');
    }
    return database.query(
      'SELECT * FROM attachments WHERE patient_id=? AND category IN (${clinical ? "'clinical'" : "''"},${administrative ? "'administrative'" : "''"}) ORDER BY created_at DESC',
      [patientId],
    );
  }

  Future<List<int>> readAttachment(String id) async {
    return readAttachmentBytes(id);
  }

  Future<List<int>> readAttachmentForExport(String id) async {
    final rows = database.query('SELECT category FROM attachments WHERE id=?', [id]);
    if (rows.isEmpty) throw StateError('المرفق غير موجود');
    final resource = _attachmentResource(rows.single['category'] as String);
    if (!can(resource, 'export')) {
      audit('attachment.export.denied', id);
      require(resource, 'export');
    }
    final bytes = await readAttachmentBytes(id);
    audit('attachment.export.read', id);
    return bytes;
  }

  /// Decrypts and verifies an attachment for a clinically authorized user.
  Future<List<int>> readAttachmentBytes(String id) async {
    final rows = database.query('SELECT * FROM attachments WHERE id=?', [id]);
    if (rows.isEmpty) throw StateError('المرفق غير موجود');
    final resource = _attachmentResource(rows.first['category'] as String);
    if (!can(resource, 'view')) {
      audit('attachment.read.denied', id);
      require(resource, 'view');
    }
    final dir = await attachmentDirectory();
    final file = File(
      '$dir${Platform.pathSeparator}${rows.first['storage_ref']}',
    );
    if (!await file.exists()) throw StateError('ملف المرفق مفقود من التخزين');
    final payload = await file.readAsBytes();
    if (payload.length < 28) throw StateError('ملف المرفق تالف');
    final box = SecretBox(
      payload.sublist(28),
      nonce: payload.sublist(0, 12),
      mac: Mac(payload.sublist(12, 28)),
    );
    final bytes = await AesGcm.with256bits().decrypt(
      box,
      secretKey: await _attachmentKey,
    );
    final digest = await Sha256().hash(bytes);
    if (hexEncode(digest.bytes) != rows.first['sha256']) {
      throw StateError('بصمة المرفق غير مطابقة؛ الملف تالف');
    }
    audit('attachment.read', id);
    return bytes;
  }

  void deleteAttachment(String id) {
    final rows = database.query('SELECT category FROM attachments WHERE id=?', [id]);
    if (rows.isEmpty) return;
    final resource = _attachmentResource(rows.first['category'] as String);
    if (!can(resource, 'delete')) {
      audit('attachment.delete.denied', id);
      require(resource, 'delete');
    }
    database.transaction(() {
      database.execute('DELETE FROM attachments WHERE id=?', [id]);
      audit('attachment.delete', id);
    });
    updated();
  }

  String _attachmentResource(String category) => switch (category) {
    'clinical' => 'attachments_clinical',
    'administrative' => 'attachments_administrative',
    _ => throw StateError('تصنيف مرفق غير معروف'),
  };

  String _mimeFor(String name) {
    final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
    return switch (ext) {
      'png' => 'image/png',
      'jpg' || 'jpeg' => 'image/jpeg',
      'webp' => 'image/webp',
      'bmp' => 'image/bmp',
      'pdf' => 'application/pdf',
      'dcm' => 'application/dicom',
      'txt' => 'text/plain',
      _ => 'application/octet-stream',
    };
  }

  // ------------------------------------------------------------------ misc

  int count(String table) {
    const allowed = {
      'patients',
      'appointments',
      'dental_findings',
      'dental_procedures',
      'invoices',
      'encounters',
      'outbox',
      'payments',
      'devices',
      'sync_conflicts',
      'attachments',
    };
    if (!allowed.contains(table)) throw ArgumentError('table');
    return database.query('SELECT COUNT(*) AS c FROM $table').first['c'] as int;
  }
}
