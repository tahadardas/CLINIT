import 'dart:io';
import 'dart:typed_data';

import 'package:clinit/storage/clinic_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  late TestEnv env;

  setUp(() async {
    env = await TestEnv.create();
    await env.configure();
  });

  tearDown(() async => env.dispose());

  test('bytes import (Android picker path) stores encrypted, reads back identical', () async {
    final patient = env.store.addPatient(name: 'مريض تجريبي', phone: '0900000001', sex: 'male');
    final bytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 9, 8, 7, 6, 0xFF, 0xD9]);

    final att = await env.store.addAttachmentBytes(
      patientId: patient.id,
      filename: 'content://media/picker/1/IMG_001.jpg',
      bytes: bytes,
      mime: 'image/jpeg',
    );

    expect(att['filename'], 'IMG_001.jpg'); // directory/URI components stripped
    expect(att['size_bytes'], bytes.length);
    expect(await env.store.readAttachment(att['id'] as String), bytes);

    // Ciphertext on disk must not contain the plaintext.
    final dir = Directory(await env.store.attachmentDirectory());
    final enc = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.enc')).single;
    expect(enc.readAsBytesSync().length, greaterThan(bytes.length));
    expect(dir.listSync().whereType<File>().where((f) => f.path.endsWith('.tmp')), isEmpty);
  });

  test('empty and oversized bytes are rejected', () async {
    final patient = env.store.addPatient(name: 'مريض آخر', phone: '0900000002', sex: 'female');
    expect(
      () => env.store.addAttachmentBytes(patientId: patient.id, filename: 'a.jpg', bytes: const []),
      throwsA(isA<StateError>()),
    );
    expect(
      () => env.store.addAttachmentBytes(
        patientId: patient.id,
        filename: 'big.jpg',
        bytes: Uint8List(25 * 1024 * 1024 + 1),
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('a truncated leftover .enc is repaired instead of silently reused', () async {
    final patient = env.store.addPatient(name: 'مريض ثالث', phone: '0900000003', sex: 'male');
    final bytes = Uint8List.fromList(List.generate(64, (i) => i));
    final first = await env.store.addAttachmentBytes(patientId: patient.id, filename: 'x.png', bytes: bytes);
    final dir = Directory(await env.store.attachmentDirectory());
    final enc = dir.listSync().whereType<File>().firstWhere((f) => f.path.endsWith('.enc'));
    enc.writeAsBytesSync([1, 2, 3]); // simulate crash-truncated file
    final second = await env.store.addAttachmentBytes(patientId: patient.id, filename: 'x.png', bytes: bytes);
    expect(await env.store.readAttachment(second['id'] as String), bytes);
    expect(first['sha256'], second['sha256']);
  });

  test('receptionist cannot open clinical attachment through patient access', () async {
    final patient = env.store.addPatient(name: 'مريض وهمي', phone: '0900000010', sex: 'male');
    final attachment = await env.store.addAttachmentBytes(
      patientId: patient.id,
      filename: 'xray.png',
      bytes: [1, 2, 3],
    );
    final receptionist = await env.store.createUser(
      name: 'موظف استقبال',
      role: 'receptionist',
      password: TestEnv.password,
    );
    env.store.logout();
    await env.store.login(receptionist.id, TestEnv.password);

    expect(env.store.can('patients', 'view'), isTrue);
    expect(env.store.attachmentsFor(patient.id), isEmpty);
    await expectLater(env.store.readAttachment(attachment['id'] as String), throwsStateError);
    await expectLater(env.store.readAttachmentBytes(attachment['id'] as String), throwsStateError);
    expect(
      env.store.database.query(
        "SELECT event FROM audit_events WHERE event='attachment.read.denied' AND target_id=?",
        [attachment['id']],
      ),
      hasLength(2),
    );
  });

  test('administrative attachment stays readable without clinical access', () async {
    final patient = env.store.addPatient(name: 'مريض إداري وهمي', sex: 'female');
    final attachment = await env.store.addAttachmentBytes(
      patientId: patient.id,
      filename: 'consent.txt',
      bytes: [65, 66],
      category: 'administrative',
    );
    final receptionist = await env.store.createUser(
      name: 'موظف إداري', role: 'receptionist', password: TestEnv.password,
    );
    env.store.logout();
    await env.store.login(receptionist.id, TestEnv.password);

    expect(env.store.attachmentsFor(patient.id).single['id'], attachment['id']);
    expect(await env.store.readAttachment(attachment['id'] as String), [65, 66]);
    expect(await env.store.readAttachmentForExport(attachment['id'] as String), [65, 66]);
    expect(env.store.database.query(
      "SELECT event FROM audit_events WHERE event='attachment.export.read' AND target_id=?",
      [attachment['id']],
    ), hasLength(1));
  });

  test('clinical export is denied directly and audited for receptionist', () async {
    final patient = env.store.addPatient(name: 'مريض أشعة وهمي', sex: 'male');
    final attachment = await env.store.addAttachmentBytes(
      patientId: patient.id, filename: 'scan.dcm',
      bytes: [1, 2, 3], mime: 'application/dicom',
    );
    final receptionist = await env.store.createUser(
      name: 'استقبال تجريبي', role: 'receptionist', password: TestEnv.password,
    );
    env.store.logout();
    await env.store.login(receptionist.id, TestEnv.password);

    await expectLater(env.store.readAttachmentForExport(attachment['id'] as String),
        throwsStateError);
    expect(() => env.store.deleteAttachment(attachment['id'] as String),
        throwsStateError);
    expect(env.store.database.query('SELECT id FROM attachments WHERE id=?',
      [attachment['id']]), hasLength(1));
    expect(env.store.database.query(
      "SELECT event FROM audit_events WHERE event='attachment.export.denied' AND target_id=?",
      [attachment['id']],
    ), hasLength(1));
  });

  test('DICOM cannot be mislabeled administrative by direct storage call', () async {
    final patient = env.store.addPatient(name: 'مريض تصنيف وهمي', sex: 'male');
    await expectLater(env.store.addAttachmentBytes(
      patientId: patient.id, filename: 'scan.dcm', bytes: [1, 2, 3],
      category: 'administrative',
    ), throwsStateError);
  });
}
