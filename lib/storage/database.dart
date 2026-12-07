import '../clinical/form_engine.dart';
import 'dart:io';
import 'dart:math';
import 'package:sqlite3/sqlite3.dart';
import '../domain/audit.dart';
import '../domain/canonical.dart';

/// Platform adapter so the storage layer stays testable without Flutter plugins.
abstract class DatabaseGateway {
  Future<String> supportDirectory();
  Future<String?> readSecret(String key);
  Future<void> writeSecret(String key, String value);
}

class DatabaseKeys {
  DatabaseKeys._();
  static const dbKey = 'clinit_db_key_v2';
  static const restorePreviousKey = 'clinit_restore_previous_key_v1';
  static const deviceSeed = 'clinit_device_ed25519_seed_v1';
  static const deviceXSeed = 'clinit_device_x25519_seed_v1';
  static const driveToken = 'clinit_drive_token_v1';
}

/// Encrypted local database. Fails closed when the cipher engine is unavailable.
class ClinicDatabase {
  ClinicDatabase._(this.db, this.path, this.keyHex, this.schemaVersion);

  final Database db;
  final String path;
  final String keyHex;
  final int schemaVersion;

  static const latestSchemaVersion = 13;

  static String generateKeyHex() {
    final rng = Random.secure();
    return hexEncode(List<int>.generate(32, (_) => rng.nextInt(256)));
  }

  static Future<ClinicDatabase> open(DatabaseGateway gateway) async {
    final dir = Directory(await gateway.supportDirectory());
    if (!await dir.exists()) await dir.create(recursive: true);
    await recoverInterruptedRestore(gateway, dir);
    final path = '${dir.path}${Platform.pathSeparator}clinit.db';
    final exists = await File(path).exists();
    var key = await gateway.readSecret(DatabaseKeys.dbKey);
    if (exists && (key == null || key.isEmpty)) {
      throw StateError(
        'توجد قاعدة بيانات لكن مفتاح تشفيرها غير متاح. لا يجوز توليد مفتاح بديل؛ استخدم الاستعادة الآمنة.',
      );
    }
    if (key == null || key.isEmpty) {
      key = generateKeyHex();
      await gateway.writeSecret(DatabaseKeys.dbKey, key);
    }
    return openAt(path, key);
  }

  /// Recover the previous complete generation before opening any database.
  static Future<void> recoverInterruptedRestore(DatabaseGateway gateway, Directory dir) async {
    final marker = File('${dir.path}${Platform.pathSeparator}clinit_restore_pending');
    if (!await marker.exists()) return;
    final name = (await marker.readAsString()).trim();
    if (!RegExp(r'^clinit_stage_[A-Za-z0-9_]+$').hasMatch(name)) {
      throw StateError('علامة الاستعادة غير صالحة؛ توقفت حماية البيانات');
    }
    final stage = Directory('${dir.path}${Platform.pathSeparator}$name');
    final safety = File('${stage.path}${Platform.pathSeparator}safety.db');
    final oldAttachments = Directory('${stage.path}${Platform.pathSeparator}attachments_old');
    final liveDb = File('${dir.path}${Platform.pathSeparator}clinit.db');
    final attachments = Directory('${dir.path}${Platform.pathSeparator}attachments');
    final oldKey = await gateway.readSecret(DatabaseKeys.restorePreviousKey);
    if (!await safety.exists() || oldKey == null || oldKey.isEmpty) {
      throw StateError('مواد التراجع عن الاستعادة غير مكتملة؛ لا يجوز فتح قاعدة البيانات');
    }
    if (await oldAttachments.exists()) {
      if (await attachments.exists()) {
        await attachments.rename('${stage.path}${Platform.pathSeparator}attachments_interrupted_${DateTime.now().microsecondsSinceEpoch}');
      }
      await oldAttachments.rename(attachments.path);
    } else if (!await attachments.exists()) {
      throw StateError('مرفقات العيادة القديمة غير متاحة؛ توقفت الاستعادة الآمنة');
    }
    if (await liveDb.exists()) {
      await liveDb.rename('${stage.path}${Platform.pathSeparator}database_interrupted_${DateTime.now().microsecondsSinceEpoch}.db');
    }
    for (final suffix in ['-wal', '-shm']) {
      final sidecar = File('${liveDb.path}$suffix');
      if (await sidecar.exists()) await sidecar.delete();
    }
    await safety.copy(liveDb.path);
    await gateway.writeSecret(DatabaseKeys.dbKey, oldKey);
    final recovered = openAt(liveDb.path, oldKey);
    try {
      if (recovered.integrityProblems().isNotEmpty) {
        throw StateError('قاعدة البيانات بعد التراجع غير سليمة');
      }
    } finally {
      recovered.close();
    }
    await marker.delete();
    await gateway.writeSecret(DatabaseKeys.restorePreviousKey, '');
  }

