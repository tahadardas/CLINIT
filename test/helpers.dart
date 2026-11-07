import 'dart:io';
import 'package:clinit/services/device_identity.dart';
import 'package:clinit/storage/clinic_store.dart';
import 'package:clinit/storage/database.dart';

/// In-process gateway so storage tests need no Flutter plugins and no real patient data.
class MemoryGateway implements DatabaseGateway {
  MemoryGateway(this.root);
  final String root;
  final Map<String, String> secrets = {};

  @override
  Future<String> supportDirectory() async => root;

  @override
  Future<String?> readSecret(String key) async => secrets[key];

  @override
  Future<void> writeSecret(String key, String value) async => secrets[key] = value;
}

class TestEnv {
  TestEnv._(this.directory, this.gateway, this.store);

  final Directory directory;
  final MemoryGateway gateway;
  final ClinicStore store;

  static const password = 'TestPass12345';

  static Future<TestEnv> create({String deviceName = 'جهاز الاختبار', int seed = 1}) async {
    final dir = await Directory.systemTemp.createTemp('clinit_test_');
    final gateway = MemoryGateway(dir.path);
    final identity = await DeviceIdentity.fromSeeds(
      deviceId: 'device-${seed.toString().padLeft(4, '0')}',
      name: deviceName,
      platform: 'windows',
      edSeed: List<int>.generate(32, (i) => (i + seed) % 256),
      xSeed: List<int>.generate(32, (i) => (i * 7 + seed) % 256),
    );
    final db = ClinicDatabase.openAt('${dir.path}${Platform.pathSeparator}clinit.db', ClinicDatabase.generateKeyHex());
    final store = ClinicStore.attach(db, identity);
    return TestEnv._(dir, gateway, store);
  }

  Future<void> configure() async {
    await store.configureClinic(
      clinicName: 'عيادة الاختبار',
      ownerName: 'طبيب الاختبار',
      password: password,
      currency: 'USD',
    );
  }

  /// Simulates an approved pairing: both devices trust each other and share one clinic identity.
  void linkPeer(TestEnv other) {
    final settings = store.database.query('SELECT k,v FROM settings');
    for (final r in settings) {
      other.store.database.execute(
        'INSERT INTO settings(k,v) VALUES(?,?) ON CONFLICT(k) DO UPDATE SET v=excluded.v',
        [r['k'], r['v']],
      );
    }
    other.store.database.execute("UPDATE settings SET v='1' WHERE k='sync_enabled'");
    other.store.database.execute(
      "UPDATE settings SET v=? WHERE k='coordinator_device_id'",
      [store.identity.deviceId],
    );
    for (final r in store.database.query('SELECT * FROM users')) {
      final columns = r.keys.toList();
      other.store.database.execute(
        'INSERT OR REPLACE INTO users(${columns.join(',')}) VALUES(${List.filled(columns.length, '?').join(',')})',
        r.values.toList(),
      );
    }
    _trust(other.store.database, store);
    _trust(store.database, other.store);
    store.database.execute("UPDATE settings SET v='1' WHERE k='sync_enabled'");
  }

  static void _trust(ClinicDatabase target, ClinicStore source) {
    final row = source.database.query('SELECT * FROM devices WHERE id=?', [source.identity.deviceId]).first;
    final columns = row.keys.toList();
    target.execute(
      'INSERT OR REPLACE INTO devices(${columns.join(',')}) VALUES(${List.filled(columns.length, '?').join(',')})',
      row.values.toList(),
    );
    target.execute("UPDATE devices SET status='active' WHERE id=?", [source.identity.deviceId]);
  }

  Future<void> dispose() async {
    store.close();
    try {
      await directory.delete(recursive: true);
    } catch (_) {}
  }
}