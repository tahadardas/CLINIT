import 'package:clinit/storage/clinic_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  late TestEnv env;

  setUp(() async {
    env = await TestEnv.create();
    await env.configure();
  });

  tearDown(() async => env.dispose());

  test(
    'an encounter cannot reference an appointment owned by another patient',
    () {
      final first = env.store.addPatient(name: 'مريض الموعد', sex: 'male');
      final second = env.store.addPatient(name: 'مريض آخر', sex: 'female');
      final appointment = env.store.addAppointment(
        patientId: first.id,
        doctorId: env.store.currentUserId,
        chair: 'الكرسي 1',
        start: DateTime.now().add(const Duration(days: 1)),
        end: DateTime.now().add(const Duration(days: 1, minutes: 30)),
      );

      expect(
        () => env.store.addEncounter(
          patientId: second.id,
          appointmentId: appointment.id,
          complaint: 'مراجعة',
        ),
        throwsStateError,
      );
      expect(env.store.encounters(patientId: second.id), isEmpty);
      expect(env.store.appointmentById(appointment.id)!.status, 'scheduled');
    },
  );

  test('check-in cannot resurrect a completed appointment', () {
    final patient = env.store.addPatient(name: 'مريض مكتمل', sex: 'male');
    final appointment = env.store.addAppointment(
      patientId: patient.id,
      doctorId: env.store.currentUserId,
      chair: 'الكرسي 1',
      start: DateTime.now().add(const Duration(days: 1)),
      end: DateTime.now().add(const Duration(days: 1, minutes: 30)),
    );
    env.store.updateAppointmentStatus(appointment.id, 'in_progress');
    env.store.updateAppointmentStatus(appointment.id, 'completed');

    expect(
      () => env.store.checkInWithUrgency(appointment.id),
      throwsStateError,
    );
    expect(env.store.appointmentById(appointment.id)!.status, 'completed');
  });

  test('check-in and calling a patient are audited and queued for sync', () {
    final patient = env.store.addPatient(name: 'مريض الانتظار', sex: 'male');
    final appointment = env.store.addAppointment(
      patientId: patient.id,
      doctorId: env.store.currentUserId,
      chair: 'الكرسي 1',
      start: DateTime.now().add(const Duration(days: 1)),
      end: DateTime.now().add(const Duration(days: 1, minutes: 30)),
    );

    env.store.checkInWithUrgency(appointment.id, urgency: 'priority');
    env.store.callPatient(appointment.id);

    final queue = env.store.database.query(
      'SELECT * FROM waiting_queue WHERE appointment_id=?',
      [appointment.id],
    ).single;
    expect(queue['status'], 'called');
    expect(
      env.store.database.query(
        "SELECT * FROM outbox WHERE entity='appointment' AND entity_id=? AND action='update'",
        [appointment.id],
      ),
      isNotEmpty,
    );
    expect(
      env.store.database.query(
        "SELECT * FROM outbox WHERE entity='waiting_queue' AND entity_id=?",
        [queue['id']],
      ).length,
      2,
    );
    expect(
      env.store
          .auditEvents(limit: 100)
          .any((event) => event.event == 'queue.call'),
      isTrue,
    );
  });

  test(
    'a signed encounter amendment preserves corrected notes and diagnosis',
    () {
      final patient = env.store.addPatient(name: 'مريض التصحيح', sex: 'female');
      final encounter = env.store.addEncounter(
        patientId: patient.id,
        complaint: 'ألم',
        notes: 'الملاحظة الأصلية',
        diagnosis: 'التشخيص الأصلي',
      );
      env.store.signEncounter(encounter.id);

      env.store.amendEncounter(
        encounter.id,
        'نتيجة فحص إضافية',
        'الملاحظة المصححة',
        revisedDiagnosis: 'التشخيص المصحح',
      );

      final amendment = env.store.amendmentsFor(encounter.id).single;
      expect(amendment['old_notes'], 'الملاحظة الأصلية');
      expect(amendment['new_notes'], 'الملاحظة المصححة');
      expect(amendment['old_diagnosis'], 'التشخيص الأصلي');
      expect(amendment['new_diagnosis'], 'التشخيص المصحح');
      expect(env.store.effectiveNotes(encounter.id), 'الملاحظة المصححة');
      expect(env.store.effectiveDiagnosis(encounter.id), 'التشخيص المصحح');
    },
  );

  test(
    'pending payments do not settle an invoice before coordinator confirmation',
    () async {
      final peer = await TestEnv.create(deviceName: 'جهاز الاستقبال', seed: 2);
      addTearDown(peer.dispose);
      env.linkPeer(peer);
      await peer.store.login('owner', TestEnv.password);

      final patient = peer.store.addPatient(name: 'مريض دفع معلق', sex: 'male');
      final invoice = peer.store.createInvoice(
        patientId: patient.id,
        lines: const [
          InvoiceLineInput(
            description: 'خدمة طبية',
            quantity: 1,
            unitMinor: 10000,
          ),
        ],
      );
      final payment = peer.store.collectPayment(
        invoiceId: invoice.id,
        amountMinor: 10000,
        method: 'cash',
        idempotencyKey: 'pending-payment',
      );

      expect(payment.commitState, 'pending');
      expect(peer.store.invoiceById(invoice.id)!.paidMinor, 0);
      expect(peer.store.invoiceById(invoice.id)!.status, 'unpaid');
      expect(peer.store.dashboardStats().collectedTodayMinor, 0);
      expect(peer.store.profitReport().collected, 0);
      expect(peer.store.dailyReport(DateTime.now())['collected_minor'], 0);

      peer.store.markEntityCommitted('invoice', invoice.id);
      peer.store.markEntityCommitted('payment', payment.id);

      expect(peer.store.invoiceById(invoice.id)!.paidMinor, 10000);
      expect(peer.store.invoiceById(invoice.id)!.status, 'paid');
      expect(peer.store.dashboardStats().collectedTodayMinor, 10000);
      expect(peer.store.profitReport().collected, 10000);
    },
  );
}
