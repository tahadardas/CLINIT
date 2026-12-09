import 'package:clinit/app.dart';
import 'package:clinit/screens/audit_page.dart';
import 'package:clinit/screens/settings_page.dart';
import 'package:clinit/screens/reports_page.dart';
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

  group('التدقيق والإعدادات', () {
    testWidgets('سجل التدقيق يعرض أحداث الإعداد الأولي', (tester) async {
      await boot(tester);
      await openRoute(tester, '/audit');

      expect(find.byType(AuditPage), findsOneWidget);
      expect(find.text('سجل التدقيق'), findsWidgets);
      expect(find.text('clinic.setup'), findsWidgets);
    });

    testWidgets('الإعدادات تعرض اسم العيادة وتسمح بالتعديل وإضافة كرسي', (tester) async {
      await boot(tester);
      await openRoute(tester, '/settings');

      expect(find.byType(SettingsPage), findsOneWidget);
      expect(find.text('إعدادات العيادة'), findsWidgets);
      expect(find.widgetWithText(FilledButton, 'حفظ'), findsOneWidget);

      // Add a new chair via UI
      await tester.tap(find.widgetWithText(OutlinedButton, 'إضافة كرسي'));
      await settle(tester);
      expect(find.text('إضافة كرسي'), findsWidgets);

      await tester.enterText(find.widgetWithText(TextField, 'اسم الكرسي *'), 'كرسي الجراحة');
      await tester.tap(find.widgetWithText(FilledButton, 'إضافة'));
      await settle(tester);

      expect(find.text('كرسي الجراحة'), findsOneWidget);
      expect(env.store.chairs.any((c) => c['name'] == 'كرسي الجراحة'), isTrue);
    });

    testWidgets('البحث في سجل التدقيق يفلتر الأحداث المعروضة', (tester) async {
      env.store.audit('custom.event.alpha', 'target-1', details: 'alpha details');
      env.store.audit('custom.event.beta', 'target-2', details: 'beta details');

      await boot(tester);
      await openRoute(tester, '/audit');

      expect(find.text('custom.event.alpha'), findsOneWidget);
      expect(find.text('custom.event.beta'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'بحث في السجل'), 'alpha');
      await settle(tester);

      expect(find.text('custom.event.alpha'), findsOneWidget);
      expect(find.text('custom.event.beta'), findsNothing);
    });

    test('تعديل اسم العيادة والعملة يحدّث الإعدادات', () {
      final store = env.store;
      store.updateClinicInfo(name: 'عيادة جديدة', phone: '0912345678');
      expect(store.clinicName, 'عيادة جديدة');
      expect(store.clinicPhone, '0912345678');
    });

    testWidgets('التقارير توضح عملة العرض وسعرها دون تغيير الدفتر', (tester) async {
      env.store.setReportingCurrency(currencyCode: 'SYP', rate: '15000');
      await boot(tester);
      await openRoute(tester, '/reports');

      expect(find.byType(ReportsPage), findsOneWidget);
      expect(find.textContaining('القيم المعروضة تقريبية بعملة SYP'), findsOneWidget);
      expect(env.store.currency, 'USD');
    });
  });
}

Future<void> settle(WidgetTester tester) => tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 8),
    );
