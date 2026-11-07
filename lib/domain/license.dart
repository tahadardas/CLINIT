import 'canonical.dart';

/// Commercial license claims. The signing key never ships with the client app.
class LicenseClaims {
  const LicenseClaims({
    required this.format,
    required this.licenseId,
    required this.clinicId,
    required this.revision,
    required this.plan,
    required this.maxActiveUsers,
    required this.maxRegisteredDevices,
    required this.maxDoctors,
    required this.enabledModules,
    required this.validFrom,
    required this.validUntil,
    required this.issuerKeyId,
    required this.holder,
  });

  final int format;
  final String licenseId;
  final String clinicId;
  final int revision;
  final String plan;
  final int maxActiveUsers;
  final int maxRegisteredDevices;
  final int maxDoctors;
  final List<String> enabledModules;
  final String validFrom;
  final String? validUntil;
  final String issuerKeyId;
  final String holder;

  factory LicenseClaims.fromJson(Map<String, dynamic> j) => LicenseClaims(
        format: (j['format'] as num?)?.toInt() ?? 0,
        licenseId: j['license_id']?.toString() ?? '',
        clinicId: j['clinic_id']?.toString() ?? '',
        revision: (j['revision'] as num?)?.toInt() ?? 0,
        plan: j['plan']?.toString() ?? '',
        maxActiveUsers: (j['max_active_users'] as num?)?.toInt() ?? 0,
        maxRegisteredDevices: (j['max_registered_devices'] as num?)?.toInt() ?? 0,
        maxDoctors: (j['max_doctors'] as num?)?.toInt() ?? 0,
        enabledModules: (j['enabled_modules'] as List?)?.map((e) => e.toString()).toList() ?? const [],
        validFrom: j['valid_from']?.toString() ?? '',
        validUntil: j['valid_until']?.toString(),
        issuerKeyId: j['issuer_key_id']?.toString() ?? '',
        holder: j['holder']?.toString() ?? '',
      );

  Map<String, dynamic> toJson() => {
        'format': format,
        'license_id': licenseId,
        'clinic_id': clinicId,
        'revision': revision,
        'plan': plan,
        'max_active_users': maxActiveUsers,
        'max_registered_devices': maxRegisteredDevices,
        'max_doctors': maxDoctors,
        'enabled_modules': enabledModules.toList()..sort(),
        'valid_from': validFrom,
        'valid_until': validUntil,
        'issuer_key_id': issuerKeyId,
        'holder': holder,
      };

  /// Canonical bytes that the issuer signs and the client verifies.
  String canonicalPayload() => canonicalJson(toJson());

  bool allowsModule(String module) =>
      module == 'core' || enabledModules.contains(module);

  bool get isExpired {
    final until = DateTime.tryParse(validUntil ?? '');
    if (until == null) return false;
    final end = DateTime(until.year, until.month, until.day, 23, 59, 59);
    return DateTime.now().isAfter(end);
  }

  bool get isNotYetValid {
    final from = DateTime.tryParse(validFrom);
    if (from == null) return false;
    return DateTime.now().isBefore(DateTime(from.year, from.month, from.day));
  }
}

enum LicenseProblem {
  malformed,
  unsupportedFormat,
  invalidSignature,
  clinicMismatch,
  expired,
  notYetValid,
  revisionReplay,
  missingIssuerKey,
}

class LicenseEvaluation {
  const LicenseEvaluation({
    required this.claims,
    required this.problems,
    required this.warnings,
    required this.blocksNewUsers,
    required this.blocksNewDevices,
    required this.blocksNewDoctors,
  });

  final LicenseClaims? claims;
  final List<LicenseProblem> problems;
  final List<String> warnings;
  final bool blocksNewUsers;
  final bool blocksNewDevices;
  final bool blocksNewDoctors;

  bool get isValid => problems.isEmpty && claims != null;
  bool get isOperational => isValid || problems.every((p) =>
      p == LicenseProblem.expired); // expired licenses keep read-only records access

  String get stateLabel {
    if (claims == null) return 'لا يوجد ترخيص';
    if (problems.contains(LicenseProblem.invalidSignature)) return 'توقيع غير صالح';
    if (problems.contains(LicenseProblem.clinicMismatch)) return 'ترخيص لعيادة أخرى';
    if (problems.contains(LicenseProblem.revisionReplay)) return 'إصدار أقدم مرفوض';
    if (problems.contains(LicenseProblem.expired)) return 'منتهي الصلاحية';
    if (problems.contains(LicenseProblem.notYetValid)) return 'غير ساري بعد';
    if (problems.isNotEmpty) return 'غير صالح';
    return 'ساري';
  }
}

class LicenseRules {
  LicenseRules._();

  static const supportedFormat = 1;

  /// Pure evaluation. Signature verification is injected so this stays testable.
  static LicenseEvaluation evaluate({
    required LicenseClaims claims,
    required bool signatureValid,
    required String clinicId,
    required int installedRevision,
    required int activeUsers,
    required int registeredDevices,
    required int activeDoctors,
  }) {
    final problems = <LicenseProblem>[];
    final warnings = <String>[];

    if (claims.format != supportedFormat) problems.add(LicenseProblem.unsupportedFormat);
    if (claims.licenseId.isEmpty || claims.clinicId.isEmpty || claims.issuerKeyId.isEmpty) {
      problems.add(LicenseProblem.malformed);
    }
    if (!signatureValid) problems.add(LicenseProblem.invalidSignature);
    if (claims.clinicId != clinicId) problems.add(LicenseProblem.clinicMismatch);
    if (claims.isExpired) problems.add(LicenseProblem.expired);
    if (claims.isNotYetValid) problems.add(LicenseProblem.notYetValid);
    if (installedRevision > 0 && claims.revision < installedRevision) {
      problems.add(LicenseProblem.revisionReplay);
    }

    final blocksUsers = activeUsers > claims.maxActiveUsers;
    final blocksDevices = registeredDevices > claims.maxRegisteredDevices;
    final blocksDoctors = activeDoctors > claims.maxDoctors;
    if (blocksUsers) warnings.add('عدد المستخدمين النشطين يتجاوز حد الترخيص (${claims.maxActiveUsers})');
    if (blocksDevices) warnings.add('عدد الأجهزة المسجلة يتجاوز حد الترخيص (${claims.maxRegisteredDevices})');
    if (blocksDoctors) warnings.add('عدد الأطباء يتجاوز حد الترخيص (${claims.maxDoctors})');

    return LicenseEvaluation(
      claims: claims,
      problems: problems,
      warnings: warnings,
      blocksNewUsers: blocksUsers,
      blocksNewDevices: blocksDevices,
      blocksNewDoctors: blocksDoctors,
    );
  }

  /// Safe records access must remain available even when a license expires.
  static bool allowsRecordsAccess(LicenseEvaluation? evaluation) => true;
}
