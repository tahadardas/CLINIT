@echo off
setlocal
cd /d "%~dp0"
where flutter >nul 2>&1 || (echo ERROR: Flutter SDK not in PATH. & exit /b 1)
echo WARNING: This creates an unsigned Windows validation build, not a distributable production installer.
echo Use the signed release-candidate workflow for signed artifacts.
flutter doctor -v
if errorlevel 1 echo WARNING: Fix Flutter doctor requirements before build.
flutter config --enable-windows-desktop
if not exist windows\runner flutter create --project-name clinit --platforms=windows,android . || exit /b 1
flutter pub get || exit /b 1
flutter analyze || exit /b 1
flutter test || exit /b 1
flutter build windows --release || exit /b 1
echo OUTPUT: build\windows\x64\runner\Release\
echo DO NOT DISTRIBUTE: no Authenticode signature or installer is applied by this script.
pause
