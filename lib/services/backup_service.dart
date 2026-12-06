import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart' as digest;
import 'package:cryptography/cryptography.dart';
import '../domain/audit.dart';
import '../domain/canonical.dart';
import '../storage/clinic_store.dart';
import '../storage/database.dart';

class _DigestSink implements Sink<digest.Digest> {
  digest.Digest? value;
  @override
  void add(digest.Digest data) => value = data;
  @override
  void close() {}
}

/// One restored object inside the archive payload.
class BackupEntry {
  const BackupEntry({
    required this.kind,
    required this.name,
    required this.size,
    required this.sha256,
    required this.offset,
  });

  final String kind;
  final String name;
  final int size;
  final String sha256;
  final int offset;

  Map<String, Object?> toJson() =>
      {'kind': kind, 'name': name, 'size': size, 'sha256': sha256, 'offset': offset};

  factory BackupEntry.fromJson(Map<String, Object?> j) => BackupEntry(
        kind: j['kind'] as String,
        name: j['name'] as String,
        size: (j['size'] as num).toInt(),
        sha256: j['sha256'] as String,
        offset: (j['offset'] as num).toInt(),
      );
}

class BackupManifest {
  const BackupManifest({
    required this.format,
    required this.createdAt,
    required this.clinicId,
    required this.clinicName,
    required this.schemaVersion,
    required this.payloadSha256,
    required this.entries,
    required this.chunkHashes,
  });

  final int format;
  final String createdAt;
  final String clinicId;
  final String clinicName;
  final int schemaVersion;
  final String payloadSha256;
  final List<BackupEntry> entries;
  final List<String> chunkHashes;

  BackupEntry? get databaseEntry {
    for (final e in entries) {
      if (e.kind == 'database') return e;
    }
    return null;
  }
  int get attachmentCount => entries.where((e) => e.kind == 'attachment').length;

  Map<String, Object?> toJson() => {
        'format': format,
        'createdAt': createdAt,
        'clinicId': clinicId,
        'clinicName': clinicName,
        'schemaVersion': schemaVersion,
        'payloadSha256': payloadSha256,
        'entries': entries.map((e) => e.toJson()).toList(),
        'chunkHashes': chunkHashes,
      };

  factory BackupManifest.fromJson(Map<String, Object?> j) => BackupManifest(
        format: (j['format'] as num).toInt(),
        createdAt: j['createdAt'] as String,
        clinicId: j['clinicId'] as String? ?? '',
        clinicName: j['clinicName'] as String? ?? '',
        schemaVersion: (j['schemaVersion'] as num).toInt(),
        payloadSha256: j['payloadSha256'] as String,
        entries: (j['entries'] as List).map((e) => BackupEntry.fromJson(e as Map<String, Object?>)).toList(),
        chunkHashes: (j['chunkHashes'] as List).map((e) => e as String).toList(),
      );
}

class BackupResult {
  const BackupResult({
    required this.path,
    required this.sizeBytes,
    required this.sha256,
    required this.manifest,
  });
  final String path;
  final int sizeBytes;
  final String sha256;
  final BackupManifest manifest;
}

class RestoreResult {
  const RestoreResult({
    required this.safetyCopyPath,
    required this.safetyArchivePath,
    required this.databasePath,
    required this.attachmentCount,
    required this.manifest,
  });

  /// Encrypted snapshot of the pre-restore database, kept for rollback.
  final String safetyCopyPath;
  /// Complete pre-restore archive, including the previous database key and attachments.
  final String safetyArchivePath;
  final String databasePath;
  final int attachmentCount;
  final BackupManifest manifest;
}

/// CLINIT Backup Archive v2 (`CLINITB2`).
///
/// Layout: magic | u16 headerLen | header JSON | u16 wrapLen | AES-GCM(DEK+dbKey under PBKDF2 KEK)
///         | repeated { u32 len | AES-GCM(zlib(raw slice)) } | u32 0 | u32 len | AES-GCM(manifest)
///
/// Every chunk is bound to the header and its index through AAD, so reordering, truncation
/// and substitution all fail authentication. Memory use is bounded by [chunkSize].
class BackupService {
  BackupService(this.store);

