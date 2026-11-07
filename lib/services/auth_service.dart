import 'dart:convert';
import 'dart:math';
import 'package:cryptography/cryptography.dart';

/// Password hashing with PBKDF2-HMAC-SHA256 and per-user salts.
/// Iteration counts are stored per user so existing accounts keep working after upgrades.
class PasswordService {
  PasswordService._();

  static const defaultIterations = 310000;
  static const legacyIterations = 210000;
  static const minLength = 12;
  static const maxFailedAttempts = 5;
  static const lockoutMinutes = 15;

  static String randomSalt() {
    final rng = Random.secure();
    return base64UrlEncode(List<int>.generate(24, (_) => rng.nextInt(256)));
  }

  static Future<String> derive(String password, String salt, {int iterations = defaultIterations}) async {
    final kdf = Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: iterations, bits: 256);
    final key = await kdf.deriveKey(
      secretKey: SecretKey(utf8.encode(password)),
      nonce: base64Url.decode(salt),
    );
    return base64UrlEncode(await key.extractBytes());
  }

  static bool same(String a, String b) {
    if (a.length != b.length) return false;
    var x = 0;
    for (var i = 0; i < a.length; i++) {
      x |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return x == 0;
  }

  static String? validateStrength(String password) {
    if (password.length < minLength) return 'كلمة المرور يجب ألا تقل عن $minLength حرفاً';
    if (!RegExp(r'[A-Za-z\u0600-\u06FF]').hasMatch(password)) return 'يجب أن تحتوي على حرف واحد على الأقل';
    if (!RegExp(r'\d').hasMatch(password)) return 'يجب أن تحتوي على رقم واحد على الأقل';
    return null;
  }

  /// Human-transcribable recovery secret for backup archives (not stored in the DB).
  static String randomRecoveryPhrase() {
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rng = Random.secure();
    final groups = List.generate(6, (_) {
      return List.generate(5, (_) => alphabet[rng.nextInt(alphabet.length)]).join();
    });
    return groups.join('-');
  }

  static bool isValidRecoveryPhrase(String value) =>
      RegExp(r'^[A-Z2-9]{5}(-[A-Z2-9]{5}){5}$').hasMatch(value.trim().toUpperCase());
}
