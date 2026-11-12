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

  test('lab order goes sent → received → fitted and keeps the received date', () {
    final patient = env.store.addPatient(name: 'مريض المخبر', sex: 'male');
    final order = env.store.addDentalLabOrder(
      patientId: patient.id,
      tooth: 26,
      labName: 'مخبر الاختبار',
      workType: 'تاج',
      costMinor: 1000,
    );
    expect(order.status, 'sent');

    final receivedAt = DateTime.utc(2026, 11, 1, 10);
    env.store.updateDentalLabOrderStatus(order.id, 'received', receivedAt: receivedAt);
    final received = env.store.dentalLabOrders(patientId: patient.id).single;
    expect(received.status, 'received');
    expect(received.receivedAt!.toUtc(), receivedAt);

    env.store.updateDentalLabOrderStatus(order.id, 'fitted');
    final fitted = env.store.dentalLabOrders(patientId: patient.id).single;
    expect(fitted.status, 'fitted');
    expect(fitted.receivedAt!.toUtc(), receivedAt, reason: 'fitting must not overwrite the received date');
  });

  test('lab order links to a procedure and rejects an invalid status', () {
    final patient = env.store.addPatient(name: 'مريض آخر', sex: 'female');
    env.store.addProcedure(patientId: patient.id, tooth: 11, surface: 'O', procedureName: 'تاج');
    final procedure = env.store.procedures(patient.id).single;
    final order = env.store.addDentalLabOrder(
      patientId: patient.id,
      tooth: 11,
      procedureId: procedure.id,
      labName: 'مخبر',
      workType: 'تاج',
    );
    expect(order.procedureId, procedure.id);
    expect(env.store.procedures(patient.id).single.labOrderId, order.id);
    expect(() => env.store.updateDentalLabOrderStatus(order.id, 'bogus'), throwsArgumentError);
  });
}
