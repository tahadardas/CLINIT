$ErrorActionPreference = 'Stop'

$temporaryKeystore = Join-Path ([IO.Path]::GetTempPath()) ("clinit-signing-gate-{0}.jks" -f [Guid]::NewGuid().ToString('N'))
$temporaryPassword = 'CLINIT-Ephemeral-Signing-Test-2026'

try {
  & keytool -genkeypair `
    -keystore $temporaryKeystore `
    -storepass $temporaryPassword `
    -keypass $temporaryPassword `
    -alias 'clinit-release-test' `
    -keyalg RSA `
    -keysize 2048 `
    -validity 2 `
    -dname 'CN=CLINIT Release Gate Test, OU=QA, O=CLINIT, C=SY' | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'Temporary signing key generation failed.' }

  $env:CLINIT_REQUIRE_PRODUCTION_SIGNING = 'true'
  $env:CLINIT_ANDROID_KEYSTORE_PATH = $temporaryKeystore
  $env:CLINIT_ANDROID_STORE_PASSWORD = $temporaryPassword
  $env:CLINIT_ANDROID_KEY_ALIAS = 'clinit-release-test'
  $env:CLINIT_ANDROID_KEY_PASSWORD = $temporaryPassword

  & flutter build apk --release
  if ($LASTEXITCODE -ne 0) { throw 'Signed Android release build failed.' }

  & flutter build appbundle --release
  if ($LASTEXITCODE -ne 0) { throw 'Signed Android app bundle build failed.' }

  $androidSdk = if (![string]::IsNullOrWhiteSpace($env:ANDROID_HOME)) {
    $env:ANDROID_HOME
  } elseif (![string]::IsNullOrWhiteSpace($env:ANDROID_SDK_ROOT)) {
    $env:ANDROID_SDK_ROOT
  } else {
    $sdkLine = Get-Content 'android\local.properties' | Where-Object { $_ -like 'sdk.dir=*' } | Select-Object -First 1
    if ($null -eq $sdkLine) { throw 'Android SDK path was not found.' }
    $sdkLine.Substring('sdk.dir='.Length).Replace('\\', '\')
  }

  $apkSigner = Get-ChildItem (Join-Path $androidSdk 'build-tools') -Recurse -Filter 'apksigner.bat' |
    Sort-Object FullName -Descending |
    Select-Object -First 1
  if ($null -eq $apkSigner) { throw 'apksigner was not found.' }

  & $apkSigner.FullName verify --verbose --print-certs 'build\app\outputs\flutter-apk\app-release.apk'
  if ($LASTEXITCODE -ne 0) { throw 'APK signature verification failed.' }

  & jarsigner -verify 'build\app\outputs\bundle\release\app-release.aab'
  if ($LASTEXITCODE -ne 0) { throw 'AAB signature verification failed.' }

  Write-Host 'PASS: external signing produced verifiable Android APK and AAB artifacts.'
}
finally {
  Remove-Item Env:CLINIT_REQUIRE_PRODUCTION_SIGNING -ErrorAction SilentlyContinue
  Remove-Item Env:CLINIT_ANDROID_KEYSTORE_PATH -ErrorAction SilentlyContinue
  Remove-Item Env:CLINIT_ANDROID_STORE_PASSWORD -ErrorAction SilentlyContinue
  Remove-Item Env:CLINIT_ANDROID_KEY_ALIAS -ErrorAction SilentlyContinue
  Remove-Item Env:CLINIT_ANDROID_KEY_PASSWORD -ErrorAction SilentlyContinue

  if (Test-Path -LiteralPath $temporaryKeystore) {
    $resolvedFile = [IO.Path]::GetFullPath($temporaryKeystore)
    $resolvedTemp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
    if (!$resolvedFile.StartsWith($resolvedTemp, [StringComparison]::OrdinalIgnoreCase)) {
      throw 'Refused to remove an unexpected signing test file.'
    }
    Remove-Item -LiteralPath $resolvedFile -Force
  }
}
