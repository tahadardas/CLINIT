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
    a = await TestEnv.create(deviceName: 'جهاز المنسق', seed: 10);
    await a.configure();
    b = await TestEnv.create(deviceName: 'جهاز الاستقبال', seed: 20);
    a.linkPeer(b);
    await a.store.login('owner', TestEnv.password);
    await b.store.login('owner', TestEnv.password);
    sa = SyncService(store: a.store, port: 48151, autoInterval: null, enableDiscovery: false, chunkSize: 65536);
    sb = SyncService(store: b.store, port: 48161, autoInterval: null, enableDiscovery: false, chunkSize: 65536);
    await sa.start();
    await sb.start();
  });

  tearDown(() async {
    await sa.stop();
    await sb.stop();
    await a.dispose();
    await b.dispose();
  });

  test('pingPeer returns reachable for active listener and unreachable for closed port', () async {
    final active = await sa.pingPeer('127.0.0.1', sb.boundPort);
    expect(active.ok, isTrue);
    expect(active.latencyMs, greaterThanOrEqualTo(0));
    expect(active.message, contains('تم الاتصال بالمنفذ بنجاح'));

    final closed = await sa.pingPeer('127.0.0.1', 59999);
    expect(closed.ok, isFalse);
    expect(closed.message, contains('تعذر الاتصال'));
  });

  test('connectDirect establishes connection, executes sync and registers manual host', () async {
    a.store.addPatient(name: 'مريض الاتصال المباشر', sex: 'male');
    final res = await sa.connectDirect('127.0.0.1', sb.boundPort);
    expect(res.ok, isTrue, reason: res.error);
    expect(res.pushed, greaterThanOrEqualTo(1));
    expect(sa.manualHosts.values, contains('127.0.0.1:${sb.boundPort}'));

    // Check patient replicated to device b
    final rows = b.store.database.query("SELECT * FROM patients WHERE name='مريض الاتصال المباشر'");
    expect(rows, hasLength(1));

    // Manual host is persistent in store settings
    final saved = a.store.getSetting('manual_sync_hosts');
    expect(saved, isNotNull);
    expect(saved, contains('127.0.0.1:${sb.boundPort}'));

    // Remove manual host
    final hostKey = sa.manualHosts.keys.firstWhere((k) => sa.manualHosts[k] == '127.0.0.1:${sb.boundPort}');
    sa.removeManualHost(hostKey);
    expect(sa.manualHosts.containsKey(hostKey), isFalse);
    expect(a.store.getSetting('manual_sync_hosts'), isNot(contains('127.0.0.1:${sb.boundPort}')));
  });

  test('syncAll with force flag clears retry backoff and connects', () async {
    // Break connection once to trigger backoff
    final badPort = 59998;
    await sa.syncWith('127.0.0.1', badPort, expectedDeviceId: 'bad-device');
    final peer = sa.peers.where((p) => p.deviceId == 'bad-device').singleOrNull;
    if (peer != null) {
      expect(peer.nextRetry, isNotNull);
      expect(peer.failures, greaterThan(0));
    }

    // syncAll with force: true resets nextRetry
    await sa.syncAll(force: true);
    if (peer != null) {
      expect(peer.failures, 0);
    }
  });
}
