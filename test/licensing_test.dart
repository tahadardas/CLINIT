import 'dart:convert';
import 'package:clinit/storage/clinic_store.dart';
import 'package:clinit/storage/database.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  group('Licensing Hardening & Key Rollover (Phase B.5)', () {
    late TestEnv env;
    late SimpleKeyPair issuerPairA;
    late SimpleKeyPair issuerPairB;
    late String pubKeyA;
    late String pubKeyB;

    setUp(() async {
      env = await TestEnv.create(deviceName: 'جهاز الترخيص', seed: 201);
      await env.configure();
      await env.store.login('owner', TestEnv.password);

      issuerPairA = await Ed25519().newKeyPair();
      issuerPairB = await Ed25519().newKeyPair();
      pubKeyA = base64Encode((await issuerPairA.extractPublicKey()).bytes);
      pubKeyB = base64Encode((await issuerPairB.extractPublicKey()).bytes);
    });

    tearDown(() async {
      await env.dispose();
    });

    test('Initial issuer key can be pinned, but arbitrary overwrite is blocked without rollover proof', () async {
      expect(env.store.licensePublicKey, isNull);

      // Pin initial key
      env.store.setLicensePublicKey(pubKeyA);
      expect(env.store.licensePublicKey, equals(pubKeyA));

      // Attempting to overwrite pinned key with pubKeyB without rollover proof must throw StateError
      expect(
        () => env.store.setLicensePublicKey(pubKeyB),
        throwsA(isA<StateError>()),
      );
      expect(env.store.licensePublicKey, equals(pubKeyA));
    });

    test('Cryptographically signed key rollover successfully migrates issuer key', () async {
      env.store.setLicensePublicKey(pubKeyA);

      // Issuer A signs the rollover message to authorize Key B
      final rolloverMessage = utf8.encode('CLINIT-KEY-ROLLOVER:$pubKeyA->$pubKeyB');
      final rolloverSignature = base64Encode((await Ed25519().sign(rolloverMessage, keyPair: issuerPairA)).bytes);

      await env.store.rolloverLicensePublicKey(
        newPublicKeyBase64: pubKeyB,
        rolloverProofSignatureBase64: rolloverSignature,
      );

      expect(env.store.licensePublicKey, equals(pubKeyB));
      final auditRows = env.store.database.query("SELECT * FROM audit_events WHERE event='license.key_rollover'");
      expect(auditRows, isNotEmpty);
    });

    test('Key rollover with invalid or forged signature is rejected', () async {
      env.store.setLicensePublicKey(pubKeyA);

      // Forged signature (signed by B instead of current key A)
      final rolloverMessage = utf8.encode('CLINIT-KEY-ROLLOVER:$pubKeyA->$pubKeyB');
      final forgedSignature = base64Encode((await Ed25519().sign(rolloverMessage, keyPair: issuerPairB)).bytes);

      await expectLater(
        () => env.store.rolloverLicensePublicKey(
          newPublicKeyBase64: pubKeyB,
          rolloverProofSignatureBase64: forgedSignature,
        ),
        throwsA(isA<StateError>()),
      );

      // Key remains untouched
      expect(env.store.licensePublicKey, equals(pubKeyA));
    });

    test('Tampered or forged license fails verification and moduleEnabled fails safe', () async {
      env.store.setLicensePublicKey(pubKeyA);

      final claims = {
        'format': 1,
        'license_id': 'LIC-2026-TEST',
        'clinic_id': env.store.clinicId,
        'revision': 1,
        'plan': 'enterprise',
        'max_active_users': 10,
        'max_registered_devices': 5,
        'max_doctors': 3,
        'enabled_modules': ['dental', 'orthopedics', 'analytics'],
        'valid_from': '2026-01-01',
        'valid_until': '2030-01-01',
        'issuer_key_id': 'K1',
        'holder': 'عيادة الاختبار',
      };

      // Sign with pair B instead of pinned key A (forgery)
      final canonicalPayload = jsonEncode(claims);
      final forgedSig = base64Encode((await Ed25519().sign(utf8.encode(canonicalPayload), keyPair: issuerPairB)).bytes);

      final forgedDoc = jsonEncode({
        'payload': claims,
        'signature': forgedSig,
      });

      await expectLater(
        () => env.store.importLicense(forgedDoc),
        throwsA(isA<StateError>()),
      );

      // In presence of invalid or forged license, moduleEnabled fails safe
      expect(env.store.moduleEnabled('analytics'), isFalse);
    });

    test('Valid signed license activates permitted modules', () async {
      env.store.setLicensePublicKey(pubKeyA);

      final claims = {
        'format': 1,
        'license_id': 'LIC-2026-PASS',
        'clinic_id': env.store.clinicId,
        'revision': 1,
        'plan': 'enterprise',
        'max_active_users': 10,
        'max_registered_devices': 5,
        'max_doctors': 3,
        'enabled_modules': ['dental', 'orthopedics', 'analytics'],
        'valid_from': '2026-01-01',
        'valid_until': '2030-01-01',
        'issuer_key_id': 'K1',
        'holder': 'عيادة الاختبار',
      };

      final canonical = env.store.canonicalPayloadForTest(claims);
      final validSig = base64Encode((await Ed25519().sign(utf8.encode(canonical), keyPair: issuerPairA)).bytes);

      final doc = jsonEncode({
        'payload': claims,
        'signature': validSig,
      });

      final evaluation = await env.store.importLicense(doc);
      expect(evaluation.isValid, isTrue);
      expect(env.store.moduleEnabled('orthopedics'), isTrue);
      expect(env.store.moduleEnabled('analytics'), isTrue);
      expect(env.store.moduleEnabled('unlicensed_future_mod'), isFalse);

      await env.gateway.writeSecret(DatabaseKeys.dbKey, env.store.database.keyHex);
      final restarted = await ClinicStore.boot(env.gateway);
      addTearDown(restarted.close);
      expect(restarted.isCommercialLicensed, isTrue);
      env.store.database.execute(
        "UPDATE license_certificates SET signature=?,signature_valid=1 WHERE active=1",
        [base64Encode(List<int>.filled(64, 9))],
      );
      expect(env.store.isCommercialLicensed, isFalse);
      expect(restarted.isCommercialLicensed, isFalse);
      expect(await restarted.verifyInstalledLicense(), isFalse);
    });
  });
}

extension on ClinicStore {
  String canonicalPayloadForTest(Map<String, dynamic> j) {
    final modules = (j['enabled_modules'] as List).map((e) => e.toString()).toList()..sort();
    final sorted = {
      'clinic_id': j['clinic_id'],
      'enabled_modules': modules,
      'format': j['format'],
      'holder': j['holder'],
      'issuer_key_id': j['issuer_key_id'],
      'license_id': j['license_id'],
      'max_active_users': j['max_active_users'],
      'max_doctors': j['max_doctors'],
      'max_registered_devices': j['max_registered_devices'],
      'plan': j['plan'],
      'revision': j['revision'],
      'valid_from': j['valid_from'],
      'valid_until': j['valid_until'],
    };
    return jsonEncode(sorted);
  }
}