  final ClinicStore store;

  static const magic = 'CLINITB2';
  static const formatVersion = 2;
  static const chunkSize = 1024 * 1024;
  static const kdfIterations = 310000;
  static const minPassphraseLength = 12;
  static final _rng = Random.secure();

  static Uint8List randomBytes(int length) =>
      Uint8List.fromList(List<int>.generate(length, (_) => _rng.nextInt(256)));

  String get _supportDirectory => File(store.database.path).parent.path;

  Future<String> backupDirectory() async {
    final dir = Directory('$_supportDirectory${Platform.pathSeparator}backups');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir.path;
  }

  Future<List<FileSystemEntity>> listArchives() async {
    final dir = Directory(await backupDirectory());
    return dir.list().where((e) => e.path.endsWith('.clinicbak')).toList();
  }

  // ------------------------------------------------------------------ create

  Future<BackupResult> createArchive(
    String passphrase, {
    String trigger = 'manual',
    bool includeAttachments = true,
    void Function(String stage, double progress)? onProgress,
  }) async {
    store.require('backup', 'create');
    if (passphrase.length < minPassphraseLength) {
      store.recordBackupRun(
        trigger: trigger, fileRef: '', status: 'failed', sizeBytes: 0,
        error: 'passphrase shorter than $minPassphraseLength',
      );
      throw ArgumentError('عبارة الاسترداد يجب ألا تقل عن $minPassphraseLength حرفاً');
    }
    onProgress?.call('snapshot', 0);
    final temp = await Directory.systemTemp.createTemp('clinit_backup_');
    RandomAccessFile? out;
    try {
      final snapshot = File('${temp.path}${Platform.pathSeparator}snapshot.db');
      store.database.snapshotTo(snapshot.path);
      final snapshotHeader = await snapshot.openRead(0, 16).fold<List<int>>([], (a, b) => a..addAll(b));
      if (snapshotHeader.length >= 15 && ascii.decode(snapshotHeader.take(15).toList(), allowInvalid: true) == 'SQLite format 3') {
        throw StateError('تم إيقاف النسخ: اللقطة غير مشفرة');
      }

      final sources = <({String kind, String name, File file})>[
        (kind: 'database', name: 'clinit.db', file: snapshot),
      ];
      if (includeAttachments) {
        final dir = await store.attachmentDirectory();
        final rows = store.database.query('SELECT storage_ref,filename FROM attachments ORDER BY created_at');
        final seen = <String>{};
        for (final r in rows) {
          final ref = r['storage_ref'] as String;
          if (!seen.add(ref)) continue;
          final f = File('$dir${Platform.pathSeparator}$ref');
          if (await f.exists()) {
            sources.add((kind: 'attachment', name: ref, file: f));
          } else {
            throw StateError('ملف مرفق مسجل مفقود على القرص ($ref)؛ توقفت النسخة لمنع التجزؤ');
          }
        }
      }

      final salt = randomBytes(16);
      final dek = randomBytes(32);
      final kek = await _deriveKey(passphrase, salt);
      final header = canonicalJson({
        'format': formatVersion,
        'createdAt': DateTime.now().toUtc().toIso8601String(),
        'clinicId': store.clinicId,
        'clinicName': store.clinicName,
        'appVersion': store.getSetting('app_version') ?? '1.0.0',
        'kdf': {'alg': 'pbkdf2-hmac-sha256', 'iterations': kdfIterations, 'salt': base64Encode(salt)},
        'cipher': 'aes-256-gcm',
        'compression': 'zlib',
        'chunkSize': chunkSize,
      });
      final headerBytes = utf8.encode(header);
      final wrapPlain = utf8.encode(canonicalJson({'dek': base64Encode(dek), 'dbKey': store.database.keyHex}));
      final wrap = await AesGcm.with256bits().encrypt(wrapPlain, secretKey: kek, aad: headerBytes);
      final wrapBytes = Uint8List.fromList([...wrap.nonce, ...wrap.mac.bytes, ...wrap.cipherText]);

      final dir = await backupDirectory();
      final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(':', '-');
      final target = '$dir${Platform.pathSeparator}CLINIT_$stamp.clinicbak';
      out = await File(target).open(mode: FileMode.write);
      await out.writeFrom(ascii.encode(magic));
      await out.writeFrom(_u16(headerBytes.length));
      await out.writeFrom(headerBytes);
      await out.writeFrom(_u16(wrapBytes.length));
      await out.writeFrom(wrapBytes);

      final dekKey = SecretKey(dek);
      final entries = <BackupEntry>[];
      final chunkHashes = <String>[];
      var chunkIndex = 0;
      var offset = 0;
      final payloadAcc = _DigestSink();
      final payloadSink = digest.sha256.startChunkedConversion(payloadAcc);
      var doneBytes = 0;
      final totalSize = await Future.wait(sources.map((s) => s.file.length())).then((l) => l.fold<int>(0, (a, b) => a + b));

      for (final source in sources) {
        onProgress?.call(source.kind, totalSize == 0 ? 1 : doneBytes / totalSize);
        final size = await source.file.length();
        final acc = _DigestSink();
        final sink = digest.sha256.startChunkedConversion(acc);
        final reader = await source.file.open();
        try {
          var read = 0;
          while (read < size) {
            final want = min(chunkSize, size - read);
            final raw = await reader.read(want);
            if (raw.isEmpty) break;
            read += raw.length;
            sink.add(raw);
            payloadSink.add(raw);
            final compressed = ZLibEncoder(level: 6).convert(raw);
            final aad = Uint8List.fromList([...headerBytes, ..._u64(chunkIndex)]);
            final box = await AesGcm.with256bits().encrypt(compressed, secretKey: dekKey, aad: aad);
            final record = Uint8List.fromList([...box.nonce, ...box.mac.bytes, ...box.cipherText]);
            await out.writeFrom(_u32(record.length));
            await out.writeFrom(record);
            chunkHashes.add(digest.sha256.convert(record).toString());
            chunkIndex++;
            doneBytes += raw.length;
            onProgress?.call(source.kind, totalSize == 0 ? 1 : doneBytes / totalSize);
          }
        } finally {
          await reader.close();
        }
        sink.close();
        entries.add(BackupEntry(
          kind: source.kind,
          name: source.name,
          size: size,
          sha256: acc.value!.toString(),
          offset: offset,
        ));
        offset += size;
      }
      payloadSink.close();
      await out.writeFrom(_u32(0));

      final manifest = BackupManifest(
        format: formatVersion,
        createdAt: DateTime.now().toUtc().toIso8601String(),
        clinicId: store.clinicId,
        clinicName: store.clinicName,
        schemaVersion: store.database.currentVersion,
        payloadSha256: payloadAcc.value!.toString(),
        entries: entries,
        chunkHashes: chunkHashes,
      );
      final manifestBytes = utf8.encode(canonicalJson(manifest.toJson()));
      final trailer = await AesGcm.with256bits().encrypt(
        manifestBytes,
        secretKey: dekKey,
        aad: Uint8List.fromList([...headerBytes, ...utf8.encode('MANIFEST')]),
      );
      final trailerRecord = Uint8List.fromList([...trailer.nonce, ...trailer.mac.bytes, ...trailer.cipherText]);
      await out.writeFrom(_u32(trailerRecord.length));
      await out.writeFrom(trailerRecord);
      await out.flush();
      await out.close();
      out = null;

      final size = await File(target).length();
      final sha = await _fileSha256(File(target));
      store.recordBackupRun(trigger: trigger, fileRef: target, status: 'created', sizeBytes: size);
      store.audit('backup.create', store.clinicId, details: 'entries=${entries.length} chunks=$chunkIndex bytes=$size');
      store.updated();
      onProgress?.call('done', 1);
      return BackupResult(path: target, sizeBytes: size, sha256: sha, manifest: manifest);
    } catch (e) {
      try {
        await out?.close();
      } catch (_) {}
      store.recordBackupRun(trigger: trigger, fileRef: '', status: 'failed', sizeBytes: 0, error: e.toString());
      rethrow;
    } finally {
      await _secureZeroAndDelete(temp);
    }
  }

