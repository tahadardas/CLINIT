@echo off
setlocal
cd /d "%~dp0"
where flutter >nul 2>&1 || (echo ERROR: Flutter SDK not in PATH. & exit /b 1)
if /I not "%CLINIT_REQUIRE_PRODUCTION_SIGNING%"=="true" (
  echo ERROR: Production signing gate is not enabled.
  echo Use the signed release-candidate workflow, or provide all CLINIT_ANDROID_* signing variables and set CLINIT_REQUIRE_PRODUCTION_SIGNING=true.
  exit /b 2
)
flutter doctor -v
if not exist android\app flutter create --project-name clinit --platforms=windows,android . || exit /b 1
flutter pub get || exit /b 1
flutter analyze || exit /b 1
flutter test || exit /b 1
flutter build apk --release || exit /b 1
echo OUTPUT: build\app\outputs\flutter-apk\app-release.apk
echo IMPORTANT: Verify the APK signature and certificate fingerprint before distributing.
pause
