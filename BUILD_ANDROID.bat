@echo off
setlocal
cd /d "%~dp0"
where flutter >nul 2>&1 || (echo ERROR: Flutter SDK not in PATH. & exit /b 1)
flutter doctor -v
if not exist android\app flutter create --project-name clinit --platforms=windows,android . || exit /b 1
flutter pub get || exit /b 1
flutter analyze || exit /b 1
flutter test || exit /b 1
flutter build apk --release || exit /b 1
echo OUTPUT: build\app\outputs\flutter-apk\app-release.apk
echo IMPORTANT: Configure your production Android signing key before distributing.
pause