  // ------------------------------------------------------------------ open / verify

  Future<_OpenedArchive> _open(String path, String passphrase, {void Function(double)? onProgress}) async {
    final file = File(path);
    if (!await file.exists()) throw StateError('ملف النسخة غير موجود');
    final reader = await file.open();
    final totalLength = await file.length();
    File? payload;
    try {
      final magicBytes = await reader.read(8);
      if (ascii.decode(magicBytes, allowInvalid: true) != magic) {
        throw StateError('صيغة النسخة غير مدعومة (المتوقع $magic)');
      }
      final headerLen = _readU16(await reader.read(2));
      if (headerLen <= 0 || headerLen > 64 * 1024) throw StateError('ترويسة النسخة تالفة');
      final headerBytes = await reader.read(headerLen);
      final header = jsonDecode(utf8.decode(headerBytes)) as Map<String, Object?>;
      if (header['format'] != formatVersion) throw StateError('إصدار النسخة غير مدعوم');
      final kdf = header['kdf'] as Map<String, Object?>;
      final iterations = (kdf['iterations'] as num).toInt();
      if (iterations < 100000 || iterations > 2000000) throw StateError('معاملات اشتقاق المفتاح مرفوضة');
      final salt = base64Decode(kdf['salt'] as String);
      final kek = await _deriveKey(passphrase, salt, iterations: iterations);

      final wrapLen = _readU16(await reader.read(2));
      if (wrapLen < 28) throw StateError('غلاف المفتاح تالف');
      final wrapBytes = await reader.read(wrapLen);
      final SecretKey dekKey;
      final String dbKey;
      try {
        final wrapPlain = await AesGcm.with256bits().decrypt(
          SecretBox(wrapBytes.sublist(28), nonce: wrapBytes.sublist(0, 12), mac: Mac(wrapBytes.sublist(12, 28))),
          secretKey: kek,
          aad: headerBytes,
        );
        final wrap = jsonDecode(utf8.decode(wrapPlain)) as Map<String, Object?>;
        dekKey = SecretKey(base64Decode(wrap['dek'] as String));
        dbKey = wrap['dbKey'] as String;
      } on SecretBoxAuthenticationError {
        throw StateError('عبارة الاسترداد غير صحيحة');
      }

      payload = File('${(await Directory.systemTemp.createTemp('clinit_restore_')).path}${Platform.pathSeparator}payload.bin');
      final writer = await payload.open(mode: FileMode.write);
      final chunkHashes = <String>[];
      final payloadAcc = _DigestSink();
      final payloadSink = digest.sha256.startChunkedConversion(payloadAcc);
      var totalPlain = 0;
      try {
        var index = 0;
        while (true) {
          final lenBytes = await reader.read(4);
          if (lenBytes.length < 4) throw StateError('النسخة مقطوعة: سجل غير مكتمل');
          final len = _readU32(lenBytes);
          if (len == 0) break;
          if (len < 28 || len > chunkSize * 4 + 4096) throw StateError('حجم سجل غير منطقي؛ النسخة تالفة');
          final record = await reader.read(len);
          if (record.length != len) throw StateError('النسخة مقطوعة داخل السجل $index');
          final aad = Uint8List.fromList([...headerBytes, ..._u64(index)]);
          final List<int> compressed;
          try {
            compressed = await AesGcm.with256bits().decrypt(
              SecretBox(record.sublist(28), nonce: record.sublist(0, 12), mac: Mac(record.sublist(12, 28))),
              secretKey: dekKey,
              aad: aad,
            );
          } on SecretBoxAuthenticationError {
            throw StateError('فشل توثيق السجل $index؛ النسخة معدلة أو تالفة');
          }
          final raw = ZLibDecoder().convert(compressed);
          await writer.writeFrom(raw);
          payloadSink.add(raw);
          totalPlain += raw.length;
          chunkHashes.add(digest.sha256.convert(record).toString());
          index++;
          onProgress?.call(totalLength == 0 ? 1 : await reader.position() / totalLength);
        }
        final trailerLen = _readU32(await reader.read(4));
        if (trailerLen < 28 || trailerLen > 8 * 1024 * 1024) throw StateError('بيان النسخة تالف');
        final trailer = await reader.read(trailerLen);
        final List<int> manifestPlain;
        try {
          manifestPlain = await AesGcm.with256bits().decrypt(
            SecretBox(trailer.sublist(28), nonce: trailer.sublist(0, 12), mac: Mac(trailer.sublist(12, 28))),
            secretKey: dekKey,
            aad: Uint8List.fromList([...headerBytes, ...utf8.encode('MANIFEST')]),
          );
        } on SecretBoxAuthenticationError {
          throw StateError('بيان النسخة غير موثق؛ الملف معدل أو مقطوع');
        }
        final manifest = BackupManifest.fromJson(jsonDecode(utf8.decode(manifestPlain)) as Map<String, Object?>);
        if (manifest.chunkHashes.length != chunkHashes.length) {
          throw StateError('عدد السجلات لا يطابق البيان (حذف أو إضافة)');
        }
        for (var i = 0; i < chunkHashes.length; i++) {
          if (manifest.chunkHashes[i] != chunkHashes[i]) throw StateError('بصمة السجل $i غير مطابقة');
        }
        payloadSink.close();
        if (payloadAcc.value!.toString() != manifest.payloadSha256) {
          throw StateError('بصمة الحمولة الكلية غير مطابقة');
        }
        if (totalPlain != manifest.entries.fold<int>(0, (s, e) => s + e.size)) {
          throw StateError('حجم الحمولة لا يطابق البيان');
        }
        await writer.flush();
        await writer.close();
        final opened = _OpenedArchive(manifest: manifest, payload: payload, dbKey: dbKey);
        payload = null;
        return opened;
      } finally {
        try {
          await writer.close();
        } catch (_) {}
      }
    } finally {
      await reader.close();
      if (payload != null) {
        try {
          await payload.parent.delete(recursive: true);
        } catch (_) {}
      }
    }
  }

