import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:cryptography/cryptography.dart';
import 'package:crypto/crypto.dart' as digest;
import '../domain/canonical.dart';
import '../storage/database.dart';

/// Per-device asymmetric identity. Private seeds live only in the OS secret store.
class DeviceIdentity {
  DeviceIdentity._({
    required this.deviceId,
    required this.name,
    required this.platform,
    required this.edKeyPair,
    required this.xKeyPair,
    required this.edPublicBytes,
    required this.xPublicBytes,
  });

  final String deviceId;
  final String name;
  final String platform;
  final SimpleKeyPair edKeyPair;
  final SimpleKeyPair xKeyPair;
  final List<int> edPublicBytes;
  final List<int> xPublicBytes;

  String get publicKey => base64Encode(edPublicBytes);
  String get xPublicKey => base64Encode(xPublicBytes);

  /// Short human-verifiable fingerprint shown during pairing.
  String get fingerprint => fingerprintFor(edPublicBytes);

  static String fingerprintFor(List<int> publicKeyBytes) {
    final hashHex = digest.sha256.convert(publicKeyBytes).toString().toUpperCase();
    return List.generate(4, (i) => hashHex.substring(i * 4, i * 4 + 4)).join(' ');
  }

  Future<String> sign(List<int> bytes) async {
    final signature = await Ed25519().sign(bytes, keyPair: edKeyPair);
    return base64Encode(signature.bytes);
  }

  static Future<bool> verify({
    required String publicKeyBase64,
    required List<int> bytes,
    required String signatureBase64,
  }) async {
    try {
      final pub = SimplePublicKey(base64Decode(publicKeyBase64), type: KeyPairType.ed25519);
      final sig = Signature(base64Decode(signatureBase64), publicKey: pub);
      return await Ed25519().verify(bytes, signature: sig);
    } catch (_) {
      return false;
    }
  }

  static Future<DeviceIdentity> load(
    DatabaseGateway gateway, {
    required String name,
    String? platform,
  }) async {
    final rng = Random.secure();
    Future<List<int>> seedFor(String key) async {
      final existing = await gateway.readSecret(key);
      if (existing != null && existing.isNotEmpty) return base64Decode(existing);
      final seed = List<int>.generate(32, (_) => rng.nextInt(256));
      await gateway.writeSecret(key, base64Encode(seed));
      return seed;
    }

    final edSeed = await seedFor(DatabaseKeys.deviceSeed);
    final xSeed = await seedFor(DatabaseKeys.deviceXSeed);
    final edPair = await Ed25519().newKeyPairFromSeed(edSeed);
    final xPair = await X25519().newKeyPairFromSeed(xSeed);
    final edPub = await edPair.extractPublicKey();
    final xPub = await xPair.extractPublicKey();
    final id = digest.sha256.convert(edPub.bytes).toString().substring(0, 32);
    return DeviceIdentity._(
      deviceId: id,
      name: name,
      platform: platform ?? (Platform.isWindows ? 'windows' : Platform.isAndroid ? 'android' : 'other'),
      edKeyPair: edPair,
      xKeyPair: xPair,
      edPublicBytes: edPub.bytes,
      xPublicBytes: xPub.bytes,
    );
  }

  /// Test/issuer helper: identity from explicit seeds without a secret store.
  static Future<DeviceIdentity> fromSeeds({
    required String deviceId,
    required String name,
    required String platform,
    required List<int> edSeed,
    required List<int> xSeed,
  }) async {
    final edPair = await Ed25519().newKeyPairFromSeed(edSeed);
    final xPair = await X25519().newKeyPairFromSeed(xSeed);
    final edPub = await edPair.extractPublicKey();
    final xPub = await xPair.extractPublicKey();
    return DeviceIdentity._(
      deviceId: deviceId,
      name: name,
      platform: platform,
      edKeyPair: edPair,
      xKeyPair: xPair,
      edPublicBytes: edPub.bytes,
      xPublicBytes: xPub.bytes,
    );
  }
}

/// Role in the authenticated handshake.
enum SecureChannelRole {
  initiator,
  responder,
}

/// Ephemeral authenticated encryption channel: X25519 ECDH -> HKDF-SHA256 -> AES-GCM.
/// Uses distinct derived keys for each direction (A->B and B->A) with role-tagged nonces
/// and monotonic sequence verification to prevent nonce collisions and replay attacks.
class SecureChannel {
  SecureChannel._({
    required this.role,
    required this.sendKey,
    required this.recvKey,
    required this.transcriptHash,
  });

