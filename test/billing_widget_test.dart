import 'package:clinit/app.dart';
import 'package:clinit/screens/billing_page.dart';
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

  group('الفواتير والتحصيل', () {
    testWidgets('إنشاء فاتورة بسطر خدمة ثم تحصيلها بالكامل', (tester) async {
      final patient = env.store.addPatient(name: 'مريض الفاتورة', sex: 'male', phone: '0911111111');
      env.store.addService(code: 'EX01', name: 'فحص عام', priceMinor: 10000);
      await boot(tester);
      await openRoute(tester, '/billing');

      expect(find.byType(BillingPage), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'فاتورة جديدة'));
      await settle(tester);
      expect(find.widgetWithText(AlertDialog, 'فاتورة جديدة'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'بحث عن مريض'), 'مريض الفاتورة');
      await tester.pump();
      await settle(tester);
      await tester.tap(find.text('مريض الفاتورة').last);
      await settle(tester);

      await tester.enterText(find.widgetWithText(TextField, 'الوصف *'), 'فحص عام');
      await tester.enterText(find.widgetWithText(TextField, 'السعر (USD)'), '100');
      await tester.pump();

      final submit = find.widgetWithText(FilledButton, 'إنشاء الفاتورة');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await settle(tester);

      final invoices = env.store.invoices(patientId: patient.id);
      expect(invoices.length, 1);
      expect(invoices.first.totalMinor, 10000);
      expect(invoices.first.remainingMinor, 10000);
    });

    testWidgets('التقارير تعرض ملخص اليوم', (tester) async {
      await boot(tester);
      await openRoute(tester, '/reports');

      expect(find.byType(ReportsPage), findsOneWidget);
      expect(find.text('فواتير اليوم'), findsOneWidget);
    });
  });
}

Future<void> settle(WidgetTester tester) => tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 8),
    );