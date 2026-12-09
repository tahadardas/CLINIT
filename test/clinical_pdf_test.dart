import 'dart:io';

import 'package:clinit/domain/models.dart';
import 'package:clinit/services/clinical_pdf.dart';
import 'package:clinit/storage/clinic_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late TestEnv env;
  late ClinicStore store;

  setUp(() async {
    env = await TestEnv.create();
    await env.configure();
    store = env.store;
  });
  tearDown(() async => env.dispose());

  test(
    'prescription, invoice/receipt and referral produce offline PDF bytes',
    () async {
      final patient = store.addPatient(name: 'مريض وهمي للطباعة', sex: 'male');
      final prescription = await ClinicalPdf.prescription(
        store: store,
        prescription: {
          'id': 'rx-test-001',
          'patient_name': patient.name,
          'doctor_name': 'طبيب الاختبار',
          'issued_at': '2026-01-02T10:00:00',
        },
        items: const [
          {
            'medication': 'دواء تجريبي',
            'strength': '500 mg',
            'dose': 'قرص واحد',
            'frequency': 'مرتين يومياً',
          },
        ],
        patient: patient,
      );

      final invoice = store.createInvoice(
        patientId: patient.id,
        lines: const [
          InvoiceLineInput(
            description: 'إجراء تجريبي',
            quantity: 1,
            unitMinor: 12500,
          ),
        ],
      );
      store.collectPayment(
        invoiceId: invoice.id,
        amountMinor: 5000,
        method: 'cash',
        idempotencyKey: 'pdf-test-payment',
      );
      final receipt = await ClinicalPdf.invoiceReceipt(
        store: store,
        invoice: store.invoices(patientId: patient.id).single,
        lines: store.invoiceLines(invoice.id),
        payments: store.payments(invoiceId: invoice.id),
      );

      final referral = await ClinicalPdf.referral(
        store: store,
        referral: ClinicalReferral(
          id: 'ref-test-001',
          patientId: patient.id,
          patientName: patient.name,
          doctorId: store.currentUserId,
          doctorName: 'طبيب الاختبار',
          specialty: 'أشعة',
          destination: 'مركز تجريبي',
          reason: 'فحص وهمي',
          status: 'draft',
          createdAt: DateTime(2026, 1, 2),
        ),
        patient: patient,
      );

      for (final bytes in [prescription, receipt, referral]) {
        expect(bytes.length, greaterThan(5000));
        expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      }
      if (const bool.fromEnvironment('CLINIT_PDF_VISUAL')) {
        final output = Directory('build/pdf_review')
          ..createSync(recursive: true);
        File('${output.path}/prescription.pdf').writeAsBytesSync(prescription);
        File('${output.path}/invoice_receipt.pdf').writeAsBytesSync(receipt);
        File('${output.path}/referral.pdf').writeAsBytesSync(referral);
      }
      final audits = store.database.query(
        "SELECT event,target_id FROM audit_events WHERE event='document.pdf.generated'",
      );
      expect(audits, hasLength(3));
    },
  );

  test('explicit print denial prevents document generation', () async {
    final ownerId = store.currentUserId;
    final doctor = await store.createUser(
      name: 'طبيب بدون طباعة',
      role: 'doctor',
      password: TestEnv.password,
    );
    store.overridePermission(doctor.id, 'prescriptions', 'print', false);
    store.logout();
    await store.login(doctor.id, TestEnv.password);
    expect(store.can('prescriptions', 'view'), isTrue);
    expect(store.can('prescriptions', 'print'), isFalse);
    expect(store.can('prescriptions', 'export'), isTrue);
    await expectLater(
      ClinicalPdf.prescription(
        store: store,
        prescription: const {'id': 'denied-rx', 'patient_name': 'مريض وهمي'},
        items: const [],
      ),
      throwsStateError,
    );
    expect(
      store.database.query(
        "SELECT 1 FROM audit_events WHERE event='document.print.denied' AND target_id='denied-rx'",
      ),
      isNotEmpty,
    );
    final exported = await ClinicalPdf.prescription(
      store: store,
      prescription: const {'id': 'export-rx', 'patient_name': 'مريض وهمي'},
      items: const [],
      action: 'export',
    );
    expect(String.fromCharCodes(exported.take(5)), '%PDF-');

    store.logout();
    await store.login(ownerId, TestEnv.password);
    store.overridePermission(doctor.id, 'prescriptions', 'view', false);
    store.logout();
    await store.login(doctor.id, TestEnv.password);
    await expectLater(
      ClinicalPdf.prescription(
        store: store,
        prescription: const {
          'id': 'view-denied-rx',
          'patient_name': 'مريض وهمي',
        },
        items: const [],
        action: 'export',
      ),
      throwsStateError,
    );
  });

  test('long Arabic prescription flows onto additional A4 pages', () async {
    final bytes = await ClinicalPdf.prescription(
      store: store,
      prescription: const {
        'id': 'long-rx',
        'patient_name': 'مريض وهمي متعدد الوصفات',
        'doctor_name': 'طبيب الاختبار',
      },
      items: List.generate(
        60,
        (index) => {
          'medication': 'دواء تجريبي رقم ${index + 1}',
          'dose': 'جرعة وهمية',
          'instructions':
              'تعليمات طويلة لتجربة انتقال المحتوى بين صفحات PDF من دون فقد سطر',
        },
      ),
    );
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    if (const bool.fromEnvironment('CLINIT_PDF_VISUAL')) {
      final output = Directory('build/pdf_review')..createSync(recursive: true);
      File('${output.path}/long_prescription.pdf').writeAsBytesSync(bytes);
    }
  });
}