  final SecureChannelRole role;
  final SecretKey sendKey;
  final SecretKey recvKey;
  final String transcriptHash;

  int _sendCounter = 0;
  int _recvCounter = 0;
  bool _isClosed = false;

  bool get isClosed => _isClosed;
  int get sendCounter => _sendCounter;
  int get recvCounter => _recvCounter;

  static Future<SecureChannel> derive({
    required SimpleKeyPair localEphemeral,
    required List<int> remotePublicBytes,
    required String transcript,
    required SecureChannelRole role,
  }) async {
    final remote = SimplePublicKey(remotePublicBytes, type: KeyPairType.x25519);
    final shared = await X25519().sharedSecretKey(keyPair: localEphemeral, remotePublicKey: remote);
    final hash = digest.sha256.convert(utf8.encode(transcript)).bytes;
    final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);

    // Derive distinct directional keys using domain-separated HKDF info tags
    final initToRespKey = await hkdf.deriveKey(
      secretKey: shared,
      nonce: hash,
      info: utf8.encode('CLINIT-CHANNEL-V1:INITIATOR-TO-RESPONDER'),
    );
    final respToInitKey = await hkdf.deriveKey(
      secretKey: shared,
      nonce: hash,
      info: utf8.encode('CLINIT-CHANNEL-V1:RESPONDER-TO-INITIATOR'),
    );

    final SecretKey sKey;
    final SecretKey rKey;
    if (role == SecureChannelRole.initiator) {
      sKey = initToRespKey;
      rKey = respToInitKey;
    } else {
      sKey = respToInitKey;
      rKey = initToRespKey;
    }

    return SecureChannel._(
      role: role,
      sendKey: sKey,
      recvKey: rKey,
      transcriptHash: hexEncode(hash),
    );
  }

  Future<Map<String, String>> seal(Map<String, dynamic> message) async {
    if (_isClosed) {
      throw StateError('القناة الآمنة مغلقة');
    }
    try {
      final directionByte = role == SecureChannelRole.initiator ? 0x01 : 0x02;
      final nonce = _nonce(directionByte, _sendCounter++);
      final plaintext = utf8.encode(canonicalJson(message));
      final box = await AesGcm.with256bits().encrypt(
        plaintext,
        secretKey: sendKey,
        nonce: nonce,
        aad: utf8.encode(transcriptHash),
      );
      return {
        'n': base64Encode(nonce),
        'c': base64Encode(box.cipherText),
        't': base64Encode(box.mac.bytes),
      };
    } catch (_) {
      close();
      rethrow;
    }
  }

  Future<Map<String, dynamic>> open(Map<String, dynamic> envelope) async {
    if (_isClosed) {
      throw StateError('القناة الآمنة مغلقة');
    }
    try {
      final nonceRaw = envelope['n'] as String?;
      final cipherRaw = envelope['c'] as String?;
      final tagRaw = envelope['t'] as String?;
      if (nonceRaw == null || cipherRaw == null || tagRaw == null) {
        throw StateError('حقول الظرف المشفر ناقصة');
      }
      final nonce = base64Decode(nonceRaw);
      final directionByte = role == SecureChannelRole.initiator ? 0x02 : 0x01;
      final expected = _nonce(directionByte, _recvCounter);
      if (!_constantTimeEquals(nonce, expected)) {
        throw StateError('ترتيب رسائل القناة غير صحيح (احتمال إعادة إرسال)');
      }
      final box = SecretBox(
        base64Decode(cipherRaw),
        nonce: nonce,
        mac: Mac(base64Decode(tagRaw)),
      );
      final plaintext = await AesGcm.with256bits().decrypt(
        box,
        secretKey: recvKey,
        aad: utf8.encode(transcriptHash),
      );
      _recvCounter++;
      return jsonDecode(utf8.decode(plaintext)) as Map<String, dynamic>;
    } catch (_) {
      close();
      rethrow;
    }
  }

  void close() {
    _isClosed = true;
  }

  static List<int> _nonce(int directionByte, int counter) {
    final bytes = List<int>.filled(12, 0);
    bytes[0] = directionByte & 0xff;
    var v = counter;
    for (var i = 11; i >= 4; i--) {
      bytes[i] = v & 0xff;
      v >>= 8;
    }
    return bytes;
  }

  static bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}
