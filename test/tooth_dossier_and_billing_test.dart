import 'package:clinit/app.dart';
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

  group('ملف السن المنفصل وترحيل التكلفة وقبض الدفعات', () {
    test('invoice line failure rolls back completed treatment and invoice together', () {
      final patient = env.store.addPatient(name: 'مريض فشل الفوترة الوهمي', sex: 'male');
      env.store.database.execute(
        "CREATE TRIGGER fail_invoice_line BEFORE INSERT ON invoice_lines BEGIN SELECT RAISE(ABORT, 'invoice line failure'); END",
      );
      expect(() => env.store.recordDentalTreatment(
        patientId: patient.id, tooth: 16, surface: 'whole',
        procedureName: 'تاج', priceMinor: 18000, invoiceRequested: true,
      ), throwsA(isA<Exception>()));
      expect(env.store.procedures(patient.id), isEmpty);
      expect(env.store.invoices(patientId: patient.id), isEmpty);
      expect(env.store.database.query("SELECT id FROM outbox WHERE entity IN ('dental_procedure','invoice')"), isEmpty);
      env.store.database.execute('DROP TRIGGER fail_invoice_line');
      final id = env.store.recordDentalTreatment(
        patientId: patient.id, tooth: 16, surface: 'whole',
        procedureName: 'تاج', priceMinor: 18000, invoiceRequested: true,
      );
      final line = env.store.database.query('SELECT invoice_line_id FROM dental_procedures WHERE id=?', [id]).single['invoice_line_id'];
      expect(line, isNot(''));
      expect(() => env.store.billDentalProcedure(
        patientId: patient.id, tooth: 16, procedureName: 'تاج',
        priceMinor: 18000, procedureId: id,
      ), throwsStateError);
      expect(env.store.invoices(patientId: patient.id), hasLength(1));
    });
    testWidgets('فتح ملف السن وتنفيذ معالجة تاج مع تحديد التكلفة وترحيل الفاتورة وحذفها عند الخطأ', (tester) async {
      final patient = env.store.addPatient(name: 'مريض تجربة ملف السن', sex: 'female', phone: '0933333333');
      await boot(tester);
      await openRoute(tester, '/dental');

      await tester.enterText(find.widgetWithText(TextField, 'بحث عن مريض لفتح المخطط'), 'مريض تجربة');
      await tester.pump();
      await settle(tester);
      await tester.tap(find.text('مريض تجربة ملف السن').last);
      await settle(tester);

      // 1. Open Tooth Dossier for tooth 16
      await tester.tap(find.text('16'));
      await settle(tester);

      expect(find.textContaining('السن 16 — طاحن'), findsOneWidget);
      expect(find.text('المعالجة السريعة (اختر بنقرة واحدة)'), findsOneWidget);
      expect(find.text('حفظ معالجة السن 💾'), findsOneWidget);

      // 2. Select Crown, set custom cost 18000
      await tester.enterText(find.widgetWithText(TextField, 'التكلفة (USD) *'), '180');
      await tester.pump();

      // Save treatment on tooth 16
      await tester.tap(find.text('حفظ معالجة السن 💾'));
      await settle(tester);

      // Completed treatment is recorded as a procedure; diagnosis remains separate.
      final findings = env.store.findings(patient.id);
      expect(findings.any((f) => f.tooth == 16), isFalse);

      final procs = env.store.procedures(patient.id);
      expect(procs.any((p) => p.tooth == 16 && p.procedureName == 'تاج' && p.priceMinor == 18000 && p.status == 'completed'), isTrue);

      // Check invoice was automatically created for 18000
      final invoices = env.store.invoices(patientId: patient.id);
      expect(invoices.length, 1);
      expect(invoices.first.totalMinor, 18000);
      expect(invoices.first.remainingMinor, 18000);
      final linkedLine = env.store.database.query('SELECT invoice_line_id FROM dental_procedures WHERE id=?', [procs.first.id]).single['invoice_line_id'];
      expect(linkedLine, isNot(''));
      expect(env.store.database.query('SELECT invoice_id FROM invoice_lines WHERE id=?', [linkedLine]).single['invoice_id'], invoices.first.id);

      // Correction requires a reason and retains the financial record.
      final correction = find.byTooltip('إلغاء وحذف هذا الإجراء (تراجع إذا أخطأ الطبيب)');
      expect(correction, findsOneWidget);
      await tester.ensureVisible(correction);
      await tester.tap(correction);
      await settle(tester);
      await tester.enterText(find.widgetWithText(TextField, 'سبب الإلغاء *'), 'خطأ في تسجيل التاج');
      await tester.tap(find.text('إلغاء الإجراء'));
      await settle(tester);
      expect(env.store.procedures(patient.id).single.status, 'cancelled');
      expect(env.store.invoices(patientId: patient.id).single.totalMinor, 18000);

      // Close dialog
      await tester.tap(find.text('إغلاق'));
      await settle(tester);
    });

    testWidgets('قبض دفعة من المريض يوثق التحصيل بالمالية ويحدث المتبقي', (tester) async {
      final patient = env.store.addPatient(name: 'مريض التحصيل المالي', sex: 'male', phone: '0944444444');
      // Pre-bill a procedure
      env.store.billDentalProcedure(
        patientId: patient.id,
        tooth: 21,
        procedureName: 'فينير تجميلي',
        priceMinor: 20000,
      );

      await boot(tester);
      await openRoute(tester, '/dental');

      await tester.enterText(find.widgetWithText(TextField, 'بحث عن مريض لفتح المخطط'), 'مريض التحصيل');
      await tester.pump();
      await settle(tester);
      await tester.tap(find.text('مريض التحصيل المالي').last);
      await settle(tester);

      // Verify financial metric displays outstanding amount
      expect(find.text('المتبقي'), findsOneWidget);

      // Tap collect payment button
      await tester.tap(find.widgetWithText(FilledButton, 'قبض دفعة 💳'));
      await settle(tester);

      expect(find.textContaining('قبض دفعة من المريض'), findsOneWidget);
      expect(find.text('تأكيد قبض الدفعة 💵'), findsOneWidget);

      // Enter amount 100 USD (10000 minor)
      await tester.enterText(find.widgetWithText(TextField, 'المبلغ المقبوض (USD) *'), '100');
      await tester.pump();

      await tester.tap(find.text('تأكيد قبض الدفعة 💵'));
      await settle(tester);

      // Verify payment was collected
      final payments = env.store.payments(patientId: patient.id);
      expect(payments.length, 1);
      expect(payments.first.amountMinor, 10000);

      // Verify remaining invoice amount is now 10000
      final inv = env.store.invoices(patientId: patient.id).first;
      expect(inv.paidMinor, 10000);
      expect(inv.remainingMinor, 10000);
    });
  });
}

Future<void> settle(WidgetTester tester) => tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 8),
    );
