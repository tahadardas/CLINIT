from pathlib import Path
p=Path(__file__).resolve().parents[1]
req=['pubspec.yaml','lib/main.dart','lib/domain/rules.dart','lib/storage/clinic_store.dart','lib/screens/home_shell.dart','lib/screens/clinic_pages.dart','lib/services/auth_service.dart','lib/services/backup_service.dart','docs/SRS_BASELINE.md','docs/PORT_AUDIT.md','test/domain_rules_test.dart']
for name in req:
    f=p/name
    assert f.is_file() and f.stat().st_size>100,name
    print('FOUND', name, f.stat().st_size)
print('Source structure check only — Flutter build/tests must run on SDK environment.')
