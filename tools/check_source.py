from pathlib import Path

p = Path(__file__).resolve().parents[1]
req = [
    'pubspec.yaml',
    'lib/main.dart',
    'lib/app.dart',
    'lib/domain/rules.dart',
    'lib/domain/models.dart',
    'lib/storage/clinic_store.dart',
    'lib/storage/database.dart',
    'lib/platform/flutter_gateway.dart',
    'lib/screens/home_shell.dart',
    'lib/screens/startup_pages.dart',
    'lib/screens/dashboard_page.dart',
    'lib/services/auth_service.dart',
    'lib/services/backup_service.dart',
    'lib/services/sync_service.dart',
    'lib/services/lan_discovery.dart',
    'lib/ui/theme.dart',
    'lib/ui/widgets.dart',
    'lib/ui/routes.dart',
    'docs/SRS_BASELINE.md',
    'docs/PORT_AUDIT.md',
    'test/domain_rules_test.dart',
]
for name in req:
    f = p / name
    assert f.is_file() and f.stat().st_size > 100, name
    print('FOUND', name, f.stat().st_size)
print('Source structure check only — Flutter build/tests must run on SDK environment.')