  static ClinicDatabase openAt(String path, String keyHex) {
    final db = sqlite3.open(path);
    try {
      db.execute("PRAGMA cipher = 'sqlcipher'");
      db.execute('PRAGMA key = "x\'$keyHex\'"');
      final cipher = db.select('PRAGMA cipher');
      final engine = cipher.isEmpty ? '' : cipher.first.values.first.toString().toLowerCase();
      if (engine != 'sqlcipher') {
        throw StateError('محرك التشفير SQLite3MultipleCiphers غير مفعل (تم اكتشاف: $engine)');
      }
      db.select('SELECT count(*) FROM sqlite_master');
      db.execute('PRAGMA foreign_keys=ON');
      db.execute('PRAGMA journal_mode=WAL');
      db.execute('PRAGMA busy_timeout=5000');
      final version = db.select('PRAGMA user_version').first.columnAt(0) as int;
      if (version > latestSchemaVersion) {
        throw StateError('نسخة قاعدة البيانات ($version) أحدث من هذا البرنامج؛ يمنع الفتح لتجنب ضياع البيانات');
      }
      final result = ClinicDatabase._(db, path, keyHex, version);
      result.migrate();
      return result;
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  int _transactionDepth = 0;

  void transaction(void Function() task) {
    final savepoint = 'clinit_nested_$_transactionDepth';
    if (_transactionDepth == 0) {
      db.execute('BEGIN IMMEDIATE');
    } else {
      db.execute('SAVEPOINT $savepoint');
    }
    _transactionDepth++;
    try {
      task();
      if (_transactionDepth == 1) {
        db.execute('COMMIT');
      } else {
        db.execute('RELEASE SAVEPOINT $savepoint');
      }
    } catch (_) {
      if (_transactionDepth == 1) {
        db.execute('ROLLBACK');
      } else {
        db.execute('ROLLBACK TO SAVEPOINT $savepoint');
        db.execute('RELEASE SAVEPOINT $savepoint');
      }
      rethrow;
    } finally {
      _transactionDepth--;
    }
  }

  List<Map<String, Object?>> query(String sql, [List<Object?> params = const []]) =>
      db.select(sql, params).map((r) => Map<String, Object?>.from(r)).toList();

  void execute(String sql, [List<Object?> params = const []]) => db.execute(sql, params);

  int get currentVersion => db.select('PRAGMA user_version').first.columnAt(0) as int;

  void migrate() {
    final v = currentVersion;
    if (v == latestSchemaVersion) return;
    transaction(() {
      if (v < 1) _createV1();
      if (v < 2) _upgradeToV2();
      if (v < 3) _upgradeToV3();
      if (v < 4) _upgradeToV4();
      if (v < 5) _upgradeToV5();
      if (v < 6) _upgradeToV6();
      if (v < 7) _upgradeToV7();
      if (v < 8) _upgradeToV8();
      if (v < 9) _upgradeToV9();
      if (v < 10) _upgradeToV10();
      if (v < 11) _upgradeToV11();
      if (v < 12) _upgradeToV12();
      if (v < 13) _upgradeToV13();
      db.execute('PRAGMA user_version=$latestSchemaVersion');
      db.execute(
        'INSERT INTO schema_migrations(version, checksum, applied_at, result) VALUES(?,?,?,?)',
        [latestSchemaVersion, _migrationChecksum(), DateTime.now().toUtc().toIso8601String(), 'ok'],
      );
    });
    final problems = integrityProblems();
    if (problems.isNotEmpty) {
      throw StateError('فشل التحقق بعد الترحيل: ${problems.join('، ')}');
    }
  }

  String _migrationChecksum() => canonicalJson({'to': latestSchemaVersion, 'engine': 'sqlite3mc'});

  List<String> integrityProblems() {
    final out = <String>[];
    final integrity = query('PRAGMA integrity_check');
    if (integrity.isEmpty || integrity.first.values.first != 'ok') {
      out.add('فحص سلامة SQLite فشل');
    }
    final fk = query('PRAGMA foreign_key_check');
    if (fk.isNotEmpty) out.add('وجدت ${fk.length} مخالفة مفاتيح خارجية');
    return out;
  }

  /// Consistent snapshot using SQLite's own backup mechanism (never a file copy of a live DB).
  void snapshotTo(String targetPath) {
    final escaped = targetPath.replaceAll("'", "''");
    db.execute("VACUUM INTO '$escaped'");
  }

  void close() => db.close();

  // ---------------------------------------------------------------- v1 (legacy)

  void _createV1() {
    db.execute('CREATE TABLE settings(k TEXT PRIMARY KEY,v TEXT NOT NULL) STRICT');
    db.execute('CREATE TABLE users(id TEXT PRIMARY KEY,name TEXT NOT NULL,role TEXT NOT NULL,pass_hash TEXT NOT NULL,pass_salt TEXT NOT NULL,active INTEGER NOT NULL DEFAULT 1,created_at TEXT NOT NULL) STRICT');
    db.execute('CREATE TABLE permission_overrides(user_id TEXT NOT NULL,resource TEXT NOT NULL,action TEXT NOT NULL,allowed INTEGER NOT NULL,policy_version INTEGER NOT NULL,PRIMARY KEY(user_id,resource,action),FOREIGN KEY(user_id) REFERENCES users(id)) STRICT');
    db.execute("CREATE TABLE patients(id TEXT PRIMARY KEY,mrn TEXT NOT NULL UNIQUE,name TEXT NOT NULL,normalized_name TEXT NOT NULL,sex TEXT NOT NULL,birth TEXT NOT NULL DEFAULT '',phone TEXT NOT NULL DEFAULT '',allergies TEXT NOT NULL DEFAULT '',history TEXT NOT NULL DEFAULT '',created_at TEXT NOT NULL,version INTEGER NOT NULL DEFAULT 1) STRICT");
    db.execute('CREATE INDEX patients_search ON patients(normalized_name)');
    db.execute('CREATE INDEX patients_phone ON patients(phone)');
    db.execute("CREATE TABLE appointments(id TEXT PRIMARY KEY,patient_id TEXT NOT NULL,doctor_id TEXT NOT NULL,chair TEXT NOT NULL,start_at TEXT NOT NULL,end_at TEXT NOT NULL,status TEXT NOT NULL CHECK(status IN ('scheduled','arrived','in_progress','completed','cancelled','no_show')),commit_state TEXT NOT NULL DEFAULT 'committed',version INTEGER NOT NULL DEFAULT 1,FOREIGN KEY(patient_id) REFERENCES patients(id)) STRICT");
    db.execute('CREATE INDEX appt_time ON appointments(start_at,end_at,doctor_id,chair)');
    db.execute('CREATE TABLE dental_findings(id TEXT PRIMARY KEY,patient_id TEXT NOT NULL,tooth INTEGER NOT NULL,surface TEXT NOT NULL,condition TEXT NOT NULL,notes TEXT NOT NULL DEFAULT \'\',doctor_id TEXT NOT NULL,created_at TEXT NOT NULL,FOREIGN KEY(patient_id) REFERENCES patients(id)) STRICT');
    db.execute('CREATE INDEX finding_tooth ON dental_findings(patient_id,tooth,created_at)');
    db.execute("CREATE TABLE dental_procedures(id TEXT PRIMARY KEY,patient_id TEXT NOT NULL,tooth INTEGER NOT NULL,surface TEXT NOT NULL,procedure_name TEXT NOT NULL,status TEXT NOT NULL CHECK(status IN ('planned','in_progress','completed','cancelled')),price_minor INTEGER NOT NULL DEFAULT 0,doctor_id TEXT NOT NULL,created_at TEXT NOT NULL,FOREIGN KEY(patient_id) REFERENCES patients(id)) STRICT");
    db.execute("CREATE TABLE encounters(id TEXT PRIMARY KEY,patient_id TEXT NOT NULL,doctor_id TEXT NOT NULL,visit_at TEXT NOT NULL,complaint TEXT NOT NULL DEFAULT '',notes TEXT NOT NULL DEFAULT '',diagnosis TEXT NOT NULL DEFAULT '',is_signed INTEGER NOT NULL DEFAULT 0,signed_at TEXT,FOREIGN KEY(patient_id) REFERENCES patients(id)) STRICT");
    db.execute('CREATE TABLE encounter_amendments(id TEXT PRIMARY KEY,encounter_id TEXT NOT NULL,reason TEXT NOT NULL,old_notes TEXT NOT NULL,new_notes TEXT NOT NULL,doctor_id TEXT NOT NULL,created_at TEXT NOT NULL,FOREIGN KEY(encounter_id) REFERENCES encounters(id)) STRICT');
    db.execute("CREATE TABLE invoices(id TEXT PRIMARY KEY,no TEXT NOT NULL UNIQUE,patient_id TEXT NOT NULL,issued_at TEXT NOT NULL,total_minor INTEGER NOT NULL CHECK(total_minor>=0),paid_minor INTEGER NOT NULL DEFAULT 0 CHECK(paid_minor>=0),status TEXT NOT NULL DEFAULT 'unpaid',FOREIGN KEY(patient_id) REFERENCES patients(id)) STRICT");
    db.execute('CREATE TABLE invoice_lines(id TEXT PRIMARY KEY,invoice_id TEXT NOT NULL,description TEXT NOT NULL,qty INTEGER NOT NULL CHECK(qty>0),price_minor INTEGER NOT NULL CHECK(price_minor>=0),discount_minor INTEGER NOT NULL DEFAULT 0 CHECK(discount_minor>=0),FOREIGN KEY(invoice_id) REFERENCES invoices(id)) STRICT');
    db.execute('CREATE TABLE payments(id TEXT PRIMARY KEY,invoice_id TEXT NOT NULL,amount_minor INTEGER NOT NULL CHECK(amount_minor>0),method TEXT NOT NULL,receipt_no TEXT NOT NULL UNIQUE,idempotency_key TEXT NOT NULL UNIQUE,user_id TEXT NOT NULL,created_at TEXT NOT NULL,FOREIGN KEY(invoice_id) REFERENCES invoices(id)) STRICT');
    db.execute("CREATE TABLE audit_events(id TEXT PRIMARY KEY,actor_id TEXT NOT NULL,event TEXT NOT NULL,target_id TEXT NOT NULL,created_at TEXT NOT NULL,details TEXT NOT NULL DEFAULT '') STRICT");
    db.execute("CREATE TABLE outbox(id TEXT PRIMARY KEY,entity TEXT NOT NULL,entity_id TEXT NOT NULL,action TEXT NOT NULL,created_at TEXT NOT NULL,delivery_state TEXT NOT NULL DEFAULT 'pending') STRICT");
    db.execute('PRAGMA user_version=1');
  }

  // ---------------------------------------------------------------- v2 (production core)

  void _upgradeToV2() {
    // Platform / access
    db.execute("ALTER TABLE users ADD COLUMN failed_attempts INTEGER NOT NULL DEFAULT 0");
    db.execute('ALTER TABLE users ADD COLUMN locked_until TEXT');
    db.execute("ALTER TABLE users ADD COLUMN specialty TEXT NOT NULL DEFAULT ''");
    db.execute('ALTER TABLE users ADD COLUMN last_login_at TEXT');
    db.execute('ALTER TABLE users ADD COLUMN pass_iterations INTEGER NOT NULL DEFAULT 210000');
    db.execute("ALTER TABLE permission_overrides ADD COLUMN updated_at TEXT NOT NULL DEFAULT ''");
    db.execute("ALTER TABLE permission_overrides ADD COLUMN updated_by TEXT NOT NULL DEFAULT ''");
    db.execute('CREATE TABLE branches(id TEXT PRIMARY KEY,name TEXT NOT NULL,address TEXT NOT NULL DEFAULT \'\',phone TEXT NOT NULL DEFAULT \'\',active INTEGER NOT NULL DEFAULT 1) STRICT');
    db.execute('CREATE TABLE clinic_resources(id TEXT PRIMARY KEY,name TEXT NOT NULL,kind TEXT NOT NULL DEFAULT \'chair\',branch_id TEXT NOT NULL DEFAULT \'\',active INTEGER NOT NULL DEFAULT 1) STRICT');
    db.execute('CREATE TABLE schema_migrations(version INTEGER PRIMARY KEY,checksum TEXT NOT NULL,applied_at TEXT NOT NULL,result TEXT NOT NULL) STRICT');

    // Patients: full demographic dossier + structured clinical history
    for (final col in [
      "email TEXT NOT NULL DEFAULT ''",
      "address TEXT NOT NULL DEFAULT ''",
      "national_id TEXT NOT NULL DEFAULT ''",
      "occupation TEXT NOT NULL DEFAULT ''",
      "emergency_name TEXT NOT NULL DEFAULT ''",
      "emergency_phone TEXT NOT NULL DEFAULT ''",
      "blood_type TEXT NOT NULL DEFAULT ''",
      "notes TEXT NOT NULL DEFAULT ''",
      'active INTEGER NOT NULL DEFAULT 1',
      "updated_at TEXT NOT NULL DEFAULT ''",
    ]) {
      db.execute('ALTER TABLE patients ADD COLUMN $col');
    }
    db.execute('UPDATE patients SET updated_at=created_at WHERE updated_at=\'\'');
    db.execute("CREATE TABLE patient_allergies(id TEXT PRIMARY KEY,patient_id TEXT NOT NULL,substance TEXT NOT NULL,reaction TEXT NOT NULL DEFAULT '',severity TEXT NOT NULL DEFAULT '',status TEXT NOT NULL DEFAULT 'yes',recorded_by TEXT NOT NULL,created_at TEXT NOT NULL,active INTEGER NOT NULL DEFAULT 1,FOREIGN KEY(patient_id) REFERENCES patients(id)) STRICT");
    db.execute("CREATE TABLE patient_conditions(id TEXT PRIMARY KEY,patient_id TEXT NOT NULL,name TEXT NOT NULL,status TEXT NOT NULL DEFAULT 'active',onset TEXT NOT NULL DEFAULT '',notes TEXT NOT NULL DEFAULT '',recorded_by TEXT NOT NULL,created_at TEXT NOT NULL,FOREIGN KEY(patient_id) REFERENCES patients(id)) STRICT");
    db.execute("CREATE TABLE patient_medications(id TEXT PRIMARY KEY,patient_id TEXT NOT NULL,drug TEXT NOT NULL,dose TEXT NOT NULL DEFAULT '',frequency TEXT NOT NULL DEFAULT '',start_date TEXT NOT NULL DEFAULT '',end_date TEXT NOT NULL DEFAULT '',notes TEXT NOT NULL DEFAULT '',recorded_by TEXT NOT NULL,created_at TEXT NOT NULL,active INTEGER NOT NULL DEFAULT 1,FOREIGN KEY(patient_id) REFERENCES patients(id)) STRICT");
    db.execute("CREATE TABLE patient_history(id TEXT PRIMARY KEY,patient_id TEXT NOT NULL UNIQUE,risk_note TEXT NOT NULL DEFAULT '',surgical_history TEXT NOT NULL DEFAULT '',family_history TEXT NOT NULL DEFAULT '',social_history TEXT NOT NULL DEFAULT '',version INTEGER NOT NULL DEFAULT 1,recorded_by TEXT NOT NULL,updated_at TEXT NOT NULL,FOREIGN KEY(patient_id) REFERENCES patients(id)) STRICT");
    db.execute('CREATE INDEX patient_children ON patient_allergies(patient_id)');

    // Appointments / queue
    for (final col in [
      "reason TEXT NOT NULL DEFAULT ''",
      "notes TEXT NOT NULL DEFAULT ''",
      "created_by TEXT NOT NULL DEFAULT ''",
      "created_at TEXT NOT NULL DEFAULT ''",
      "updated_at TEXT NOT NULL DEFAULT ''",
    ]) {
      db.execute('ALTER TABLE appointments ADD COLUMN $col');
    }
    db.execute("CREATE TABLE waiting_queue(id TEXT PRIMARY KEY,appointment_id TEXT NOT NULL UNIQUE,arrived_at TEXT NOT NULL,urgency TEXT NOT NULL DEFAULT 'normal',status TEXT NOT NULL DEFAULT 'waiting',called_at TEXT,entered_at TEXT,FOREIGN KEY(appointment_id) REFERENCES appointments(id)) STRICT");

    // Encounters / prescriptions
    for (final col in [
      "examination TEXT NOT NULL DEFAULT ''",
      "plan TEXT NOT NULL DEFAULT ''",
      "signed_by TEXT NOT NULL DEFAULT ''",
      'version INTEGER NOT NULL DEFAULT 1',
      "created_at TEXT NOT NULL DEFAULT ''",
      "updated_at TEXT NOT NULL DEFAULT ''",
      "appointment_id TEXT NOT NULL DEFAULT ''",
    ]) {
      db.execute('ALTER TABLE encounters ADD COLUMN $col');
    }
    db.execute("CREATE TABLE prescriptions(id TEXT PRIMARY KEY,encounter_id TEXT NOT NULL DEFAULT '',patient_id TEXT NOT NULL,issued_at TEXT NOT NULL,status TEXT NOT NULL DEFAULT 'draft',notes TEXT NOT NULL DEFAULT '',doctor_id TEXT NOT NULL,signed_at TEXT,FOREIGN KEY(patient_id) REFERENCES patients(id)) STRICT");
    db.execute("CREATE TABLE prescription_items(id TEXT PRIMARY KEY,prescription_id TEXT NOT NULL,medication TEXT NOT NULL,strength TEXT NOT NULL DEFAULT '',dose TEXT NOT NULL DEFAULT '',route TEXT NOT NULL DEFAULT '',frequency TEXT NOT NULL DEFAULT '',duration TEXT NOT NULL DEFAULT '',instructions TEXT NOT NULL DEFAULT '',FOREIGN KEY(prescription_id) REFERENCES prescriptions(id)) STRICT");

    // Dental
    db.execute("ALTER TABLE dental_findings ADD COLUMN severity TEXT NOT NULL DEFAULT ''");
    db.execute("ALTER TABLE dental_findings ADD COLUMN encounter_id TEXT NOT NULL DEFAULT ''");
    db.execute("ALTER TABLE dental_findings ADD COLUMN status TEXT NOT NULL DEFAULT 'active'");
    db.execute("ALTER TABLE dental_procedures ADD COLUMN planned_at TEXT NOT NULL DEFAULT ''");
    db.execute('ALTER TABLE dental_procedures ADD COLUMN completed_at TEXT');
    db.execute("ALTER TABLE dental_procedures ADD COLUMN notes TEXT NOT NULL DEFAULT ''");
    db.execute('UPDATE dental_procedures SET planned_at=created_at WHERE planned_at=\'\'');

    // Finance
    db.execute('ALTER TABLE invoices ADD COLUMN subtotal_minor INTEGER NOT NULL DEFAULT 0');
    db.execute('ALTER TABLE invoices ADD COLUMN discount_minor INTEGER NOT NULL DEFAULT 0');
    db.execute('ALTER TABLE invoices ADD COLUMN tax_minor INTEGER NOT NULL DEFAULT 0');
    db.execute("ALTER TABLE invoices ADD COLUMN notes TEXT NOT NULL DEFAULT ''");
    db.execute("ALTER TABLE invoices ADD COLUMN created_by TEXT NOT NULL DEFAULT ''");
    db.execute('ALTER TABLE invoices ADD COLUMN version INTEGER NOT NULL DEFAULT 1');
    db.execute('UPDATE invoices SET subtotal_minor=total_minor');
    db.execute('ALTER TABLE invoice_lines RENAME COLUMN price_minor TO unit_minor');
    db.execute("ALTER TABLE invoice_lines ADD COLUMN service_id TEXT NOT NULL DEFAULT ''");
    db.execute('ALTER TABLE invoice_lines ADD COLUMN tax_bp INTEGER NOT NULL DEFAULT 0');
    db.execute('ALTER TABLE invoice_lines ADD COLUMN line_total_minor INTEGER NOT NULL DEFAULT 0');
    db.execute('UPDATE invoice_lines SET line_total_minor=MAX(0, unit_minor*qty-discount_minor)');
    db.execute("ALTER TABLE payments ADD COLUMN patient_id TEXT NOT NULL DEFAULT ''");
    db.execute('ALTER TABLE payments ADD COLUMN voided_at TEXT');
    db.execute("ALTER TABLE payments ADD COLUMN void_reason TEXT NOT NULL DEFAULT ''");
    db.execute("ALTER TABLE payments ADD COLUMN status TEXT NOT NULL DEFAULT 'posted'");
    db.execute("UPDATE payments SET patient_id=(SELECT patient_id FROM invoices WHERE invoices.id=payments.invoice_id)");
    db.execute("CREATE TABLE refunds(id TEXT PRIMARY KEY,invoice_id TEXT NOT NULL,payment_id TEXT NOT NULL DEFAULT '',amount_minor INTEGER NOT NULL CHECK(amount_minor>0),reason TEXT NOT NULL,approved_by TEXT NOT NULL,created_at TEXT NOT NULL,idempotency_key TEXT NOT NULL UNIQUE,FOREIGN KEY(invoice_id) REFERENCES invoices(id)) STRICT");
    db.execute("CREATE TABLE service_catalog(id TEXT PRIMARY KEY,code TEXT NOT NULL UNIQUE,name TEXT NOT NULL,specialty TEXT NOT NULL DEFAULT 'dental',default_price_minor INTEGER NOT NULL DEFAULT 0 CHECK(default_price_minor>=0),active INTEGER NOT NULL DEFAULT 1) STRICT");
    db.execute("CREATE TABLE expenses(id TEXT PRIMARY KEY,category TEXT NOT NULL,description TEXT NOT NULL DEFAULT '',amount_minor INTEGER NOT NULL CHECK(amount_minor>=0),incurred_at TEXT NOT NULL,created_by TEXT NOT NULL,created_at TEXT NOT NULL) STRICT");
    db.execute('CREATE INDEX invoice_lines_invoice ON invoice_lines(invoice_id)');
    db.execute('CREATE INDEX payments_invoice ON payments(invoice_id)');

    // Audit chain + sync
    db.execute("ALTER TABLE audit_events ADD COLUMN device_id TEXT NOT NULL DEFAULT ''");
    db.execute("ALTER TABLE audit_events ADD COLUMN prev_hash TEXT NOT NULL DEFAULT ''");
    db.execute("ALTER TABLE audit_events ADD COLUMN hash TEXT NOT NULL DEFAULT ''");
    db.execute('CREATE INDEX audit_target ON audit_events(target_id,created_at)');
    db.execute("ALTER TABLE outbox ADD COLUMN payload TEXT NOT NULL DEFAULT '{}'");
    db.execute("ALTER TABLE outbox ADD COLUMN signature TEXT NOT NULL DEFAULT ''");
    db.execute('ALTER TABLE outbox ADD COLUMN attempts INTEGER NOT NULL DEFAULT 0');
    db.execute("ALTER TABLE outbox ADD COLUMN last_error TEXT NOT NULL DEFAULT ''");
    db.execute('ALTER TABLE outbox ADD COLUMN sent_at TEXT');
    db.execute('ALTER TABLE outbox ADD COLUMN actor_id TEXT NOT NULL DEFAULT \'\'');
    db.execute('ALTER TABLE outbox ADD COLUMN device_id TEXT NOT NULL DEFAULT \'\'');
    db.execute('ALTER TABLE outbox ADD COLUMN policy_version INTEGER NOT NULL DEFAULT 1');
    db.execute('ALTER TABLE outbox ADD COLUMN base_version INTEGER NOT NULL DEFAULT 0');
    db.execute('CREATE INDEX outbox_state ON outbox(delivery_state,created_at)');
    db.execute("CREATE TABLE inbox_operations(op_id TEXT PRIMARY KEY,device_id TEXT NOT NULL,received_at TEXT NOT NULL,applied_at TEXT,result TEXT NOT NULL,rejection_reason TEXT NOT NULL DEFAULT '') STRICT");
    db.execute('CREATE TABLE sync_log(sequence INTEGER PRIMARY KEY AUTOINCREMENT,op_id TEXT NOT NULL UNIQUE,envelope TEXT NOT NULL,committed_at TEXT NOT NULL,committed_by TEXT NOT NULL) STRICT');
    db.execute("CREATE TABLE sync_peer_state(device_id TEXT PRIMARY KEY,last_ack_sequence INTEGER NOT NULL DEFAULT 0,epoch INTEGER NOT NULL DEFAULT 1,policy_version INTEGER NOT NULL DEFAULT 1,schema_version INTEGER NOT NULL DEFAULT 2,last_seen TEXT,last_checkpoint TEXT) STRICT");
    db.execute("CREATE TABLE sync_conflicts(id TEXT PRIMARY KEY,entity TEXT NOT NULL,entity_id TEXT NOT NULL,local_op_id TEXT NOT NULL DEFAULT '',remote_op_id TEXT NOT NULL DEFAULT '',conflict_type TEXT NOT NULL,status TEXT NOT NULL DEFAULT 'open',created_at TEXT NOT NULL,resolved_at TEXT,detail TEXT NOT NULL DEFAULT '') STRICT");
    db.execute("CREATE TABLE sync_events(id TEXT PRIMARY KEY,direction TEXT NOT NULL,device_id TEXT NOT NULL,detail TEXT NOT NULL,created_at TEXT NOT NULL) STRICT");

    // Devices / trust
    db.execute("CREATE TABLE devices(id TEXT PRIMARY KEY,name TEXT NOT NULL,platform TEXT NOT NULL,public_key TEXT NOT NULL,x_public_key TEXT NOT NULL DEFAULT '',fingerprint TEXT NOT NULL,status TEXT NOT NULL DEFAULT 'pending',joined_at TEXT,approved_by TEXT NOT NULL DEFAULT '',last_seen TEXT,role TEXT NOT NULL DEFAULT 'peer') STRICT");
    db.execute("CREATE TABLE pairing_requests(id TEXT PRIMARY KEY,device_id TEXT NOT NULL,name TEXT NOT NULL,platform TEXT NOT NULL,public_key TEXT NOT NULL,x_public_key TEXT NOT NULL DEFAULT '',fingerprint TEXT NOT NULL,code TEXT NOT NULL,status TEXT NOT NULL DEFAULT 'pending',created_at TEXT NOT NULL,expires_at TEXT NOT NULL) STRICT");
    db.execute("CREATE TABLE device_revocations(device_id TEXT PRIMARY KEY,revoked_at TEXT NOT NULL,approved_by TEXT NOT NULL,reason TEXT NOT NULL) STRICT");

    // Licensing
    db.execute("CREATE TABLE license_certificates(id TEXT PRIMARY KEY,license_id TEXT NOT NULL,clinic_id TEXT NOT NULL,payload TEXT NOT NULL,signature TEXT NOT NULL,issuer_key_id TEXT NOT NULL,revision INTEGER NOT NULL,issued_at TEXT NOT NULL,active INTEGER NOT NULL DEFAULT 1,signature_valid INTEGER NOT NULL DEFAULT 1) STRICT");
    db.execute("CREATE TABLE license_audit(id TEXT PRIMARY KEY,action TEXT NOT NULL,detail TEXT NOT NULL DEFAULT '',created_at TEXT NOT NULL) STRICT");

    // Backup / attachments
    db.execute("CREATE TABLE backup_runs(id TEXT PRIMARY KEY,trigger TEXT NOT NULL,file_ref TEXT NOT NULL,format_version INTEGER NOT NULL,status TEXT NOT NULL,size_bytes INTEGER NOT NULL DEFAULT 0,verified_at TEXT,created_at TEXT NOT NULL,error TEXT NOT NULL DEFAULT '') STRICT");
    db.execute("CREATE TABLE attachments(id TEXT PRIMARY KEY,patient_id TEXT NOT NULL,filename TEXT NOT NULL,mime TEXT NOT NULL DEFAULT '',sha256 TEXT NOT NULL,size_bytes INTEGER NOT NULL,storage_ref TEXT NOT NULL,created_by TEXT NOT NULL,created_at TEXT NOT NULL,FOREIGN KEY(patient_id) REFERENCES patients(id)) STRICT");

    _backfillAuditChain();
    _backfillLegacyOutbox();
    _seedCatalog();
  }

  // ---------------------------------------------------------------- v3 (financial integrity)

  void _upgradeToV3() {
    // Partition safety: financial rows must be able to stay uncommitted.
    db.execute("ALTER TABLE invoices ADD COLUMN commit_state TEXT NOT NULL DEFAULT 'committed'");
    db.execute("ALTER TABLE payments ADD COLUMN commit_state TEXT NOT NULL DEFAULT 'committed'");
    db.execute("ALTER TABLE refunds ADD COLUMN commit_state TEXT NOT NULL DEFAULT 'committed'");

    // REQ-FIN-001: price history and explicit discount approval.
    db.execute("CREATE TABLE service_price_history(id TEXT PRIMARY KEY,service_id TEXT NOT NULL,old_price_minor INTEGER NOT NULL,new_price_minor INTEGER NOT NULL,currency TEXT NOT NULL DEFAULT 'USD',changed_by TEXT NOT NULL,changed_at TEXT NOT NULL,reason TEXT NOT NULL DEFAULT '',FOREIGN KEY(service_id) REFERENCES service_catalog(id)) STRICT");
    db.execute('CREATE INDEX price_history_service ON service_price_history(service_id,changed_at)');
    db.execute("CREATE TABLE discount_approvals(id TEXT PRIMARY KEY,invoice_id TEXT NOT NULL,requested_minor INTEGER NOT NULL,approved_minor INTEGER NOT NULL,reason TEXT NOT NULL,requested_by TEXT NOT NULL,approved_by TEXT NOT NULL,created_at TEXT NOT NULL,FOREIGN KEY(invoice_id) REFERENCES invoices(id)) STRICT");

    // REQ-FIN-005: per-doctor production needs a billable link on procedures.
    db.execute("ALTER TABLE dental_procedures ADD COLUMN invoice_line_id TEXT NOT NULL DEFAULT ''");
    db.execute("ALTER TABLE invoices ADD COLUMN encounter_id TEXT NOT NULL DEFAULT ''");
    db.execute("ALTER TABLE invoices ADD COLUMN doctor_id TEXT NOT NULL DEFAULT ''");
    db.execute("ALTER TABLE payments ADD COLUMN shift_id TEXT NOT NULL DEFAULT ''");

    // REQ-FIN-007 (partial): cash shifts so collections are reconcilable per session.
    db.execute("CREATE TABLE cash_shifts(id TEXT PRIMARY KEY,opened_by TEXT NOT NULL,opened_at TEXT NOT NULL,closed_at TEXT,opening_minor INTEGER NOT NULL DEFAULT 0,expected_minor INTEGER NOT NULL DEFAULT 0,counted_minor INTEGER,note TEXT NOT NULL DEFAULT '',status TEXT NOT NULL DEFAULT 'open') STRICT");

    // Transport-level clinical scope: a reception-only device never receives clinical payloads.
    db.execute('ALTER TABLE devices ADD COLUMN clinical_access INTEGER NOT NULL DEFAULT 1');
  }

  void _upgradeToV4() {
    // REQ-SYN-007: separate cursors for "what the peer consumed of my log" and
    // "what I consumed of the peer log", so catch-up survives a restart.
    db.execute('ALTER TABLE sync_peer_state ADD COLUMN inbound_sequence INTEGER NOT NULL DEFAULT 0');

    // REQ-SYN-007 / docs/03 §8: resumable chunked attachment transfers.
    db.execute(
      "CREATE TABLE sync_transfers(id TEXT PRIMARY KEY,attachment_id TEXT NOT NULL,peer_device_id TEXT NOT NULL,"
      "direction TEXT NOT NULL,total_bytes INTEGER NOT NULL DEFAULT 0,transferred_bytes INTEGER NOT NULL DEFAULT 0,"
      "chunk_size INTEGER NOT NULL DEFAULT 262144,state TEXT NOT NULL DEFAULT 'queued',sha256 TEXT NOT NULL DEFAULT '',"
      "error TEXT NOT NULL DEFAULT '',meta TEXT NOT NULL DEFAULT '',updated_at TEXT NOT NULL) STRICT",
    );
    db.execute('CREATE INDEX sync_transfers_peer ON sync_transfers(peer_device_id,state)');

    // Last reachable endpoint, so a restart can reconnect without waiting for mDNS.
    db.execute("ALTER TABLE devices ADD COLUMN last_host TEXT NOT NULL DEFAULT ''");
    db.execute('ALTER TABLE devices ADD COLUMN last_port INTEGER NOT NULL DEFAULT 0');
  }

  void _upgradeToV5() {
    // REQ-PAT-001: Latin name and alias
    db.execute("ALTER TABLE patients ADD COLUMN latin_name TEXT NOT NULL DEFAULT ''");
    db.execute("ALTER TABLE patients ADD COLUMN alias TEXT NOT NULL DEFAULT ''");

    // REQ-DEN-005: dental procedure linkages to encounters and attachments
    db.execute("ALTER TABLE dental_procedures ADD COLUMN encounter_id TEXT NOT NULL DEFAULT ''");
    db.execute("ALTER TABLE dental_procedures ADD COLUMN attachment_id TEXT NOT NULL DEFAULT ''");

    // REQ-PAT-004: tri-state status and source date for allergies and conditions
    db.execute("ALTER TABLE patient_allergies ADD COLUMN source_date TEXT NOT NULL DEFAULT ''");
    db.execute("ALTER TABLE patient_conditions ADD COLUMN source_date TEXT NOT NULL DEFAULT ''");

    // REQ-PAT-012: Clinical referrals and medical reports
    db.execute(
      "CREATE TABLE clinical_referrals(id TEXT PRIMARY KEY, patient_id TEXT NOT NULL, encounter_id TEXT NOT NULL DEFAULT '', "
      "doctor_id TEXT NOT NULL, specialty TEXT NOT NULL, destination TEXT NOT NULL, reason TEXT NOT NULL, "
      "notes TEXT NOT NULL DEFAULT '', status TEXT NOT NULL DEFAULT 'draft', signed_at TEXT, created_at TEXT NOT NULL, "
      "version INTEGER NOT NULL DEFAULT 1, FOREIGN KEY(patient_id) REFERENCES patients(id)) STRICT",
    );
    db.execute('CREATE INDEX referral_patient ON clinical_referrals(patient_id, created_at)');
  }


  void _upgradeToV6() {
    // REQ-INP-005 / REQ-MOD-004: Clinical form definitions and responses
    db.execute(
      'CREATE TABLE clinical_form_definitions('
      'id TEXT PRIMARY KEY,'
      'specialty TEXT NOT NULL DEFAULT \'\',' 
      'code TEXT NOT NULL UNIQUE,'
      'title TEXT NOT NULL,'
      'description TEXT NOT NULL DEFAULT \'\',' 
      'version INTEGER NOT NULL DEFAULT 1,'
      'schema_json TEXT NOT NULL,'
      'is_active INTEGER NOT NULL DEFAULT 1,'
      'created_by TEXT NOT NULL DEFAULT \'\',' 
      'created_at TEXT NOT NULL,'
      'updated_at TEXT NOT NULL'
      ') STRICT',
    );
    db.execute('CREATE INDEX form_def_specialty ON clinical_form_definitions(specialty, is_active)');

    db.execute(
      'CREATE TABLE clinical_form_responses('
      'id TEXT PRIMARY KEY,'
      'form_id TEXT NOT NULL,'
      'form_code TEXT NOT NULL DEFAULT \'\',' 
      'form_title TEXT NOT NULL DEFAULT \'\',' 
      'form_version INTEGER NOT NULL DEFAULT 1,'
      'patient_id TEXT NOT NULL,'
      'patient_name TEXT NOT NULL DEFAULT \'\',' 
      'encounter_id TEXT NOT NULL DEFAULT \'\',' 
      'doctor_id TEXT NOT NULL DEFAULT \'\',' 
      'doctor_name TEXT NOT NULL DEFAULT \'\',' 
      'answers_json TEXT NOT NULL DEFAULT \'{}\','
      'status TEXT NOT NULL DEFAULT \'draft\','
      'signed_at TEXT,'
      'created_at TEXT NOT NULL,'
      'updated_at TEXT NOT NULL,'
      'FOREIGN KEY(patient_id) REFERENCES patients(id),'
      'FOREIGN KEY(form_id) REFERENCES clinical_form_definitions(id)'
      ') STRICT',
    );
    db.execute('CREATE INDEX form_response_patient ON clinical_form_responses(patient_id, created_at)');
    db.execute('CREATE INDEX form_response_encounter ON clinical_form_responses(encounter_id)');

    _seedFormCatalog();
  }

  // ---------------------------------------------------------------- v7 (dental lab, consumables, expenses & addons)

  void _upgradeToV7() {
    // REQ-DENT-004: Dental Lab Orders
    db.execute(
      'CREATE TABLE dental_lab_orders('
      'id TEXT PRIMARY KEY,'
      'patient_id TEXT NOT NULL,'
      'tooth INTEGER NOT NULL DEFAULT 0,'
      'procedure_id TEXT NOT NULL DEFAULT \'\','
      'lab_name TEXT NOT NULL,'
      'work_type TEXT NOT NULL,'
      'shade TEXT NOT NULL DEFAULT \'\','
      'notes TEXT NOT NULL DEFAULT \'\','
      'cost_minor INTEGER NOT NULL DEFAULT 0,'
      'sent_at TEXT NOT NULL,'
      'expected_at TEXT,'
      'received_at TEXT,'
      'status TEXT NOT NULL DEFAULT \'sent\','
      'created_by TEXT NOT NULL,'
      'created_at TEXT NOT NULL,'
      'FOREIGN KEY(patient_id) REFERENCES patients(id)'
      ') STRICT',
    );
    db.execute('CREATE INDEX lab_order_patient ON dental_lab_orders(patient_id, status)');

    // REQ-DENT-005: Procedure Consumables & Material Deductions
    db.execute(
      'CREATE TABLE procedure_consumables('
      'id TEXT PRIMARY KEY,'
      'procedure_id TEXT NOT NULL,'
      'patient_id TEXT NOT NULL,'
      'tooth INTEGER NOT NULL DEFAULT 0,'
      'material_name TEXT NOT NULL,'
      'qty REAL NOT NULL DEFAULT 1.0,'
      'unit TEXT NOT NULL DEFAULT \'قطعة\','
      'cost_minor INTEGER NOT NULL DEFAULT 0,'
      'created_at TEXT NOT NULL,'
      'created_by TEXT NOT NULL,'
      'FOREIGN KEY(patient_id) REFERENCES patients(id)'
      ') STRICT',
    );
    db.execute('CREATE INDEX consumable_proc ON procedure_consumables(procedure_id, patient_id)');

    // Procedure add-ons and lab links
    db.execute("ALTER TABLE dental_procedures ADD COLUMN addon_name TEXT NOT NULL DEFAULT ''");
    db.execute("ALTER TABLE dental_procedures ADD COLUMN addon_price_minor INTEGER NOT NULL DEFAULT 0");
    db.execute("ALTER TABLE dental_procedures ADD COLUMN lab_order_id TEXT NOT NULL DEFAULT ''");

    // Expenses: purchases, vendor & invoice tracking
    db.execute("ALTER TABLE expenses ADD COLUMN vendor TEXT NOT NULL DEFAULT ''");
    db.execute("ALTER TABLE expenses ADD COLUMN invoice_no TEXT NOT NULL DEFAULT ''");
    db.execute("ALTER TABLE expenses ADD COLUMN attachment_id TEXT NOT NULL DEFAULT ''");
  }

  // ---------------------------------------------------------------- v8 (orthopedics specialty module)

  void _upgradeToV8() {
    // REQ-MOD-002 / REQ-MOD-005: Orthopedics & Musculoskeletal Module
    db.execute(
      'CREATE TABLE orthopedic_bones('
      'id TEXT PRIMARY KEY,'
      'patient_id TEXT NOT NULL,'
      'bone_id TEXT NOT NULL,'
      'bone_name TEXT NOT NULL,'
      'region TEXT NOT NULL,'
      'condition_type TEXT NOT NULL,'
      'classification TEXT NOT NULL DEFAULT \'\','
      'rom_degrees TEXT NOT NULL DEFAULT \'\','
      'healing_stage TEXT NOT NULL DEFAULT \'acute\','
      'notes TEXT NOT NULL DEFAULT \'\','
      'status TEXT NOT NULL DEFAULT \'active\','
      'created_by TEXT NOT NULL,'
      'created_at TEXT NOT NULL,'
      'updated_at TEXT NOT NULL,'
      'FOREIGN KEY(patient_id) REFERENCES patients(id)'
      ') STRICT',
    );
    db.execute('CREATE INDEX ortho_bone_patient ON orthopedic_bones(patient_id, bone_id, status)');

    db.execute(
      'CREATE TABLE orthopedic_procedures('
      'id TEXT PRIMARY KEY,'
      'patient_id TEXT NOT NULL,'
      'bone_id TEXT NOT NULL,'
      'procedure_type TEXT NOT NULL,'
      'title TEXT NOT NULL,'
      'implant_type TEXT NOT NULL DEFAULT \'\','
      'cost_minor INTEGER NOT NULL DEFAULT 0,'
      'addon_price_minor INTEGER NOT NULL DEFAULT 0,'
      'addon_name TEXT NOT NULL DEFAULT \'\','
      'invoice_id TEXT NOT NULL DEFAULT \'\','
      'notes TEXT NOT NULL DEFAULT \'\','
      'performed_by TEXT NOT NULL,'
      'performed_at TEXT NOT NULL,'
      'created_at TEXT NOT NULL,'
      'FOREIGN KEY(patient_id) REFERENCES patients(id)'
      ') STRICT',
    );
    db.execute('CREATE INDEX ortho_proc_patient ON orthopedic_procedures(patient_id, bone_id)');

    db.execute(
      'CREATE TABLE orthopedic_consumables('
      'id TEXT PRIMARY KEY,'
      'patient_id TEXT NOT NULL,'
      'procedure_id TEXT NOT NULL DEFAULT \'\','
      'bone_id TEXT NOT NULL,'
      'material_name TEXT NOT NULL,'
      'qty REAL NOT NULL DEFAULT 1.0,'
      'unit TEXT NOT NULL DEFAULT \'قطعة\','
      'unit_cost_minor INTEGER NOT NULL DEFAULT 0,'
      'total_cost_minor INTEGER NOT NULL DEFAULT 0,'
      'created_by TEXT NOT NULL,'
      'created_at TEXT NOT NULL,'
      'FOREIGN KEY(patient_id) REFERENCES patients(id)'
      ') STRICT',
    );
    db.execute('CREATE INDEX ortho_consumable_bone ON orthopedic_consumables(patient_id, bone_id)');

    _seedOrthopedicCatalog();
    _seedOrthopedicForms();
  }

  // ---------------------------------------------------------------- v9 (clinical amendment integrity)

  void _upgradeToV9() {
    db.execute("ALTER TABLE encounter_amendments ADD COLUMN old_diagnosis TEXT NOT NULL DEFAULT ''");
    db.execute("ALTER TABLE encounter_amendments ADD COLUMN new_diagnosis TEXT NOT NULL DEFAULT ''");
    db.execute(
      "UPDATE encounter_amendments SET "
      "old_diagnosis=COALESCE((SELECT diagnosis FROM encounters WHERE encounters.id=encounter_amendments.encounter_id),''),"
      "new_diagnosis=COALESCE((SELECT diagnosis FROM encounters WHERE encounters.id=encounter_amendments.encounter_id),'')",
    );
  }

  void _upgradeToV10() {
    db.execute("ALTER TABLE patients ADD COLUMN merged_into TEXT NOT NULL DEFAULT ''");
    db.execute('CREATE INDEX patient_merged_into ON patients(merged_into)');
  }

  void _upgradeToV11() {
    // Existing attachments were collected in clinical workflows. Fail closed
    // rather than guessing that an old radiograph is administrative.
    db.execute("ALTER TABLE attachments ADD COLUMN category TEXT NOT NULL DEFAULT 'clinical' CHECK(category IN ('clinical','administrative'))");
    db.execute('CREATE INDEX attachment_patient_category ON attachments(patient_id,category,created_at)');
  }

  void _upgradeToV12() {
    db.execute("ALTER TABLE patients ADD COLUMN registration_state TEXT NOT NULL DEFAULT 'committed' CHECK(registration_state IN ('pending','committed'))");
    db.execute('CREATE INDEX patient_registration_state ON patients(registration_state,merged_into)');
  }

  void _upgradeToV13() {
    db.execute('ALTER TABLE expenses ADD COLUMN voided_at TEXT');
    db.execute("ALTER TABLE expenses ADD COLUMN void_reason TEXT NOT NULL DEFAULT ''");
    db.execute('CREATE INDEX expense_voided_at ON expenses(voided_at,incurred_at)');
  }

  void _seedOrthopedicCatalog() {
    const items = <(String, String, int)>[
      ('ORTHO-CONSULT', 'استشارة وكشف عظمية', 2500),
      ('ORTHO-CAST-S', 'جبيرة طرف علوي (Fiberglass)', 6000),
      ('ORTHO-CAST-L', 'جبيرة طرف سفلي / ساق', 9000),
      ('ORTHO-REDUCTION', 'رد كسر أو خلع مغلق', 15000),
      ('ORTHO-ORIF-PLATE', 'رد مفتوح وتثبيت داخلي بصفائح وبراغي', 65000),
      ('ORTHO-IM-NAIL', 'تثبيت نخاعي مقفل (IM Nail)', 85000),
      ('ORTHO-ARTHRO-KNEE', 'تنظير مفصل الركبة وإصلاح غضروف', 95000),
      ('ORTHO-THR', 'تبديل مفصل ورك كامل (Total Hip Replacement)', 220000),
      ('ORTHO-TKR', 'تبديل مفصل ركبة كامل (Total Knee Replacement)', 250000),
      ('ORTHO-HARDWARE-REM', 'إزالة صفائح أو براغي عظمية', 30000),
      ('ORTHO-INJECTION', 'حقن مفصلي موضعي', 8000),
      ('ORTHO-XRAY-BONES', 'صورة أشعة عظمية تشخيصية', 3000),
    ];
    for (final (code, name, price) in items) {
      db.execute(
        'INSERT OR IGNORE INTO service_catalog(id,code,name,specialty,default_price_minor,active) VALUES(?,?,?,?,?,1)',
        ['svc-$code', code, name, 'orthopedics', price],
      );
    }
  }

  void _seedOrthopedicForms() {
    final now = DateTime.now().toUtc().toIso8601String();
    db.execute(
      'INSERT OR IGNORE INTO clinical_form_definitions(id,specialty,code,title,description,version,schema_json,is_active,created_by,created_at,updated_at) VALUES(?,?,?,?,?,1,?,1,\'system\',?,?)',
      [
        'form-ortho-exam',
        'orthopedics',
        'ORTHO-EXAM',
        'تقييم وفحص جهاز الحركية والعظام',
        'فحص آلية الرض والكسور، سلامة التروية والأعصاب، ومجال حركة المفاصل.',
        FormCatalog.orthoExam.toJsonString(),
        now,
        now,
      ],
    );
  }

  void _seedFormCatalog() {
    final now = DateTime.now().toUtc().toIso8601String();
    final forms = <(String, String, String, String, String)>[
      (
        'form-dental-intake',
        'dental',
        'DENTAL-INTAKE',
        'تقييم مخاطر طب الأسنان',
        FormCatalog.dentalIntake.toJsonString(),
      ),
      (
        'form-general-ros',
        'general',
        'GENERAL-ROS',
        'العلامات الحيوية ومراجعة الأجهزة',
        FormCatalog.generalReviewOfSystems.toJsonString(),
      ),
      (
        'form-pediatric-growth',
        'pediatric',
        'PED-GROWTH',
        'مؤشرات النمو والتطور عند الأطفال',
        FormCatalog.pediatricGrowth.toJsonString(),
      ),
    ];

    for (final (id, specialty, code, title, schemaJson) in forms) {
      db.execute(
        'INSERT OR IGNORE INTO clinical_form_definitions(id,specialty,code,title,description,version,schema_json,is_active,created_by,created_at,updated_at) VALUES(?,?,?,?,?,1,?,1,\'system\',?,?)',
        [id, specialty, code, title, '', schemaJson, now, now],
      );
    }
  }

  void _backfillAuditChain() {
    final rows = query('SELECT * FROM audit_events ORDER BY created_at, rowid');
    var prev = AuditChain.genesis;
    for (final r in rows) {
      final hash = AuditChain.compute(
        prevHash: prev,
        id: r['id'] as String,
        actorId: r['actor_id'] as String,
        deviceId: '',
        event: r['event'] as String,
        targetId: r['target_id'] as String,
        createdAt: r['created_at'] as String,
        details: r['details'] as String,
      );
      db.execute('UPDATE audit_events SET prev_hash=?,hash=? WHERE id=?', [prev, hash, r['id']]);
      prev = hash;
    }
  }

  void _backfillLegacyOutbox() {
    final rows = query("SELECT * FROM outbox WHERE payload='{}'");
    for (final r in rows) {
      final entity = r['entity'] as String;
      final id = r['entity_id'] as String;
      final table = switch (entity) {
        'patient' => 'patients',
        'appointment' => 'appointments',
        'invoice' => 'invoices',
        'payment' => 'payments',
        'dental_finding' => 'dental_findings',
        'dental_procedure' => 'dental_procedures',
        _ => null,
      };
      if (table == null) {
        db.execute("UPDATE outbox SET delivery_state='quarantined',last_error='legacy payload unavailable' WHERE id=?", [r['id']]);
        continue;
      }
      final found = query('SELECT * FROM $table WHERE id=?', [id]);
      if (found.isEmpty) {
        db.execute("UPDATE outbox SET delivery_state='quarantined',last_error='source row missing' WHERE id=?", [r['id']]);
        continue;
      }
      db.execute('UPDATE outbox SET payload=? WHERE id=?', [canonicalJson(found.first), r['id']]);
    }
  }

  void _seedCatalog() {
    const items = <(String, String, int)>[
      ('DEN-EXAM', 'فحص وتشخيص', 1500),
      ('DEN-CLEAN', 'تنظيف وتلميع', 4000),
      ('DEN-FILL-C', 'حشوة كومبوزيت', 6000),
      ('DEN-FILL-A', 'حشوة أملغم', 4500),
      ('DEN-RCT', 'معالجة عصب', 18000),
      ('DEN-CROWN', 'تاج خزفي', 35000),
      ('DEN-EXTRACT', 'قلع سن', 5000),
      ('DEN-IMPLANT', 'زرعة سنية', 90000),
      ('DEN-VENEER', 'قشرة فينير خزفية', 20000),
      ('DEN-WHITEN', 'تبييض أسنان', 20000),
      ('DEN-XRAY', 'صورة أشعة', 2000),
    ];
    for (final (code, name, price) in items) {
      db.execute(
        'INSERT OR IGNORE INTO service_catalog(id,code,name,specialty,default_price_minor,active) VALUES(?,?,?,?,?,1)',
        ['svc-$code', code, name, 'dental', price],
      );
    }
  }
}
