# Run on Windows from the repo root: .\tools\verify_radiology.ps1
$ErrorActionPreference = 'Stop'
flutter pub get
flutter analyze
flutter test test/attachment_import_test.dart test/attachment_bytes_test.dart test/dicom_parser_test.dart test/dental_lab_and_expenses_test.dart test/backup_service_test.dart test/sync_service_test.dart
flutter test
flutter build windows --release
flutter build apk --release
