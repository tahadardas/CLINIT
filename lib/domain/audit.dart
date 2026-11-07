import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'canonical.dart';
import 'models.dart';

/// Append-only audit chain. Each event commits the hash of the previous event,
/// so silent deletion or modification of a historical row is detectable.
class AuditChain {
  AuditChain._();

  static const genesis = '0000000000000000000000000000000000000000000000000000000000000000';

  static String compute({
    required String prevHash,
    required String id,
    required String actorId,
    required String deviceId,
    required String event,
    required String targetId,
    required String createdAt,
    required String details,
  }) {
    final payload = canonicalJson({
      'prev': prevHash,
      'id': id,
      'actor': actorId,
      'device': deviceId,
      'event': event,
      'target': targetId,
      'at': createdAt,
      'details': details,
    });
    return sha256.convert(utf8.encode(payload)).toString();
  }

  /// Verifies ordering, linkage and hashes. Returns null when valid.
  static String? verify(List<AuditEvent> events) {
    var prev = genesis;
    DateTime? prevAt;
    for (final e in events) {
      if (e.prevHash != prev) {
        return 'انقطاع سلسلة التدقيق عند الحدث ${e.id}';
      }
      final expected = compute(
        prevHash: e.prevHash,
        id: e.id,
        actorId: e.actorId,
        deviceId: '',
        event: e.event,
        targetId: e.targetId,
        createdAt: e.createdAt.toUtc().toIso8601String(),
        details: e.details,
      );
      if (expected != e.hash) {
        return 'تلاعب مكتشف في الحدث ${e.id}';
      }
      if (prevAt != null && e.createdAt.isBefore(prevAt)) {
        return 'ترتيب زمني غير صحيح عند الحدث ${e.id}';
      }
      prev = e.hash;
      prevAt = e.createdAt;
    }
    return null;
  }
}
