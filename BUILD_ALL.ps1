$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
Write-Warning 'LOCAL VALIDATION BUILD ONLY. Production artifacts must use the signed release-candidate workflow.'
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) { throw 'Flutter SDK is missing from PATH' }
flutter doctor -v
flutter config --enable-windows-desktop
if (-not (Test-Path windows/runner) -or -not (Test-Path android/app)) {
  flutter create --project-name clinit --platforms=windows,android .
  if ($LASTEXITCODE -ne 0) { throw 'flutter create failed' }
}
flutter pub get
if ($LASTEXITCODE -ne 0) { throw 'pub get failed' }
flutter analyze
if ($LASTEXITCODE -ne 0) { throw 'analyze failed' }
flutter test
if ($LASTEXITCODE -ne 0) { throw 'tests failed' }
flutter build windows --release
if ($LASTEXITCODE -ne 0) { throw 'Windows build failed' }
flutter build apk --debug
if ($LASTEXITCODE -ne 0) { throw 'Android build failed' }
Write-Host 'Unsigned Windows validation build: build/windows/x64/runner/Release/'
Write-Host 'Android development build: build/app/outputs/flutter-apk/app-debug.apk'
Write-Host 'Do not distribute these outputs. Use .github/workflows/signed_release_candidate.yml.'
