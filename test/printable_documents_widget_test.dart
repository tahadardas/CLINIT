import 'package:clinit/domain/models.dart';
import 'package:clinit/ui/printable_documents.dart';
import 'package:clinit/storage/clinic_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  late TestEnv env;
  setUp(() async {
    env = await TestEnv.create();
    await env.configure();
  });
  tearDown(() async => env.dispose());

  testWidgets(
    'print and PDF export remain separate in the prescription dialog',
    (tester) async {
      final doctor = (await tester.runAsync(
        () => env.store.createUser(
          name: 'طبيب الاختبار الثاني',
          role: 'doctor',
          password: TestEnv.password,
        ),
      ))!;
      env.store.overridePermission(doctor.id, 'prescriptions', 'print', false);
      env.store.logout();
      await tester.runAsync(() => env.store.login(doctor.id, TestEnv.password));

      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showPrintablePrescriptionDialog(
                  context,
                  store: env.store,
                  prescription: const {
                    'id': 'rx-widget',
                    'patient_name': 'مريض وهمي',
                    'doctor_name': 'طبيب الاختبار',
                  },
                  items: const [],
                ),
                child: const Text('فتح الوصفة'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('فتح الوصفة'));
      await tester.pumpAndSettle();
      final printButton = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'طباعة الوصفة'),
      );
      final saveButton = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'حفظ PDF'),
      );
      expect(printButton.onPressed, isNull);
      expect(saveButton.onPressed, isNotNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'invoice and referral print dialogs keep actions reachable at 320dp',
    (tester) async {
      final oldErrorHandler = FlutterError.onError;
      FlutterError.onError = (details) {
        printOnFailure(details.toString());
        oldErrorHandler?.call(details);
      };
      addTearDown(() => FlutterError.onError = oldErrorHandler);
      final patient = env.store.addPatient(
        name: 'مريض طباعة وهمي',
        sex: 'male',
      );
      final invoice = env.store.createInvoice(
        patientId: patient.id,
        lines: const [
          InvoiceLineInput(
            description: 'إجراء تجريبي',
            quantity: 1,
            unitMinor: 10000,
          ),
        ],
      );
      final referral = ClinicalReferral(
        id: 'ref-widget',
        patientId: patient.id,
        patientName: patient.name,
        doctorId: env.store.currentUserId,
        doctorName: 'طبيب الاختبار',
        specialty: 'أشعة',
        destination: 'مركز تجريبي',
        reason: 'فحص وهمي',
        status: 'draft',
        createdAt: DateTime(2026, 1, 2),
      );
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  TextButton(
                    onPressed: () => showPrintableInvoiceReceiptDialog(
                      context,
                      store: env.store,
                      invoice: invoice,
                      lines: env.store.invoiceLines(invoice.id),
                      payments: const [],
                    ),
                    child: const Text('فتح الفاتورة'),
                  ),
                  TextButton(
                    onPressed: () => showPrintableReferralDialog(
                      context,
                      store: env.store,
                      referral: referral,
                      patient: patient,
                    ),
                    child: const Text('فتح الإحالة'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('فتح الفاتورة'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(OutlinedButton, 'حفظ PDF'), findsOneWidget);
      expect(
        find.widgetWithText(FilledButton, 'طباعة السند والفاتورة'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('إغلاق').first);
      await tester.pumpAndSettle();

      await tester.tap(find.text('فتح الإحالة'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(OutlinedButton, 'حفظ PDF'), findsOneWidget);
      expect(
        find.widgetWithText(FilledButton, 'طباعة الإحالة'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
