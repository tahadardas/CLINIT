import 'package:clinit/app.dart';
import 'package:clinit/screens/billing_page.dart';
import 'package:clinit/screens/patient_dossier_page.dart';
import 'package:clinit/screens/prescriptions_page.dart';
import 'package:clinit/storage/clinic_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Future<void> settle(WidgetTester tester) =>
    tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 8));

void main() {
  late TestEnv env;
  AppController? controller;

  setUp(() async {
    env = await TestEnv.create();
    controller = null;
    await env.configure(specialty: 'multi');
  });

  tearDown(() async {
    controller?.dispose();
    controller = null;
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

  testWidgets('Doctor 360 Workspace: All-in-one operations inside Patient Dossier', (tester) async {
    // 1. Add chair and patient
    env.store.addChair('الكرسي الرئيسي');
    final p = env.store.addPatient(
      name: 'دلال حمود',
      phone: '0988776655',
      sex: 'female',
      allergies: 'سلفا',
    );

    await boot(tester);

    // 2. Doctor opens patient workspace
    controller!.openRoute('/patients');
    await settle(tester);

    await tester.tap(find.text('دلال حمود').first);
    await settle(tester);

    expect(find.byType(PatientWorkspace), findsOneWidget);
    expect(find.text('دلال حمود'), findsWidgets);

    // 3. Verify top AppBar action buttons exist:
    expect(find.text('زيارة'), findsOneWidget);
    expect(find.text('وصفة Rx'), findsOneWidget);
    expect(find.text('موعد'), findsOneWidget);
    expect(find.text('فاتورة'), findsOneWidget);

    // 4. Test Prescriptions tab:
    final rxTab = find.text('الوصفات والإحالات');
    await tester.ensureVisible(rxTab);
    await tester.tap(rxTab);
    await settle(tester);

    expect(find.byType(PrescriptionsPage), findsOneWidget);
    expect(find.text('وصفة جديدة'), findsOneWidget);

    // Write a new Rx Prescription from inside dossier
    await tester.tap(find.text('وصفة جديدة'));
    await settle(tester);

    expect(find.byType(PrescriptionFormDialog), findsOneWidget);
    final medField = find.widgetWithText(TextField, 'الدواء *');
    expect(medField, findsOneWidget);
    await tester.enterText(medField, 'Augmentin 1g');
    await settle(tester);

    // Save prescription
    await tester.tap(find.widgetWithText(FilledButton, 'حفظ الوصفة'));
    await settle(tester);

    // Verify the prescription was saved for this patient
    final rxList = env.store.prescriptions(limit: 10);
    expect(rxList.any((r) => r['patient_id'] == p.id), isTrue);

    // 5. Test Finance tab:
    final finTab = find.text('المالية');
    await tester.ensureVisible(finTab);
    await tester.tap(finTab);
    await settle(tester);

    expect(find.text('الرصيد المالي'), findsOneWidget);
    expect(find.text('فاتورة جديدة'), findsOneWidget);

    // Create a new invoice directly from patient dossier
    await tester.tap(find.text('فاتورة جديدة'));
    await settle(tester);

    expect(find.byType(InvoiceFormDialog), findsOneWidget);
    final descField = find.widgetWithText(TextField, 'الوصف *');
    expect(descField, findsOneWidget);
    await tester.enterText(descField, 'معاينة تخصصية شاملة');

    final priceField = find.widgetWithText(TextField, 'السعر (${env.store.currency})');
    expect(priceField, findsOneWidget);
    await tester.enterText(priceField, '25000');
    await settle(tester);

    await tester.tap(find.widgetWithText(FilledButton, 'إنشاء الفاتورة'));
    await settle(tester);

    final invoices = env.store.invoices(patientId: p.id);
    expect(invoices.length, equals(1));
    expect(invoices.first.totalMinor, equals(2500000));

    // 6. Test Encounters tab:
    final encTab = find.text('الزيارات');
    await tester.ensureVisible(encTab);
    await tester.tap(encTab);
    await settle(tester);

    expect(find.text('الزيارات والمعاينات السريرية'), findsOneWidget);
    expect(find.text('زيارة جديدة'), findsOneWidget);

    // 7. Test Appointments tab:
    final apptTab = find.text('المواعيد');
    await tester.ensureVisible(apptTab);
    await tester.tap(apptTab);
    await settle(tester);

    expect(find.text('موعد جديد'), findsOneWidget);

    // 8. Test Medical History tab:
    final histTab = find.text('التاريخ الطبي');
    await tester.ensureVisible(histTab);
    await tester.tap(histTab);
    await settle(tester);

    expect(find.text('الحساسية'), findsOneWidget);
    expect(find.text('الأمراض المزمنة'), findsOneWidget);
    expect(find.text('الأدوية الحالية'), findsOneWidget);
    expect(find.text('التاريخ المرضي المفصّل'), findsOneWidget);

    // Add chronic condition
    await tester.tap(find.widgetWithText(TextButton, 'إضافة').at(1)); // Add condition
    await settle(tester);

    final condField = find.widgetWithText(TextField, 'اسم المرض المزمن *');
    expect(condField, findsOneWidget);
    await tester.enterText(condField, 'ارتفاع ضغط دم شرياني');
    await settle(tester);

    await tester.tap(find.widgetWithText(FilledButton, 'إضافة'));
    await settle(tester);

    final conditions = env.store.conditionsFor(p.id);
    expect(conditions.any((c) => c['name'] == 'ارتفاع ضغط دم شرياني'), isTrue);
  });
}
