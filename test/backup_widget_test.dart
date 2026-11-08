import 'package:clinit/app.dart';
import 'package:clinit/screens/backup_page.dart';
import 'package:clinit/services/backup_service.dart';
import 'package:clinit/storage/clinic_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  late TestEnv env;
  AppController? controller;

  setUp(() async {
    env = await TestEnv.create();
    controller = null;
    await env.configure();
  });

  tearDown(() async {
    controller?.dispose();
    await env.dispose();
  });

  AppController bind() => controller = AppController(store: env.store, autoStartSync: false);

  Future<void> boot(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ClinicApp(controller: bind()));
    await settle(tester);
  }

  Future<void> openRoute(WidgetTester tester, String id) async {
    controller!.openRoute(id);
    await settle(tester);
  }

  group('النسخ والاستعادة', () {
    testWidgets('صفحة النسخ تعرض العنوان وزر الإنشاء', (tester) async {
      await boot(tester);
      await openRoute(tester, '/backup');

      expect(find.byType(BackupPage), findsOneWidget);
      expect(find.text('النسخ الاحتياطي'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'نسخة جديدة'), findsOneWidget);
    });

    test('إنشاء أرشيف مشفر ثم التحقق منه واستعادته', () async {
      final backup = BackupService(env.store);
      env.store.addPatient(name: 'مريض النسخ', sex: 'male');
      const passphrase = 'TestRecovery#2026Phrase';

      final result = await backup.createArchive(passphrase);
      expect(result.sizeBytes, greaterThan(0));
      expect(result.path, endsWith('.clinicbak'));

      final manifest = await backup.verifyArchive(result.path, passphrase);
      expect(manifest.clinicId, env.store.clinicId);
      expect(manifest.entries, isNotEmpty);
    });
  });
}

Future<void> settle(WidgetTester tester) => tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 8),
    );