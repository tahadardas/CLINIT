import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import '../storage/database.dart';

/// Windows stores secrets through DPAPI, Android through the Keystore-backed
/// preferences. Neither the database key nor the device seed ever touches disk
/// in plaintext, and nothing is written to logs.
class FlutterGateway implements DatabaseGateway {
  FlutterGateway();

  // resetOnError must stay false: the plugin default wipes the Keystore on any
  // decryption error, which for us means destroying the database key and every
  // patient record it protects. Failing loudly is the only safe behaviour.
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
  );

  String? _supportPath;

  @override
  Future<String> supportDirectory() async {
    final cached = _supportPath;
    if (cached != null) return cached;
    final dir = await getApplicationSupportDirectory();
    return _supportPath = dir.path;
  }

  @override
  Future<String?> readSecret(String key) => _storage.read(key: key);

  @override
  Future<void> writeSecret(String key, String value) => _storage.write(key: key, value: value);
}