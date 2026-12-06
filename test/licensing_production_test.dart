import 'dart:convert';

import 'package:clinit/storage/clinic_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  const productionIssuerRequired = bool.fromEnvironment('CLINIT_REQUIRE_PRODUCTION_ISSUER');
  const embeddedIssuerKey = String.fromEnvironment('CLINIT_LICENSE_PUBKEY');
  test('production refuses arbitrary first-install issuer key', () async {
    final env = await TestEnv.create();
    addTearDown(env.dispose);
    await env.configure();
    final arbitraryKey = base64Encode(List<int>.filled(32, 7));
    expect(env.store.licensePublicKey, isNull);
    expect(() => env.store.setLicensePublicKey(arbitraryKey), throwsStateError);
    await expectLater(
      env.store.rolloverLicensePublicKey(
        newPublicKeyBase64: arbitraryKey, rolloverProofSignatureBase64: '',
      ),
      throwsStateError,
    );
    expect(env.store.isCommercialLicensed, isFalse);
  }, skip: !productionIssuerRequired || embeddedIssuerKey.isNotEmpty);

  test('production ignores a locally stored issuer key and refuses local rollover', () async {
    final env = await TestEnv.create();
    addTearDown(env.dispose);
    await env.configure();
    await env.store.login('owner', TestEnv.password);
    final arbitraryKey = base64Encode(List<int>.filled(32, 7));
    env.store.setSetting('license_public_key', arbitraryKey);
    expect(env.store.licensePublicKey, embeddedIssuerKey);
    await expectLater(
      env.store.rolloverLicensePublicKey(
        newPublicKeyBase64: arbitraryKey,
        rolloverProofSignatureBase64: '',
      ),
      throwsStateError,
    );
  }, skip: !productionIssuerRequired || embeddedIssuerKey.isEmpty);
}
