import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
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
    target.store.addPatient(name: 'مريض سيتم استبداله', sex: 'male');
    final targetBackup = BackupService(target.store);
    final livePath = target.store.database.path;

    final restored = await targetBackup.restoreArchive(result.path, passphrase, gateway: target.gateway, allowDifferentClinic: true);
    expect(restored.attachmentCount, 0);
    expect(restored.databasePath, livePath);
    expect(await File(restored.safetyCopyPath).exists(), true);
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
