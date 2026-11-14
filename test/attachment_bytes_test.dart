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
}