  /// Full cryptographic verification without touching the live database.
  Future<BackupManifest> verifyArchive(String path, String passphrase, {void Function(double)? onProgress}) async {
    store.require('backup', 'view');
    final opened = await _open(path, passphrase, onProgress: onProgress);
    try {
      await _verifyEntries(opened);
      final problems = await _validateDatabase(opened);
      if (problems.isNotEmpty) throw StateError('فشل التحقق من قاعدة البيانات المستعادة: ${problems.join('، ')}');
      store.recordBackupRun(trigger: 'verify', fileRef: path, status: 'verified', sizeBytes: await File(path).length(), verified: true);
      store.audit('backup.verify', store.clinicId, details: path);
      return opened.manifest;
    } finally {
      await opened.dispose();
    }
  }

  Future<void> _verifyEntries(_OpenedArchive opened) async {
    final reader = await opened.payload.open();
    try {
      for (final entry in opened.manifest.entries) {
        await reader.setPosition(entry.offset);
        final acc = _DigestSink();
        final sink = digest.sha256.startChunkedConversion(acc);
        var remaining = entry.size;
        while (remaining > 0) {
          final block = await reader.read(min(chunkSize, remaining));
          if (block.isEmpty) throw StateError('الحمولة مقطوعة عند ${entry.name}');
          remaining -= block.length;
          sink.add(block);
        }
        sink.close();
        if (acc.value!.toString() != entry.sha256) {
          throw StateError('بصمة ${entry.name} غير مطابقة');
        }
      }
    } finally {
      await reader.close();
    }
  }

