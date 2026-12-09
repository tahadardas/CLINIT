import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:clinit/domain/audit.dart';
import 'package:clinit/services/backup_service.dart';
import 'package:clinit/storage/clinic_store.dart';
import 'package:clinit/storage/database.dart';
import 'helpers.dart';

void main() {
  late TestEnv env;
  late ClinicStore store;
  late BackupService backup;
  const passphrase = 'Recovery-Passphrase-2026';

  setUp(() async {
    env = await TestEnv.create();
    store = env.store;
    await env.configure();
    backup = BackupService(store);
  });

  tearDown(() async => env.dispose());

  Future<String> seedData() async {
    final patient = store.addPatient(name: 'مريض النسخة', sex: 'female', phone: '0511111111');
    final invoice = store.createInvoice(patientId: patient.id, lines: const [
      InvoiceLineInput(description: 'تنظيف وتلميع', quantity: 1, unitMinor: 4000),
    ]);
    store.collectPayment(invoiceId: invoice.id, amountMinor: 1500, method: 'cash', idempotencyKey: 'bk-1');
    return patient.id;
  }

  test('archive is encrypted, chunked and verifiable end to end', () async {
    await seedData();
    final result = await backup.createArchive(passphrase);
    expect(await File(result.path).exists(), true);
    expect(result.sizeBytes, greaterThan(0));
    expect(result.sha256.length, 64);
    expect(result.manifest.databaseEntry, isNotNull);
    expect(result.manifest.chunkHashes, isNotEmpty);

    final bytes = await File(result.path).readAsBytes();
    expect(ascii.decode(bytes.take(8).toList()), 'CLINITB2');
    expect(ascii.decode(bytes.take(15).toList(), allowInvalid: true), isNot('SQLite format 3'));

    final manifest = await backup.verifyArchive(result.path, passphrase);
    expect(manifest.clinicId, store.clinicId);
    expect(manifest.schemaVersion, ClinicDatabase.latestSchemaVersion);
    expect(store.backupRuns.any((r) => r.status == 'verified'), true);
  });

  test('attachments travel inside the same encrypted archive', () async {
    final patientId = await seedData();
    final source = File('${env.directory.path}${Platform.pathSeparator}xray.txt');
    await source.writeAsString('synthetic-attachment-content');
    await store.addAttachment(patientId: patientId, filePath: source.path);
    final result = await backup.createArchive(passphrase);
    expect(result.manifest.attachmentCount, 1);
    final manifest = await backup.verifyArchive(result.path, passphrase);
    final entry = manifest.entries.where((e) => e.kind == 'attachment').single;
    expect(entry.name, endsWith('.enc'));
    expect(entry.size, greaterThan(await source.length()));
  });

  test('a wrong passphrase is refused without touching the live database', () async {
    await seedData();
    final result = await backup.createArchive(passphrase);
    await expectLater(
      backup.verifyArchive(result.path, 'Wrong-Passphrase-9999'),
      throwsA(isA<StateError>().having((e) => e.message, 'message', contains('عبارة الاسترداد غير صحيحة'))),
    );
    expect(store.count('patients'), 1);
  });

  test('a short passphrase is refused at creation time', () async {
    await expectLater(backup.createArchive('short'), throwsArgumentError);
  });

  test('flipping one ciphertext byte fails authentication', () async {
    await seedData();
    final result = await backup.createArchive(passphrase);
    final file = File(result.path);
    final bytes = await file.readAsBytes();
    final headerLen = bytes.buffer.asByteData().getUint16(8, Endian.big);
    final wrapLen = bytes.buffer.asByteData().getUint16(10 + headerLen, Endian.big);
    final firstRecord = 12 + headerLen + wrapLen + 4;
    bytes[firstRecord + 20] ^= 0x01;
    await file.writeAsBytes(bytes);
    await expectLater(backup.verifyArchive(result.path, passphrase), throwsA(isA<StateError>()));
  });

  test('a truncated archive is detected', () async {
    await seedData();
    final result = await backup.createArchive(passphrase);
    final bytes = await File(result.path).readAsBytes();
    final truncated = File('${env.directory.path}${Platform.pathSeparator}cut.clinicbak');
    await truncated.writeAsBytes(bytes.sublist(0, bytes.length - 60));
    await expectLater(backup.verifyArchive(truncated.path, passphrase), throwsA(isA<StateError>()));
  }, timeout: const Timeout(Duration(seconds: 90)));

  test('restore replaces the live database and keeps an encrypted safety copy', () async {
    await seedData();
    final result = await backup.createArchive(passphrase);
    final originalClinicId = store.clinicId;

    final target = await TestEnv.create(deviceName: 'جهاز الاستعادة', seed: 9);
    addTearDown(target.dispose);
    await target.store.configureClinic(
      clinicName: 'عيادة أخرى', ownerName: 'طبيب آخر', password: TestEnv.password,
    );
    final previousPatient = target.store.addPatient(name: 'مريض سيتم استبداله', sex: 'male');
    await target.store.addAttachmentBytes(
      patientId: previousPatient.id, filename: 'previous.txt', bytes: utf8.encode('synthetic previous attachment'),
    );
    final targetBackup = BackupService(target.store);
    final livePath = target.store.database.path;

    final restored = await targetBackup.restoreArchive(result.path, passphrase, gateway: target.gateway, allowDifferentClinic: true);
    expect(restored.attachmentCount, 0);
    expect(restored.databasePath, livePath);
    expect(await File(restored.safetyCopyPath).exists(), true);
    expect(await File(restored.safetyArchivePath).exists(), true);
    expect(await File('${target.directory.path}${Platform.pathSeparator}clinit_restore_pending').exists(), isFalse);
    expect(await target.gateway.readSecret(DatabaseKeys.restorePreviousKey), '');
    final safetyManifest = await backup.verifyArchive(restored.safetyArchivePath, passphrase);
    expect(safetyManifest.clinicId, isNot(originalClinicId));
    expect(safetyManifest.attachmentCount, 1);
    final safetyBytes = await File(restored.safetyCopyPath).readAsBytes();
    expect(ascii.decode(safetyBytes.take(15).toList(), allowInvalid: true), isNot('SQLite format 3'));

    final key = (await target.gateway.readSecret(DatabaseKeys.dbKey))!;
    final db = ClinicDatabase.openAt(livePath, key);
    try {
      expect(db.query("SELECT v FROM settings WHERE k='clinic_id'").first['v'], originalClinicId);
      final names = db.query('SELECT name FROM patients').map((r) => r['name']).toList();
      expect(names, contains('مريض النسخة'));
      expect(db.query('SELECT * FROM invoices').length, 1);
      expect(db.query('SELECT paid_minor FROM invoices').first['paid_minor'], 1500);
      expect(db.integrityProblems(), isEmpty);
      final audit = db.query("SELECT * FROM audit_events WHERE event='backup.restore' ORDER BY rowid DESC LIMIT 1").single;
      expect(audit['hash'], AuditChain.compute(
        prevHash: audit['prev_hash'] as String, id: audit['id'] as String,
        actorId: audit['actor_id'] as String, deviceId: audit['device_id'] as String,
        event: audit['event'] as String, targetId: audit['target_id'] as String,
        createdAt: audit['created_at'] as String, details: audit['details'] as String,
      ));
    } finally {
      db.close();
    }
  }, timeout: const Timeout(Duration(seconds: 90)));

  test('restore brings attachments back with matching digests', () async {
    final patientId = await seedData();
    final source = File('${env.directory.path}${Platform.pathSeparator}note.txt');
    await source.writeAsString('synthetic-note');
    final attachment = await store.addAttachment(patientId: patientId, filePath: source.path);
    final result = await backup.createArchive(passphrase);

    final target = await TestEnv.create(deviceName: 'جهاز الاستعادة', seed: 11);
    addTearDown(target.dispose);
    await target.configure();
    final restored = await BackupService(target.store).restoreArchive(
      result.path, passphrase, gateway: target.gateway, allowDifferentClinic: true,
    );
    expect(restored.attachmentCount, 1);

    final key = (await target.gateway.readSecret(DatabaseKeys.dbKey))!;
    final identity = target.store.identity;
    final reopened = ClinicStore.attach(ClinicDatabase.openAt(target.store.database.path, key), identity);
    addTearDown(reopened.close);
    await reopened.login('owner', TestEnv.password);
    final rows = reopened.database.query('SELECT * FROM attachments WHERE id=?', [attachment['id']]);
    expect(rows.length, 1);
    final bytes = await reopened.readAttachment(attachment['id'] as String);
    expect(utf8.decode(bytes), 'synthetic-note');
  }, timeout: const Timeout(Duration(seconds: 90)));

  test('mid-restore key failure rolls back database, key and attachments', () async {
    final sourcePatient = await seedData();
    final newAttachment = await store.addAttachmentBytes(
      patientId: sourcePatient, filename: 'new.txt', bytes: utf8.encode('new synthetic content'),
    );
    final archive = await backup.createArchive(passphrase);

    final target = await TestEnv.create(deviceName: 'جهاز التراجع', seed: 33);
    addTearDown(target.dispose);
    await target.configure();
    final originalPatient = target.store.addPatient(name: 'مريض أصلي وهمي', sex: 'male');
    final oldAttachment = await target.store.addAttachmentBytes(
      patientId: originalPatient.id, filename: 'old.txt', bytes: utf8.encode('old synthetic content'),
    );
    final oldKey = target.store.database.keyHex;
    await target.gateway.writeSecret(DatabaseKeys.dbKey, oldKey);
    final dir = await target.store.attachmentDirectory();
    final oldFile = File('$dir${Platform.pathSeparator}${oldAttachment['sha256']}.enc');
    final oldCiphertext = await oldFile.readAsBytes();
    final gateway = _FailAfterKeyWriteGateway(target.gateway, oldKey);

    await expectLater(
      BackupService(target.store).restoreArchive(
        archive.path, passphrase, gateway: gateway, allowDifferentClinic: true,
      ),
      throwsStateError,
    );

    expect(gateway.failedAfterKeyWrite, isTrue);
    expect(await File('${target.directory.path}${Platform.pathSeparator}clinit_restore_pending').exists(), isFalse);
    expect(await target.gateway.readSecret(DatabaseKeys.dbKey), oldKey);
    final restoredOld = ClinicDatabase.openAt(target.store.database.path, oldKey);
    try {
      expect(restoredOld.query('SELECT id FROM patients WHERE id=?', [originalPatient.id]), hasLength(1));
      expect(restoredOld.query('SELECT id FROM patients WHERE id=?', [sourcePatient]), isEmpty);
      expect(restoredOld.integrityProblems(), isEmpty);
    } finally {
      restoredOld.close();
    }
    expect(await oldFile.readAsBytes(), oldCiphertext);
    expect(await File('$dir${Platform.pathSeparator}${newAttachment['sha256']}.enc').exists(), isFalse);
  }, timeout: const Timeout(Duration(seconds: 120)));

  test('startup rolls back interrupted database, key and attachment swap', () async {
    final sourcePatient = await seedData();
    final sourceKey = store.database.keyHex;
    final target = await TestEnv.create(deviceName: 'جهاز انقطاع الكهرباء', seed: 35);
    addTearDown(target.dispose);
    await target.configure();
    final oldPatient = target.store.addPatient(name: 'مريض قبل الانقطاع', sex: 'male');
    final oldAttachment = await target.store.addAttachmentBytes(
      patientId: oldPatient.id, filename: 'old.txt', bytes: utf8.encode('old attachment'),
    );
    final oldKey = target.store.database.keyHex;
    final root = target.directory.path;
    final liveDb = File('$root${Platform.pathSeparator}clinit.db');
    final liveAttachments = Directory('$root${Platform.pathSeparator}attachments');
    final oldFile = File('${liveAttachments.path}${Platform.pathSeparator}${oldAttachment['sha256']}.enc');
    final originalCiphertext = await oldFile.readAsBytes();
    final stage = await target.directory.createTemp('clinit_stage_');
    target.store.database.snapshotTo('${stage.path}${Platform.pathSeparator}safety.db');
    store.database.snapshotTo('${stage.path}${Platform.pathSeparator}incoming.db');
    await target.gateway.writeSecret(DatabaseKeys.restorePreviousKey, oldKey);
    await target.gateway.writeSecret(DatabaseKeys.dbKey, sourceKey);
    await File('$root${Platform.pathSeparator}clinit_restore_pending').writeAsString(
      stage.uri.pathSegments.where((s) => s.isNotEmpty).last, flush: true,
    );
    target.store.database.close();
    await liveDb.rename('${stage.path}${Platform.pathSeparator}clinit_previous.db');
    for (final suffix in ['-wal', '-shm']) {
      final sidecar = File('${liveDb.path}$suffix');
      if (await sidecar.exists()) await sidecar.delete();
    }
    await File('${stage.path}${Platform.pathSeparator}incoming.db').rename(liveDb.path);
    await liveAttachments.rename('${stage.path}${Platform.pathSeparator}attachments_old');
    await liveAttachments.create();

    final reopened = await ClinicDatabase.open(target.gateway);
    try {
      expect(reopened.query('SELECT id FROM patients WHERE id=?', [oldPatient.id]), hasLength(1));
      expect(reopened.query('SELECT id FROM patients WHERE id=?', [sourcePatient]), isEmpty);
      expect(reopened.integrityProblems(), isEmpty);
    } finally {
      reopened.close();
    }
    expect(await target.gateway.readSecret(DatabaseKeys.dbKey), oldKey);
    expect(await oldFile.readAsBytes(), originalCiphertext);
    expect(await File('$root${Platform.pathSeparator}clinit_restore_pending').exists(), isFalse);
  }, timeout: const Timeout(Duration(seconds: 120)));

  test('backup ledger records failures instead of hiding them', () async {
    await expectLater(backup.createArchive('short'), throwsArgumentError);
    final runs = store.backupRuns;
    expect(runs.any((r) => r.status == 'failed'), true);
  });

  test('restore rejects different clinic ID when allowDifferentClinic is false', () async {
    await seedData();
    final result = await backup.createArchive(passphrase);

    final target = await TestEnv.create(deviceName: 'جهاز منفصل', seed: 15);
    addTearDown(target.dispose);
    await target.store.configureClinic(
      clinicName: 'عيادة ثانية', ownerName: 'طبيب ثان', password: TestEnv.password,
    );
    final targetBackup = BackupService(target.store);

    await expectLater(
      targetBackup.restoreArchive(result.path, passphrase, gateway: target.gateway, allowDifferentClinic: false),
      throwsA(isA<StateError>().having((e) => e.message, 'message', contains('لا يطابق العيادة الحالية'))),
    );
  });

  test('missing referenced attachment file halts archive creation to prevent corruption', () async {
    final patientId = await seedData();
    // Insert an attachment reference in DB without creating the file on disk
    store.database.execute(
      'INSERT INTO attachments(id,patient_id,filename,mime,sha256,size_bytes,storage_ref,created_by,created_at) VALUES(?,?,?,?,?,?,?,?,?)',
      [store.newId, patientId, 'missing.txt', 'text/plain', 'dummy-sha', 100, 'missing-file.enc', 'owner', store.now],
    );

    await expectLater(
      backup.createArchive(passphrase),
      throwsA(isA<StateError>().having((e) => e.message, 'message', contains('مفقود على القرص'))),
    );
  });
}

class _FailAfterKeyWriteGateway implements DatabaseGateway {
  _FailAfterKeyWriteGateway(this.delegate, this.oldKey);

  final DatabaseGateway delegate;
  final String oldKey;
  bool _failed = false;
  bool get failedAfterKeyWrite => _failed;

  @override
  Future<String> supportDirectory() => delegate.supportDirectory();

  @override
  Future<String?> readSecret(String key) => delegate.readSecret(key);

  @override
  Future<void> writeSecret(String key, String value) async {
    await delegate.writeSecret(key, value);
    if (!_failed && key == DatabaseKeys.dbKey && value != oldKey) {
      _failed = true;
      throw StateError('injected failure after key write');
    }
  }
}
