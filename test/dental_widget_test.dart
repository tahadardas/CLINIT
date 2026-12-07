import 'package:clinit/app.dart';
import 'package:clinit/screens/dental_page.dart';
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

  group('مخطط الأسنان', () {
    testWidgets('أداة المعالجة تحفظ خطة فقط دون كشف منفذ أو فاتورة', (tester) async {
      final patient = env.store.addPatient(name: 'مريض أداة وهمي', sex: 'male');
      await boot(tester);
      await openRoute(tester, '/dental');
      await tester.enterText(find.widgetWithText(TextField, 'بحث عن مريض لفتح المخطط'), patient.name);
      await settle(tester);
      await tester.tap(find.text(patient.name).last);
      await settle(tester);
      await tester.tap(find.text('حشوة').first);
      await settle(tester);
      await tester.tap(find.text('16'));
      await settle(tester);
      expect(env.store.procedures(patient.id).single.status, 'planned');
      expect(env.store.findings(patient.id), isEmpty);
      expect(env.store.invoices(patientId: patient.id), isEmpty);
    });

    testWidgets('الخطة غير منفذة والإجراء المجهول لا يظهر حشوة', (tester) async {
      final patient = env.store.addPatient(name: 'مريض خطة وهمي', sex: 'male');
      env.store.addProcedure(
        patientId: patient.id, tooth: 26, surface: 'O',
        procedureName: 'إجراء غير مفهرس', status: 'planned',
      );
      await boot(tester);
      await openRoute(tester, '/dental');
      await tester.enterText(find.widgetWithText(TextField, 'بحث عن مريض لفتح المخطط'), patient.name);
      await settle(tester);
      await tester.tap(find.text(patient.name).last);
      await settle(tester);
      final label = find.text('مخطط · إجراء غير مصنف: إجراء غير مفهرس');
      await tester.scrollUntilVisible(
        label, 400, scrollable: find.descendant(of: find.byType(DentalPage), matching: find.byType(Scrollable)).first,
      );
      expect(label, findsOneWidget);
      expect(env.store.database.query('SELECT status FROM dental_procedures').single['status'], 'planned');
      expect(env.store.database.query('SELECT id FROM invoices'), isEmpty);
    });

    test('تصحيح سجل سن محفوظ يتطلب سبباً ويبقي الأصل للتدقيق', () {
      final patient = env.store.addPatient(name: 'مريض تصحيح وهمي', sex: 'male');
      env.store.addFinding(patientId: patient.id, tooth: 26, surface: 'O', condition: 'caries');
      final finding = env.store.findings(patient.id).single;
      expect(() => env.store.deleteFinding(finding.id, reason: ''), throwsArgumentError);
      env.store.deleteFinding(finding.id, reason: 'إدخال على سن غير صحيح');
      final row = env.store.database.query('SELECT * FROM dental_findings WHERE id=?', [finding.id]).single;
      expect(row['status'], 'deleted');
      expect(row['condition'], 'caries');
      expect(env.store.database.query(
        "SELECT details FROM audit_events WHERE event='dental.finding.delete' AND target_id=?",
        [finding.id],
      ).single['details'], contains('إدخال على سن غير صحيح'));
    });

    testWidgets('إعادة تعيين العرض لا تغيّر كشفاً أو إجراءً محفوظاً', (tester) async {
      final patient = env.store.addPatient(name: 'مريض إعادة تعيين وهمي', sex: 'male');
      env.store.addFinding(patientId: patient.id, tooth: 16, surface: 'M', condition: 'caries');
      env.store.addProcedure(
        patientId: patient.id, tooth: 16, surface: 'M',
        procedureName: 'حشوة مخططة', priceMinor: 5000,
      );
      final findingId = env.store.findings(patient.id).single.id;
      final procedureId = env.store.procedures(patient.id).single.id;
      await boot(tester);
      await openRoute(tester, '/dental');
      await tester.enterText(find.widgetWithText(TextField, 'بحث عن مريض لفتح المخطط'), patient.name);
      await settle(tester);
      await tester.tap(find.text(patient.name).last);
      await settle(tester);
      final reset = find.text('إعادة تعيين العرض');
      await tester.scrollUntilVisible(
        reset, 400, scrollable: find.descendant(of: find.byType(DentalPage), matching: find.byType(Scrollable)).first,
      );
      await tester.tap(reset.first);
      await settle(tester);
      await tester.tap(find.text('إعادة تعيين العرض').last);
      await settle(tester);
      expect(env.store.database.query('SELECT status FROM dental_findings WHERE id=?', [findingId]).single['status'],
        isNot('deleted'));
      expect(env.store.database.query('SELECT status FROM dental_procedures WHERE id=?', [procedureId]).single['status'],
        'planned');
    });

    testWidgets('اختيار مريض يعرض المخطط السني وخطة العلاج', (tester) async {
      final patient = env.store.addPatient(name: 'مريض الأسنان', sex: 'male', phone: '0977777777');
      env.store.addFinding(patientId: patient.id, tooth: 11, surface: 'M', condition: 'caries');
      env.store.addProcedure(patientId: patient.id, tooth: 11, surface: 'M', procedureName: 'حشوة كمبوزيت', priceMinor: 5000);
      await boot(tester);
      await openRoute(tester, '/dental');

      expect(find.byType(DentalPage), findsOneWidget);
      expect(find.text('اختر مريضاً'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'بحث عن مريض لفتح المخطط'), 'مريض الأسنان');
      await tester.pump();
      await settle(tester);
      await tester.tap(find.text('مريض الأسنان').last);
      await settle(tester);

      expect(find.text('المخطط السني'), findsOneWidget);
      expect(find.text('خطة العلاج'), findsOneWidget);
      expect(find.text('حشوة كمبوزيت'), findsOneWidget);
    });

    testWidgets('تسجيل كشف عبر حوار السن يحدّث المخطط', (tester) async {
      final patient = env.store.addPatient(name: 'مريض الكشف', sex: 'female', phone: '0988888888');
      await boot(tester);
      await openRoute(tester, '/dental');

      await tester.enterText(find.widgetWithText(TextField, 'بحث عن مريض لفتح المخطط'), 'مريض الكشف');
      await tester.pump();
      await settle(tester);
      await tester.tap(find.text('مريض الكشف').last);
      await settle(tester);

      // Tap tooth 36 in the lower permanent arch.
      await tester.tap(find.text('36'));
      await settle(tester);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.textContaining('السن 36'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.widgetWithText(FilledButton, 'تسجيل كشف'));
      await settle(tester);
      expect(find.text('كشف جديد — السن 36'), findsOneWidget);

      final submit = find.widgetWithText(FilledButton, 'حفظ الكشف');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await settle(tester);

      final findings = env.store.findings(patient.id);
      expect(findings.length, 1);
      expect(findings.first.tooth, 36);
      expect(findings.first.condition, 'caries');
    });

    testWidgets('اختيار سطح من الرسم يفتح كشفاً على السطح نفسه دون حفظ مسبق', (tester) async {
      final patient = env.store.addPatient(name: 'مريض سطح وهمي', sex: 'male');
      await boot(tester);
      await openRoute(tester, '/dental');
      await tester.enterText(
        find.widgetWithText(TextField, 'بحث عن مريض لفتح المخطط'), 'مريض سطح وهمي',
      );
      await tester.pump();
      await settle(tester);
      await tester.tap(find.text('مريض سطح وهمي').last);
      await settle(tester);

      await tester.tap(find.text('16'));
      await settle(tester);
      await tester.tap(find.text('إغلاق'));
      await settle(tester);
      expect(env.store.findings(patient.id), isEmpty);
      await tester.ensureVisible(find.text('M'));
      await tester.tap(find.text('M'));
      await settle(tester);
      expect(find.text('كشف جديد — السن 16'), findsOneWidget);
      expect(env.store.findings(patient.id), isEmpty);

      final save = find.widgetWithText(FilledButton, 'حفظ الكشف');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await settle(tester);
      expect(env.store.findings(patient.id).single.surface, 'M');
    });

    testWidgets('تخطيط إجراء علاجي متعدد الأسنان مع ربط الزيارة السريرية', (tester) async {
      final patient = env.store.addPatient(name: 'مريض الإجراءات المتعددة', sex: 'male', phone: '0971111111');
      env.store.addEncounter(
        patientId: patient.id,
        complaint: 'ألم في القواطع العلوية',
        notes: 'فحص سريري يظهر التهاب لثة خفيف',
      );
      await boot(tester);
      await openRoute(tester, '/dental');

      await tester.enterText(find.widgetWithText(TextField, 'بحث عن مريض لفتح المخطط'), 'مريض الإجراءات المتعددة');
      await tester.pump();
      await settle(tester);
      await tester.tap(find.text('مريض الإجراءات المتعددة').last);
      await settle(tester);

      final addProcedure = find.widgetWithText(TextButton, 'إضافة');
      await tester.ensureVisible(addProcedure);
      await tester.drag(
        find.descendant(of: find.byType(DentalPage), matching: find.byType(ListView)).first,
        const Offset(0, -180),
      );
      await tester.pumpAndSettle();
      await tester.tap(addProcedure);
      await settle(tester);
      expect(find.text('إجراء علاجي جديد'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'أرقام الأسنان (FDI) — فردي أو مفصول بفواصل *'), '11, 12, 13');
      await tester.enterText(find.widgetWithText(TextField, 'اسم الإجراء *'), 'تنظيف وتقليح');
      await tester.enterText(find.widgetWithText(TextField, 'التكلفة لكل سن (USD)'), '30');

      final submit = find.widgetWithText(FilledButton, 'حفظ الإجراء');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await settle(tester);

      final procs = env.store.procedures(patient.id);
      expect(procs.length, 3);
      expect(procs.map((p) => p.tooth).toSet(), {11, 12, 13});
      expect(procs.every((p) => p.procedureName == 'تنظيف وتقليح'), isTrue);
      expect(procs.every((p) => p.priceMinor == 3000), isTrue);
    });
  });
}

Future<void> settle(WidgetTester tester) => tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 8),
    );
