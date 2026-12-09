import 'package:flutter_test/flutter_test.dart';
import 'package:clinit/storage/clinic_store.dart';
import 'helpers.dart';

void main() {
  late TestEnv env;
  late ClinicStore store;

  setUp(() async {
    env = await TestEnv.create();
    store = env.store;
    await env.configure();
  });

  tearDown(() async => env.dispose());

  test('free tier allows up to 25 patients, warns at 20 and 23, and blocks 26th patient', () async {
    expect(store.isCommercialLicensed, false);
    expect(store.freeTierWarning, isNull);

    // Register 19 patients
    for (var i = 1; i <= 19; i++) {
      store.addPatient(name: 'مريض تجريبي $i', sex: 'male', phone: '05000000$i');
    }
    expect(store.totalPatientsCount, 19);
    expect(store.freeTierWarning, isNull);

    // 20th patient triggers warning
    store.addPatient(name: 'مريض تجريبي 20', sex: 'female');
    expect(store.totalPatientsCount, 20);
    expect(store.freeTierWarning, contains('تم تسجيل 20 مريضاً من أصل 25'));

    // 21 and 22
    store.addPatient(name: 'مريض تجريبي 21', sex: 'male');
    store.addPatient(name: 'مريض تجريبي 22', sex: 'male');

    // 23rd patient triggers critical warning
    store.addPatient(name: 'مريض تجريبي 23', sex: 'female');
    expect(store.totalPatientsCount, 23);
    expect(store.freeTierWarning, contains('تبقى 2'));

    // 24 and 25
    store.addPatient(name: 'مريض تجريبي 24', sex: 'female');
    final p25 = store.addPatient(name: 'مريض تجريبي 25', sex: 'female');
    expect(store.totalPatientsCount, 25);
    expect(store.freeTierWarning, contains('تم بلوغ الحد الأقصى للنسخة المجانية'));

    // 26th patient is strictly blocked
    expect(
      () => store.addPatient(name: 'مريض تجريبي 26', sex: 'male'),
      throwsA(isA<StateError>().having((e) => e.message, 'message', contains('تم استنفاد الحد الأقصى للمرضى'))),
    );

    // Audit logged for license limit reached
    final limitAudits = store.database.query("SELECT * FROM audit_events WHERE event='license.limit_reached'");
    expect(limitAudits, isNotEmpty);

    // Clinical and financial operations continue to work for patient #25 without locking
    final now = DateTime.now();
    final appt = store.addAppointment(
      patientId: p25.id,
      doctorId: store.currentUserId,
      chair: 'chair-1',
      start: now.add(const Duration(hours: 2)),
      end: now.add(const Duration(hours: 2, minutes: 30)),
      reason: 'فحص دوري للمريض 25',
    );
    expect(appt.id, isNotEmpty);

    final invoice = store.createInvoice(
      patientId: p25.id,
      lines: const [InvoiceLineInput(description: 'كشفية سريرية', quantity: 1, unitMinor: 5000)],
    );
    expect(invoice.id, isNotEmpty);

    store.collectPayment(
      invoiceId: invoice.id,
      amountMinor: 5000,
      method: 'cash',
      idempotencyKey: 'pay-p25',
    );
    final reloadedInvoice = store.invoiceById(invoice.id)!;
    expect(reloadedInvoice.paidMinor, 5000);
  });

  test('mergePatients merges duplicate into primary, migrates history and decrements count', () async {
    final primary = store.addPatient(name: 'أحمد الأصلي', sex: 'male', phone: '0599111222');
    final duplicate = store.addPatient(name: 'أحمد المكرر', sex: 'male', phone: '0599111222');

    final invoice = store.createInvoice(
      patientId: duplicate.id,
      lines: const [InvoiceLineInput(description: 'حشوة سنية تجميلية', quantity: 1, unitMinor: 8000)],
    );

    expect(store.totalPatientsCount, 2);

    store.mergePatients(primaryId: primary.id, duplicateId: duplicate.id);

    // The duplicate keeps its original identifier as an archived merge source.
    expect(store.totalPatientsCount, 1);
    expect(store.patientById(duplicate.id)!.active, isFalse);
    expect(store.database.query('SELECT merged_into FROM patients WHERE id=?', [duplicate.id]).single['merged_into'], primary.id);

    // Invoices migrated to primary
    final reloadedInvoice = store.invoiceById(invoice.id)!;
    expect(reloadedInvoice.patientId, primary.id);

    // Audit logged
    final mergeAudit = store.database.query("SELECT * FROM audit_events WHERE event='patient.merge'");
    expect(mergeAudit, isNotEmpty);
  });

  test('merge preserves structured clinical rows and both unique histories', () async {
    final primary = store.addPatient(name: 'أصل وهمي', sex: 'male', allergies: 'تنبيه أصلي');
    final duplicate = store.addPatient(
      name: 'نسخة وهمية', sex: 'male', allergies: 'تنبيه مصدر',
      history: 'تاريخ مصدر مصطنع', notes: 'ملاحظة مصدر مصطنعة',
    );
    store.addAllergy(duplicate.id, 'مادة تجريبية');
    store.database.execute(
      "INSERT INTO patient_history(id,patient_id,risk_note,recorded_by,updated_at) VALUES(?,?,?,?,?)",
      ['history-primary', primary.id, 'سجل أول', 'owner', '2026-01-01'],
    );
    store.database.execute(
      "INSERT INTO patient_history(id,patient_id,risk_note,recorded_by,updated_at) VALUES(?,?,?,?,?)",
      ['history-duplicate', duplicate.id, 'سجل ثان', 'owner', '2026-01-01'],
    );

    store.mergePatients(primaryId: primary.id, duplicateId: duplicate.id);

    expect(store.database.query('SELECT patient_id FROM patient_allergies').single['patient_id'], primary.id);
    expect(store.database.query('SELECT risk_note FROM patient_history').map((r) => r['risk_note']), containsAll(['سجل أول', 'سجل ثان']));
    final visible = store.historyRecordsFor(primary.id);
    expect(visible.map((r) => r['risk_note']), containsAll(['سجل أول', 'سجل ثان']));
    expect(visible.map((r) => r['patient_id']), containsAll([primary.id, duplicate.id]));
    final sourceSummary = store.mergedClinicalSummariesFor(primary.id).single;
    expect(sourceSummary['allergies'], 'مادة تجريبية');
    expect(sourceSummary['history'], 'تاريخ مصدر مصطنع');
    expect(sourceSummary['notes'], 'ملاحظة مصدر مصطنعة');
    store.database.execute(
      'UPDATE patient_history SET surgical_history=? WHERE patient_id=?',
      ['عملية وصلت بعد الدمج', duplicate.id],
    );
    expect(store.historyRecordsFor(primary.id).where((r) => r['patient_id'] == duplicate.id).single['surgical_history'],
      'عملية وصلت بعد الدمج');
    expect(store.database.query('PRAGMA foreign_key_check'), isEmpty);
  });
}
