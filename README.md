# CLINIT — Flutter/Dart Migration (Windows + Android)

**This is a runnable development candidate, NOT a production-ready or complete SRS implementation.** No Node.js, React or TypeScript runtime is required. LAN sync, signed licensing, and encrypted backup/restore have automated coverage; physical-device acceptance and signed release gates remain open.

## Build prerequisites
- Windows 10/11 x64, Visual Studio with Desktop development with C++ workload, Windows SDK.
- Flutter stable + Dart SDK compatible with Dart >=3.8; Android Studio, Android SDK and JDK for Android.
- Internet access on build workstation for pub.dev and sqlite3 native-assets downloads; `sqlite3mc` is selected in `pubspec.yaml` build hooks.

## Build
1. Extract this archive to a path with no special permissions, such as `C:\Projects\CLINIT_Flutter_Dart`.
2. Open CMD/PowerShell and run `flutter doctor -v`.
3. For local verification, run `flutter pub get`, `flutter analyze`, and `flutter test`.
4. Build development artifacts with `flutter build windows --debug` and `flutter build apk --debug`. These are not distributable production builds.
5. `BUILD_WINDOWS.bat` produces an unsigned release build for validation. `BUILD_ANDROID.bat` requires the production signing gate and Android signing variables; it does not fall back to debug signing. The signed release-candidate workflow requires a separate manual request and signing credentials.

## Security
- Local SQLite uses sqlite3mc SQLCipher mode. The program refuses opening without encryption support or if a DB exists but the key is missing.
- A clean first-run creates a new encrypted DB and owner. Do not assume this app imports React mock data.
- Store only synthetic patient data during development and testing. Save the backup recovery passphrase outside the device.
- Authenticated LAN replication, device pairing, permission checks, and offline conflict handling are implemented and covered by automated tests. Physical Windows/Android pairing and network-fault acceptance remain open.
- Encrypted local backup and rollback-safe restore are available through the UI. The Google Drive adapter has automated tests, but real-account upload and restore have not been accepted on devices.
- Production license verification requires a trusted issuer public key. Signed release artifacts and device enforcement still require the release gate and physical-device tests.
- No PII/log collection or telemetry is enabled by default.

## Specifications and migration status
- `docs/SRS_BASELINE.md` is the original 140-requirement contract.
- `docs/PORT_AUDIT.md` identifies implementation gaps and blocks commercial deployment.
- `AGENTS.md` includes the rules for Codex/Claude agents; do not mark unsupported requirements as passed.

## Next gate
Run the acceptance flows on Windows and Android devices: encrypted storage, LAN pairing and conflicts, backup/restore including Drive, native printing, and supported radiology files. Complete dental specialist review and the signed release checklist before production use.
