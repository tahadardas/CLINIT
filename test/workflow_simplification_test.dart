import 'package:clinit/app.dart';
import 'package:clinit/screens/dental_labs_page.dart';
import 'package:clinit/screens/patient_dossier_page.dart';
import 'package:clinit/storage/clinic_store.dart';
import 'package:clinit/ui/printable_documents.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Future<void> settle(WidgetTester tester) => tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 8),
    );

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

  testWidgets('Printable medical documents render accurately', (tester) async {
    final patient = env.store.addPatient(name: 'أسامة الخطيب', sex: 'male', phone: '0933112233');
    await boot(tester);

    // 1. Prescription Printable Dialog
    final rx = <String, Object?>{
      'id': 'rx-test-12345678',
      'patient_id': patient.id,
      'patient_name': patient.name,
      'doctor_name': 'د. سامر العلي',
      'issued_at': DateTime.now().toIso8601String(),
    };
    final items = <Map<String, Object?>>[
      {
        'medication': 'Augmentin',
        'strength': '1g',
        'dose': '1 tab',
        'frequency': 'كل 12 ساعة',
        'duration': '7 أيام',
        'instructions': 'بعد الطعام',
      },
    ];

    final ctx = tester.element(find.byType(Scaffold).first);
    showPrintablePrescriptionDialog(
      ctx,
      store: env.store,
      prescription: rx,
      items: items,
      patient: patient,
    );
    await settle(tester);

    expect(find.text('معاينة الطباعة — وصفة طبية'), findsOneWidget);
    expect(find.textContaining('أسامة الخطيب'), findsWidgets);
    expect(find.textContaining('Augmentin 1g'), findsOneWidget);
    expect(find.text('طباعة الوصفة'), findsOneWidget);
    await tester.tap(find.text('إغلاق'));
    await settle(tester);

    // 2. Invoice & Receipt Printable Dialog
    final invoice = env.store.createInvoice(
      patientId: patient.id,
      lines: [InvoiceLineInput(description: 'معالجة لبية', quantity: 1, unitMinor: 50000)],
    );
    final invLines = env.store.invoiceLines(invoice.id);
    final payment = env.store.collectPayment(
      invoiceId: invoice.id,
      amountMinor: 50000,
      method: 'cash',
      idempotencyKey: 'pay-test-1',
    );

    final ctx2 = tester.element(find.byType(Scaffold).first);
    showPrintableInvoiceReceiptDialog(
      ctx2,
      store: env.store,
      invoice: invoice,
      lines: invLines,
      payments: [payment],
    );
    await settle(tester);

    expect(find.text('معاينة الطباعة — سند قبض وفاتورة'), findsOneWidget);
    expect(find.textContaining('معالجة لبية'), findsOneWidget);
    expect(find.text('طباعة السند والفاتورة'), findsOneWidget);
    await tester.tap(find.text('إغلاق'));
    await settle(tester);
  });

  testWidgets('DentalLabsPage allows creating a new lab order directly', (tester) async {
    final patient = env.store.addPatient(name: 'ريم العطار', sex: 'female', phone: '0944556677');
    await boot(tester);

    controller!.openRoute('/dental-labs');
    await settle(tester);

    expect(find.byType(DentalLabsPage), findsOneWidget);
    expect(find.text('طلب مخبر جديد'), findsOneWidget);

    await tester.tap(find.text('طلب مخبر جديد'));
    await settle(tester);

    expect(find.text('طلب وتكليف مخبر أسنان جديد'), findsOneWidget);

    // Search and select patient
    await tester.enterText(find.widgetWithText(TextField, 'ابحث عن المريض'), 'ريم');
    await settle(tester);

    expect(find.text('ريم العطار'), findsWidgets);
    await tester.tap(find.text('ريم العطار').first);
    await settle(tester);

    // Fill lab name
    await tester.enterText(find.widgetWithText(TextField, 'اسم المخبر *'), 'مخبر النخبة للأسنان');
    await settle(tester);

    // Submit
    await tester.tap(find.text('إرسال للمخبر وحفظ'));
    await settle(tester);

    final orders = env.store.dentalLabOrders(patientId: patient.id);
    expect(orders.length, 1);
    expect(orders.first.labName, 'مخبر النخبة للأسنان');
    expect(orders.first.patientName, 'ريم العطار');
  });

  testWidgets('PatientWorkspace integrates orthopedic bone chart when specialty is active', (tester) async {
    final patient = env.store.addPatient(name: 'جهاد سليم', sex: 'male', phone: '0955223344');
    final appt = env.store.addAppointment(
      patientId: patient.id,
      doctorId: env.store.currentUserId,
      chair: 'كرسي العظام',
      start: DateTime.now().add(const Duration(hours: 1)),
      end: DateTime.now().add(const Duration(hours: 1, minutes: 30)),
    );
    env.store.checkInWithUrgency(appt.id);

    await boot(tester);
    controller!.openRoute('/queue');
    await settle(tester);

    await tester.tap(find.byTooltip('فتح ملف المريض').first);
    await settle(tester);

    expect(find.byType(PatientWorkspace), findsOneWidget);
    // Expect to find orthopedic chart tab since specialty is 'multi'
    expect(find.text('مخطط العظام'), findsOneWidget);
  });
}