  Future<List<String>> _validateDatabase(_OpenedArchive opened) async {
    final entry = opened.manifest.databaseEntry;
    if (entry == null) return ['لا توجد قاعدة بيانات داخل النسخة'];
    if (opened.manifest.schemaVersion > ClinicDatabase.latestSchemaVersion) {
      return ['مخطط النسخة (${opened.manifest.schemaVersion}) أحدث من هذا البرنامج'];
    }
    final dir = await Directory.systemTemp.createTemp('clinit_validate_');
    final dbFile = File('${dir.path}${Platform.pathSeparator}restored.db');
    try {
      await _extractEntry(opened, entry, dbFile);
      final db = ClinicDatabase.openAt(dbFile.path, opened.dbKey);
      try {
        return db.integrityProblems();
      } finally {
        db.close();
      }
    } finally {
      await _secureZeroAndDelete(dir);
    }
  }

  Future<void> _extractEntry(_OpenedArchive opened, BackupEntry entry, File target) async {
    final reader = await opened.payload.open();
    final writer = await target.open(mode: FileMode.write);
    try {
      await reader.setPosition(entry.offset);
      var remaining = entry.size;
      while (remaining > 0) {
        final block = await reader.read(min(chunkSize, remaining));
        if (block.isEmpty) throw StateError('الحمولة مقطوعة عند ${entry.name}');
        remaining -= block.length;
        await writer.writeFrom(block);
      }
      await writer.flush();
    } finally {
      await reader.close();
      await writer.close();
    }
  }

