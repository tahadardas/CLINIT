# CLINIT — Flutter/Dart Migration (Windows + Android)

**This is a substantial source-code port and runnable-development candidate, NOT a production-ready or complete SRS implementation.** No Node.js, React or TypeScript runtime is required. Real-time LAN and commercial licensing are deliberately not simulated as finished features.

## Build prerequisites
- Windows 10/11 x64, Visual Studio with Desktop development with C++ workload, Windows SDK.
- Flutter stable + Dart SDK compatible with Dart >=3.8; Android Studio, Android SDK and JDK for Android.
- Internet access on build workstation for pub.dev and sqlite3 native-assets downloads; `sqlite3mc` is selected in `pubspec.yaml` build hooks.

## Build
1. Extract this archive to a path with no special permissions, such as `C:\Projects\CLINIT_Flutter_Dart`.
2. Open CMD/PowerShell and run `flutter doctor -v`.
3. Run `BUILD_WINDOWS.bat`, `BUILD_ANDROID.bat` or `BUILD_ALL.ps1`.
4. Scripts will execute `flutter create --project-name clinit --platforms=windows,android .` when native runners are absent, install packages, analyze, test and build.
5. Output Windows `build\windows\x64\runner\Release\`; output Android `build\app\outputs\flutter-apk\app-release.apk`.
6. Android release APK is generated using **Flutter's development/default signing setup** until you configure your own secure release keystore. Do not distribute as final production release.

## Security
- Local SQLite uses sqlite3mc SQLCipher mode. The program refuses opening without encryption support or if a DB exists but the key is missing.
- A clean first-run creates a new encrypted DB and owner. Do not assume this app imports React mock data.
- Store data only for development and testing (use synthetic patients). Save a recovery passphrase outside the device before using the experimental local backup.
- There is **no** patient sync, cloud upload, remote access or verified license device enforcement in this version. Outbox records do not imply successful sync.
- The current local backup is experimental, size-limited, and cannot yet be restored via the UI.
- No PII/log collection or telemetry is enabled by default.

## Specifications and migration status
- `docs/SRS_BASELINE.md` is the original 140-requirement contract.
- `docs/PORT_AUDIT.md` identifies implementation gaps and blocks commercial deployment.
- `AGENTS.md` includes the rules for Codex/Claude agents; do not mark unsupported requirements as passed.

## Next gate
Run on one Windows desktop and one Android tablet; verify sqlite3mc is actually active, screen flows and build tests. Then implement secure local pairing and replication, owner-signed policies, device licensing, robust backup restore + Google Drive OAuth, and extensive clinical workflows.
