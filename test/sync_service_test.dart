import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:clinit/domain/canonical.dart';
import 'package:clinit/services/sync_service.dart';
import 'package:clinit/storage/clinic_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  late TestEnv a;
  late TestEnv b;
  late SyncService sa;
  late SyncService sb;

  setUp(() async {
    a = await TestEnv.create(deviceName: 'جهاز المنسق', seed: 1);
    await a.configure();
    b = await TestEnv.create(deviceName: 'جهاز الاستقبال', seed: 2);
    a.linkPeer(b);
    await a.store.login('owner', TestEnv.password);
    await b.store.login('owner', TestEnv.password);
    sa = SyncService(store: a.store, port: 47951, autoInterval: null, enableDiscovery: false, chunkSize: 65536);
    sb = SyncService(store: b.store, port: 47961, autoInterval: null, enableDiscovery: false, chunkSize: 65536);
    await sa.start();
    await sb.start();
  });

  tearDown(() async {
    await sa.stop();
    await sb.stop();
    await a.dispose();
    await b.dispose();
  });

  test('two devices replicate over an authenticated encrypted channel', () async {
    final patient = a.store.addPatient(name: 'مريض الشبكة', sex: 'male', phone: '0500000001');
    final result = await sa.syncWith('127.0.0.1', sb.boundPort);
    expect(result.ok, isTrue, reason: result.error);
    expect(result.peerDeviceId, b.store.identity.deviceId);
    expect(result.pushed, greaterThanOrEqualTo(1));
    final rows = b.store.database.query('SELECT * FROM patients WHERE id=?', [patient.id]);
    expect(rows, hasLength(1));
    expect(rows.first['name'], 'مريض الشبكة');
    expect(a.store.database.query("SELECT * FROM outbox WHERE delivery_state='pending'"), isEmpty);
    final events = b.store.database.query("SELECT * FROM sync_events WHERE direction='in'");
    expect(events, isNotEmpty);
    expect(jsonEncode(events).contains('مريض الشبكة'), isFalse, reason: 'سجل الأحداث يجب ألا يحمل بيانات مرضى');
  });

  test('replication is bidirectional and idempotent across reconnects', () async {
    a.store.addPatient(name: 'مريض من المنسق', sex: 'male');
    expect((await sa.syncWith('127.0.0.1', sb.boundPort)).ok, isTrue);
    b.store.addPatient(name: 'مريض من الاستقبال', sex: 'female');
    expect((await sb.syncWith('127.0.0.1', sa.boundPort)).ok, isTrue);

    for (final store in [a.store, b.store]) {
      final names = store.database.query('SELECT name FROM patients ORDER BY name').map((r) => r['name']).toList();
      expect(names, ['مريض من الاستقبال', 'مريض من المنسق']);
    }
    final again = await sa.syncWith('127.0.0.1', sb.boundPort);
    expect(again.ok, isTrue, reason: again.error);
    expect(again.pushed, 0);
    expect(again.pulled, 0);
    expect(b.store.database.query('SELECT COUNT(*) AS c FROM patients').first['c'], 2);
    expect(b.store.database.query("SELECT * FROM inbox_operations WHERE result='rejected'"), isEmpty);
  });

  test('an unknown device cannot pull data until the owner approves pairing', () async {
    final c = await TestEnv.create(deviceName: 'جهاز جديد', seed: 3);
    addTearDown(c.dispose);
    final sc = SyncService(store: c.store, port: 47971, autoInterval: null, enableDiscovery: false);
    expect(c.store.configured, isFalse);

    final refused = await sc.syncWith('127.0.0.1', sa.boundPort);
    expect(refused.ok, isFalse);
    expect(refused.error, contains('بصمة'));
    expect(c.store.database.query('SELECT * FROM patients'), isEmpty);

    sc.confirmFingerprint(a.store.identity.deviceId, a.store.identity.fingerprint);
    final pending = await sc.syncWith('127.0.0.1', sa.boundPort);
    expect(pending.pairingPending, isTrue);
    expect(c.store.configured, isFalse);
    final requests = a.store.database.query("SELECT * FROM pairing_requests WHERE status='pending'");
    expect(requests, hasLength(1));
    expect(requests.first['device_id'], c.store.identity.deviceId);
    expect(requests.first['fingerprint'], c.store.identity.fingerprint);
    expect(requests.first['code'], sc.pairingCode);

    a.store.approvePairing(requests.first['id'] as String);
    final joined = await sc.syncWith('127.0.0.1', sa.boundPort);
    expect(joined.ok, isTrue, reason: joined.error);
    expect(c.store.configured, isTrue);
    expect(c.store.clinicId, a.store.clinicId);
    await c.store.login('owner', TestEnv.password);
    expect(c.store.isOwner, isTrue);
    await sc.stop();
  });

  test('a hello signed with the wrong key is rejected against the pinned key', () async {
    final c = await TestEnv.create(deviceName: 'جهاز منتحل', seed: 4);
    addTearDown(c.dispose);
    final hello = <String, Object?>{
      'type': 'hello',
      'protocol_version': ClinicStore.protocolVersion,
      'min_protocol': ClinicStore.protocolVersion,
      'clinic_id': a.store.clinicId,
      'device_id': b.store.identity.deviceId,
      'device_name': b.store.identity.name,
      'platform': 'windows',
      'public_key': b.store.identity.publicKey,
      'schema_version': 4,
      'policy_version': 0,
      'coordinator_epoch': 1,
      'x_public': base64Encode(c.store.identity.xPublicBytes),
      'nonce': base64Encode(List<int>.filled(16, 7)),
      'listen_port': 0,
    };
    hello['signature'] = await c.store.identity.sign(utf8.encode(canonicalJson(hello)));
    final answer = await _rawExchange(sa.boundPort, hello);
    expect(answer['type'], 'reject');
    expect(answer['reason'], 'signature');
    expect(b.store.database.query('SELECT * FROM patients'), isEmpty);
  });

  test('a plaintext frame cannot reach the sealed session', () async {
    final answer = await _rawExchange(sa.boundPort, {'type': 'pull', 'after_sequence': 0, 'limit': 10});
    expect(answer['type'], 'reject');
    expect(answer['reason'], 'handshake');
  });

  test('attachments transfer in verified chunks and are encrypted at rest', () async {
    final patient = a.store.addPatient(name: 'مريض المرفقات', sex: 'male');
    expect((await sa.syncWith('127.0.0.1', sb.boundPort)).ok, isTrue);

    final bytes = Uint8List.fromList(List<int>.generate(300 * 1024, (i) => (i * 31 + 7) % 251));
    final file = File('${a.directory.path}${Platform.pathSeparator}scan.dat');
    await file.writeAsBytes(bytes, flush: true);
    final attachment = await a.store.addAttachment(patientId: patient.id, filePath: file.path);

    final result = await sa.syncWith('127.0.0.1', sb.boundPort);
    expect(result.ok, isTrue, reason: result.error);
    expect(result.attachmentsSent, 1);
    final received = await b.store.readAttachmentBytes(attachment['id'] as String);
    expect(received, bytes);
    expect(b.store.transfers(state: 'verified'), hasLength(1));
    expect(a.store.transfers(state: 'verified'), hasLength(1));
    expect(b.store.transfers().first['transferred_bytes'], bytes.length);

    final dir = await b.store.attachmentDirectory();
    final stored = await File('$dir${Platform.pathSeparator}${attachment['sha256']}.enc').readAsBytes();
    expect(stored.length, bytes.length + 28);
    expect(stored.sublist(28), isNot(bytes));

    final repeat = await sa.syncWith('127.0.0.1', sb.boundPort);
    expect(repeat.ok, isTrue);
    expect(repeat.attachmentsSent, 0);
  });

  test('the same file attached to two patients replicates both records', () async {
    final p1 = a.store.addPatient(name: 'مريض أول', sex: 'male');
    final p2 = a.store.addPatient(name: 'مريض ثان', sex: 'female');
    expect((await sa.syncWith('127.0.0.1', sb.boundPort)).ok, isTrue);
    final bytes = Uint8List.fromList(List<int>.generate(9000, (i) => (i * 13 + 5) % 251));
    final file = File('${a.directory.path}${Platform.pathSeparator}same.dat');
    await file.writeAsBytes(bytes, flush: true);
    final first = await a.store.addAttachment(patientId: p1.id, filePath: file.path);
    final second = await a.store.addAttachment(patientId: p2.id, filePath: file.path);

    final result = await sa.syncWith('127.0.0.1', sb.boundPort);
    expect(result.ok, isTrue, reason: result.error);
    expect(result.attachmentsSent, 2);
    expect(await b.store.readAttachmentBytes(first['id'] as String), bytes);
    expect(await b.store.readAttachmentBytes(second['id'] as String), bytes);
    expect(b.store.attachmentsFor(p2.id), hasLength(1));
  });

  test('a device without clinical scope receives no encounters or attachments', () async {
    final patient = a.store.addPatient(name: 'مريض مقيد النطاق', sex: 'female', allergies: 'بنسلين', history: 'سكري');
    a.store.setDeviceClinicalAccess(b.store.identity.deviceId, false);
    final bytes = Uint8List.fromList(List<int>.generate(4096, (i) => i % 256));
    final file = File('${a.directory.path}${Platform.pathSeparator}private.dat');
    await file.writeAsBytes(bytes, flush: true);
    await a.store.addAttachment(patientId: patient.id, filePath: file.path);

    final result = await sa.syncWith('127.0.0.1', sb.boundPort);
    expect(result.ok, isTrue, reason: result.error);
    expect(result.attachmentsSent, 0);
    final rows = b.store.database.query('SELECT * FROM patients WHERE id=?', [patient.id]);
    expect(rows, hasLength(1));
    expect(rows.first['allergies'], '');
    expect(rows.first['history'], '');
    expect(b.store.database.query('SELECT * FROM attachments'), isEmpty);
    expect(b.store.database.query('SELECT * FROM encounters'), isEmpty);
  });

  test('a stale checkpoint catches up after the service restarts', () async {
    a.store.addPatient(name: 'مريض قبل إعادة التشغيل', sex: 'male');
    expect((await sb.syncWith('127.0.0.1', sa.boundPort)).ok, isTrue);
    final checkpoint = b.store.peerInboundSequence(a.store.identity.deviceId);
    expect(checkpoint, greaterThan(0));

    await sb.stop();
    final restarted = SyncService(store: b.store, port: 47961, autoInterval: null, enableDiscovery: false);
    await restarted.start();
    a.store.addPatient(name: 'مريض بعد إعادة التشغيل', sex: 'female');
    final caught = await restarted.syncWith('127.0.0.1', sa.boundPort);
    expect(caught.ok, isTrue, reason: caught.error);
    expect(caught.pulled, 1);
    expect(b.store.peerInboundSequence(a.store.identity.deviceId), a.store.logHeadSequence);
    expect(b.store.database.query('SELECT COUNT(*) AS c FROM patients').first['c'], 2);
    await restarted.stop();
    sb = SyncService(store: b.store, port: 47961, autoInterval: null, enableDiscovery: false);
  });

  test('an unreachable peer is reported without throwing and backs off', () async {
    expect((await sa.syncWith('127.0.0.1', sb.boundPort)).ok, isTrue);
    final endpoint = sb.boundPort;
    await sb.stop();
    final result = await sa.syncWith('127.0.0.1', endpoint, expectedDeviceId: b.store.identity.deviceId);
    expect(result.ok, isFalse);
    expect(result.error, isNotEmpty);
    expect(sa.state, SyncConnectionState.error);
    final peer = sa.peers.where((p) => p.deviceId == b.store.identity.deviceId).single;
    expect(peer.failures, 1);
    expect(peer.nextRetry, isNotNull);
    expect(DateTime.now().isBefore(peer.nextRetry!), isTrue);
  });
}

/// Speaks the raw length-prefixed framing without deriving a channel.
Future<Map<String, Object?>> _rawExchange(int port, Map<String, Object?> message) async {
  final socket = await Socket.connect('127.0.0.1', port, timeout: const Duration(seconds: 5));
  final body = utf8.encode(jsonEncode(message));
  final header = ByteData(4)..setUint32(0, body.length);
  socket.add(header.buffer.asUint8List());
  socket.add(body);
  await socket.flush();
  final completer = Completer<Map<String, Object?>>();
  final buffer = BytesBuilder();
  final subscription = socket.listen((data) {
    buffer.add(data);
    final bytes = buffer.toBytes();
    if (bytes.length < 4) return;
    final length = ByteData.sublistView(bytes, 0, 4).getUint32(0);
    if (bytes.length < 4 + length) return;
    if (!completer.isCompleted) {
      completer.complete(jsonDecode(utf8.decode(bytes.sublist(4, 4 + length))) as Map<String, Object?>);
    }
  });
  try {
    return await completer.future.timeout(const Duration(seconds: 5));
  } finally {
    await subscription.cancel();
    socket.destroy();
  }
}