  // ------------------------------------------------------------------ restore

  /// Validates the archive, keeps an encrypted safety copy of the current database, then swaps
  /// the live files. The caller must close the old [ClinicStore] and boot a new one afterwards.
  Future<RestoreResult> restoreArchive(
    String path,
    String passphrase, {
    required DatabaseGateway gateway,
    bool allowDifferentClinic = false,
    void Function(double)? onProgress,
  }) async {
    store.require('backup', 'create');
    final opened = await _open(path, passphrase, onProgress: onProgress);
    Directory? staging;
    try {
      await _verifyEntries(opened);
      if (opened.manifest.schemaVersion > ClinicDatabase.latestSchemaVersion) {
        throw StateError('مخطط النسخة أحدث من هذا البرنامج؛ يمنع الاستعادة');
      }
      if (!allowDifferentClinic && store.configured && store.clinicId.isNotEmpty && opened.manifest.clinicId.isNotEmpty && opened.manifest.clinicId != store.clinicId) {
        throw StateError('معرف العيادة في النسخة (${opened.manifest.clinicId}) لا يطابق العيادة الحالية (${store.clinicId})');
      }
      staging = await File(store.database.path).parent.createTemp('clinit_stage_');
      final restoredDb = File('${staging.path}${Platform.pathSeparator}clinit.db');
      await _extractEntry(opened, opened.manifest.databaseEntry!, restoredDb);
      final probe = ClinicDatabase.openAt(restoredDb.path, opened.dbKey);
      final problems = probe.integrityProblems();
      probe.close();
      if (problems.isNotEmpty) throw StateError('قاعدة البيانات المستعادة تالفة: ${problems.join('، ')}');

      final stagedAttachments = Directory('${staging.path}${Platform.pathSeparator}attachments_new');
      await stagedAttachments.create();
      var attachments = 0;
      for (final entry in opened.manifest.entries.where((e) => e.kind == 'attachment')) {
        if (!RegExp(r'^[a-f0-9]{64}\.enc$').hasMatch(entry.name)) {
          throw StateError('اسم مرفق غير آمن داخل النسخة');
        }
        final target = File('${stagedAttachments.path}${Platform.pathSeparator}${entry.name}');
        await _extractEntry(opened, entry, target);
        if (await _fileSha256(target) != entry.sha256) {
          throw StateError('بصمة المرفق ${entry.name} غير مطابقة بعد الاستخراج');
        }
        attachments++;
      }

      final dir = await backupDirectory();
      final safetyArchive = await createArchive(passphrase, trigger: 'pre-restore');
      final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(':', '-');
      final safety = File('$dir${Platform.pathSeparator}PRE_RESTORE_$stamp.db');
      store.database.snapshotTo(safety.path);
      await safety.copy('${staging.path}${Platform.pathSeparator}safety.db');

      final livePath = store.database.path;
      final attachmentDir = await store.attachmentDirectory();
      final oldKey = store.database.keyHex;
      final archiveSize = await File(path).length();
      final actorId = store.currentUserId;
      final marker = File('${File(livePath).parent.path}${Platform.pathSeparator}clinit_restore_pending');
      if (await marker.exists()) throw StateError('توجد استعادة سابقة معلقة؛ أعد تشغيل التطبيق للتعافي أولاً');
      await gateway.writeSecret(DatabaseKeys.restorePreviousKey, oldKey);
      final markerTemp = File('${marker.path}.tmp');
      await markerTemp.writeAsString(staging.uri.pathSegments.where((s) => s.isNotEmpty).last, flush: true);
      await markerTemp.rename(marker.path);
      store.database.close();
      final oldAttachments = Directory('${staging.path}${Platform.pathSeparator}attachments_old');
      final previousDb = File('${staging.path}${Platform.pathSeparator}clinit_previous.db');
      var databaseMoved = false;
      var oldAttachmentsMoved = false;
      var newAttachmentsInstalled = false;
      try {
        await File(livePath).rename(previousDb.path);
        databaseMoved = true;
        for (final suffix in ['-wal', '-shm']) {
          final f = File('$livePath$suffix');
          if (await f.exists()) await f.delete();
        }
        await restoredDb.rename(livePath);
        await Directory(attachmentDir).rename(oldAttachments.path);
        oldAttachmentsMoved = true;
        await stagedAttachments.rename(attachmentDir);
        newAttachmentsInstalled = true;

        // Verify the complete new state before persisting its key.
        final probeLive = ClinicDatabase.openAt(livePath, opened.dbKey);
        final postProblems = probeLive.integrityProblems();
        probeLive.close();
        if (postProblems.isNotEmpty) {
          throw StateError('فشل التحقق من سلامة قاعدة البيانات بعد التبديل: ${postProblems.join('، ')}');
        }
        await gateway.writeSecret(DatabaseKeys.dbKey, opened.dbKey);

        // The old connection is closed: audit belongs to the restored database.
        final ledger = ClinicDatabase.openAt(livePath, opened.dbKey);
        try {
          final at = DateTime.now().toUtc().toIso8601String();
          ledger.execute(
            'INSERT INTO backup_runs(id,trigger,file_ref,format_version,status,size_bytes,verified_at,created_at,error) VALUES(?,?,?,?,?,?,?,?,?)',
            [store.newId, 'restore', path, formatVersion, 'restored', archiveSize, at, at, ''],
          );
          final previous = ledger.query('SELECT hash FROM audit_events ORDER BY rowid DESC LIMIT 1');
          final prevHash = previous.isEmpty ? AuditChain.genesis : previous.first['hash'] as String;
          final eventId = store.newId;
          final auditDetails = 'archive=$path attachments=$attachments safety=${safety.path}';
          final hash = AuditChain.compute(
            prevHash: prevHash, id: eventId, actorId: actorId,
            deviceId: store.identity.deviceId, event: 'backup.restore',
            targetId: opened.manifest.clinicId, createdAt: at,
            details: auditDetails,
          );
          ledger.execute(
            'INSERT INTO audit_events(id,actor_id,event,target_id,created_at,details,device_id,prev_hash,hash) VALUES(?,?,?,?,?,?,?,?,?)',
            [eventId, actorId, 'backup.restore', opened.manifest.clinicId, at,
              auditDetails, store.identity.deviceId, prevHash, hash],
          );
        } finally {
          ledger.close();
        }
        await marker.delete();
      } catch (swapError) {
        // Roll back all three resources. Never hide a failed rollback.
        try {
          if (newAttachmentsInstalled) {
            await Directory(attachmentDir).rename(
              '${staging.path}${Platform.pathSeparator}attachments_failed');
          }
          if (oldAttachmentsMoved) {
            await oldAttachments.rename(attachmentDir);
          }
          if (databaseMoved) {
            final current = File(livePath);
            if (await current.exists()) {
              await current.rename('${staging.path}${Platform.pathSeparator}clinit_failed.db');
            }
            for (final suffix in ['-wal', '-shm']) {
              final f = File('$livePath$suffix');
              if (await f.exists()) await f.delete();
            }
            await safety.copy(livePath);
          }
          await gateway.writeSecret(DatabaseKeys.dbKey, oldKey);
          final recovered = ClinicDatabase.openAt(livePath, oldKey);
          try {
            if (recovered.integrityProblems().isNotEmpty) {
              throw StateError('فشل فحص قاعدة البيانات بعد التراجع');
            }
          } finally {
            recovered.close();
          }
          await marker.delete();
        } catch (rollbackError) {
          // Keep the staging area and safety snapshot for manual recovery.
          staging = null;
          throw StateError('فشل الاستعادة والتراجع: $swapError / $rollbackError؛ أرشيف الأمان: ${safetyArchive.path}');
        }
        rethrow;
      }
      await gateway.writeSecret(DatabaseKeys.restorePreviousKey, '');
      return RestoreResult(
        safetyCopyPath: safety.path,
        safetyArchivePath: safetyArchive.path,
        databasePath: livePath,
        attachmentCount: attachments,
        manifest: opened.manifest,
      );
    } finally {
      await opened.dispose();
      if (staging != null && !await File('$_supportDirectory${Platform.pathSeparator}clinit_restore_pending').exists()) {
        await _secureZeroAndDelete(staging);
      }
    }
  }

  // ------------------------------------------------------------------ helpers

  /// Securely overwrites file contents with zeros before unlinking to protect decrypted data.
  static Future<void> _secureZeroAndDelete(FileSystemEntity entity) async {
    try {
      if (entity is File && await entity.exists()) {
        final len = await entity.length();
        final raf = await entity.open(mode: FileMode.write);
        try {
          final zeros = Uint8List(min(len, 64 * 1024));
          var remaining = len;
          while (remaining > 0) {
            final writeLen = min(remaining, zeros.length);
            await raf.writeFrom(zeros, 0, writeLen);
            remaining -= writeLen;
          }
          await raf.flush();
        } finally {
          await raf.close();
        }
        await entity.delete();
      } else if (entity is Directory && await entity.exists()) {
        await for (final child in entity.list(recursive: false)) {
          await _secureZeroAndDelete(child);
        }
        await entity.delete();
      }
    } catch (_) {}
  }

  static Future<SecretKey> _deriveKey(String passphrase, List<int> salt, {int iterations = kdfIterations}) =>
      Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: iterations, bits: 256)
          .deriveKey(secretKey: SecretKey(utf8.encode(passphrase)), nonce: salt);

  static Uint8List _u16(int v) => Uint8List(2)..buffer.asByteData().setUint16(0, v, Endian.big);
  static Uint8List _u32(int v) => Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.big);
  static Uint8List _u64(int v) => Uint8List(8)..buffer.asByteData().setUint64(0, v, Endian.big);
  static int _readU16(List<int> b) => Uint8List.fromList(b).buffer.asByteData().getUint16(0, Endian.big);
  static int _readU32(List<int> b) => Uint8List.fromList(b).buffer.asByteData().getUint32(0, Endian.big);

  static Future<String> _fileSha256(File file) async {
    final acc = _DigestSink();
    final sink = digest.sha256.startChunkedConversion(acc);
    await for (final block in file.openRead()) {
      sink.add(block);
    }
    sink.close();
    return acc.value!.toString();
  }
}

class _OpenedArchive {
  _OpenedArchive({required this.manifest, required this.payload, required this.dbKey});

  final BackupManifest manifest;
  final File payload;
  final String dbKey;

  Future<void> dispose() async {
    try {
      await BackupService._secureZeroAndDelete(payload.parent);
    } catch (_) {}
  }
}
