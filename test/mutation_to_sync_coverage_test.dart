import 'dart:convert';
import 'package:clinit/storage/clinic_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  group('MutationToSyncCoverage (Phase C.1)', () {
    late TestEnv envA;
    late TestEnv envB;

    setUp(() async {
      envA = await TestEnv.create(deviceName: 'محطة الطبيب', seed: 101);
      await envA.configure();
      await envA.store.login('owner', TestEnv.password);

      envB = await TestEnv.create(deviceName: 'محطة التمريض', seed: 102);
      await envB.configure();
      await envB.store.login('owner', TestEnv.password);

      envA.linkPeer(envB);
    });

    tearDown(() async {
      await envA.dispose();
      await envB.dispose();
    });

    Future<void> replicateAll() async {
      final envelopes = await envA.store.pendingEnvelopes();
      for (final env in envelopes) {
        final result = await envB.store.receiveEnvelope(
          env,
          transportDeviceId: envA.store.identity.deviceId,
        );
        expect(result.ok, isTrue, reason: 'Failed applying ${env['aggregate_type']}: ${result.reason}');
      }
    }

    test('Allergies: addAllergy & removeAllergy write domain, audit, outbox, and replicate', () async {
      final p = envA.store.addPatient(name: 'مريض الحساسية', sex: 'male');
      await replicateAll();

      // Mutation: addAllergy
      envA.store.addAllergy(p.id, 'Penicillin', reaction: 'Rash', severity: 'severe');

      // Check domain write
      final allergies = envA.store.allergiesFor(p.id);
      expect(allergies, hasLength(1));
      expect(allergies.first['substance'], 'Penicillin');

      // Check audit log
      final auditRows = envA.store.database.query("SELECT * FROM audit_events WHERE event='patient.allergy'");
      expect(auditRows, isNotEmpty);

      // Check outbox
      final outbox = envA.store.database.query(
        "SELECT * FROM outbox WHERE entity='patient_allergy' AND action='insert'",
      );
      expect(outbox, hasLength(1));

      // Replicate to peer B
      await replicateAll();
      final peerAllergies = envB.store.allergiesFor(p.id);
      expect(peerAllergies, hasLength(1));
      expect(peerAllergies.first['substance'], 'Penicillin');
      expect(envB.store.patientById(p.id)?.allergies, contains('Penicillin'));

      // Mutation: removeAllergy
      final allergyId = allergies.first['id'] as String;
      envA.store.removeAllergy(allergyId);

      final deleteOutbox = envA.store.database.query(
        "SELECT * FROM outbox WHERE entity='patient_allergy' AND action='delete'",
      );
      expect(deleteOutbox, hasLength(1));

      await replicateAll();
      expect(envB.store.allergiesFor(p.id), isEmpty);
    });

    test('Conditions: addCondition writes domain, audit, outbox, and replicates', () async {
      final p = envA.store.addPatient(name: 'مريض السكري', sex: 'female');
      await replicateAll();

      envA.store.addCondition(p.id, 'Diabetes Mellitus Type 2', onset: '2020', notes: 'Diet controlled');

      expect(envA.store.conditionsFor(p.id), hasLength(1));
      expect(envA.store.database.query("SELECT * FROM audit_events WHERE event='patient.condition'"), isNotEmpty);
      expect(
        envA.store.database.query("SELECT * FROM outbox WHERE entity='patient_condition' AND action='insert'"),
        hasLength(1),
      );

      await replicateAll();
      final peerConditions = envB.store.conditionsFor(p.id);
      expect(peerConditions, hasLength(1));
      expect(peerConditions.first['name'], 'Diabetes Mellitus Type 2');
    });

    test('Medications: addMedication & stopMedication write domain, audit, outbox, and replicate', () async {
      final p = envA.store.addPatient(name: 'مريض الضغط', sex: 'male');
      await replicateAll();

      envA.store.addMedication(p.id, 'Amlodipine', dose: '5mg', frequency: 'daily');

      expect(envA.store.medicationsFor(p.id), hasLength(1));
      expect(envA.store.database.query("SELECT * FROM audit_events WHERE event='patient.medication'"), isNotEmpty);
      expect(
        envA.store.database.query("SELECT * FROM outbox WHERE entity='patient_medication' AND action='insert'"),
        hasLength(1),
      );

      await replicateAll();
      expect(envB.store.medicationsFor(p.id), hasLength(1));
      expect(envB.store.medicationsFor(p.id).first['drug'], 'Amlodipine');

      // Stop medication
      final medId = envA.store.medicationsFor(p.id).first['id'] as String;
      envA.store.stopMedication(medId);

      expect(
        envA.store.database.query("SELECT * FROM outbox WHERE entity='patient_medication' AND action='update'"),
        hasLength(1),
      );

      await replicateAll();
      expect(envB.store.medicationsFor(p.id), isEmpty);
    });

    test('History: saveHistory writes domain, audit, outbox, and replicates', () async {
      final p = envA.store.addPatient(name: 'مريض الجراحة', sex: 'male');
      await replicateAll();

      envA.store.saveHistory(p.id, riskNote: 'High bleeding risk', surgical: 'Appendectomy 2015');

      expect(envA.store.historyFor(p.id)['risk_note'], 'High bleeding risk');
      expect(envA.store.database.query("SELECT * FROM audit_events WHERE event='patient.history'"), isNotEmpty);
      expect(
        envA.store.database.query("SELECT * FROM outbox WHERE entity='patient_history' AND action='update'"),
        hasLength(1),
      );

      await replicateAll();
      expect(envB.store.historyFor(p.id)['risk_note'], 'High bleeding risk');
      expect(envB.store.historyFor(p.id)['surgical_history'], 'Appendectomy 2015');
    });

    test('Prescriptions & items: addPrescription & signPrescription write domain, audit, outbox, and replicate with items', () async {
      final p = envA.store.addPatient(name: 'مريض الوصفة', sex: 'female');
      await replicateAll();

      final rxId = envA.store.addPrescription(
        patientId: p.id,
        notes: 'Take with food',
        items: [
          {'medication': 'Amoxicillin', 'strength': '500mg', 'dose': '1 tab', 'frequency': 'TID', 'duration': '7 days'},
          {'medication': 'Ibuprofen', 'strength': '400mg', 'dose': '1 tab', 'frequency': 'PRN', 'duration': '3 days'},
        ],
      );

      expect(envA.store.prescriptionItems(rxId), hasLength(2));
      expect(envA.store.database.query("SELECT * FROM audit_events WHERE event='prescription.create'"), isNotEmpty);

      final rxOutbox = envA.store.database.query(
        "SELECT * FROM outbox WHERE entity='prescription' AND action='insert'",
      );
      expect(rxOutbox, hasLength(1));
      final payload = jsonDecode(rxOutbox.first['payload'] as String)['payload'] as Map<String, dynamic>;
      expect(payload['items'], hasLength(2));

      await replicateAll();
      final peerRx = envB.store.prescriptions(patientId: p.id);
      expect(peerRx, hasLength(1));
      expect(peerRx.first['id'], rxId);
      final peerItems = envB.store.prescriptionItems(rxId);
      expect(peerItems, hasLength(2));
      expect(peerItems.map((i) => i['medication']), containsAll(['Amoxicillin', 'Ibuprofen']));

      // Sign prescription
      envA.store.signPrescription(rxId);
      expect(envA.store.database.query("SELECT * FROM audit_events WHERE event='prescription.sign'"), isNotEmpty);
      expect(
        envA.store.database.query("SELECT * FROM outbox WHERE entity='prescription' AND action='sign'"),
        hasLength(1),
      );

      await replicateAll();
      expect(envB.store.prescriptions(patientId: p.id).first['status'], 'signed');
    });

    test('Invoices & lines: createInvoice replicates lines completely to peer', () async {
      final p = envA.store.addPatient(name: 'مريض الفاتورة', sex: 'male');
      await replicateAll();

      final inv = envA.store.createInvoice(
        patientId: p.id,
        lines: [
          const InvoiceLineInput(description: 'Dental Examination', unitMinor: 5000, quantity: 1),
          const InvoiceLineInput(description: 'Composite Filling', unitMinor: 15000, quantity: 2),
        ],
      );

      expect(envA.store.invoiceLines(inv.id), hasLength(2));
      expect(
        envA.store.database.query("SELECT * FROM outbox WHERE entity='invoice' AND action='insert'"),
        hasLength(1),
      );

      await replicateAll();
      final peerInv = envB.store.invoiceById(inv.id);
      expect(peerInv, isNotNull);
      expect(peerInv!.totalMinor, inv.totalMinor);
      final peerLines = envB.store.invoiceLines(inv.id);
      expect(peerLines, hasLength(2));
      expect(peerLines.map((l) => l.description), containsAll(['Dental Examination', 'Composite Filling']));
    });

    test('Waiting queue: checkInWithUrgency & callNextPatient write outbox and replicate', () async {
      final p = envA.store.addPatient(name: 'مريض الدور', sex: 'male');
      final apt = envA.store.addAppointment(
        patientId: p.id,
        doctorId: 'owner',
        chair: 'كرسي 1',
        start: DateTime.now().add(const Duration(hours: 1)),
        end: DateTime.now().add(const Duration(hours: 1, minutes: 30)),
      );
      await replicateAll();

      envA.store.checkInWithUrgency(apt.id, urgency: 'urgent');

      expect(
        envA.store.database.query("SELECT * FROM outbox WHERE entity='waiting_queue'"),
        hasLength(1),
      );

      await replicateAll();
      final peerQueue = envB.store.waitingQueue;
      expect(peerQueue, hasLength(1));
      expect(peerQueue.first['urgency'], 'urgent');

      envA.store.callNextPatient();
      await replicateAll();
      expect(envB.store.waitingQueue.first['status'], 'called');
    });

    test('Cash shifts: openShift & closeShift write domain, audit, outbox, and replicate', () async {
      final shift = envA.store.openShift(openingMinor: 10000, note: 'Morning shift');

      expect(shift.status, 'open');
      expect(envA.store.database.query("SELECT * FROM audit_events WHERE event='shift.open'"), isNotEmpty);
      expect(
        envA.store.database.query("SELECT * FROM outbox WHERE entity='cash_shift' AND action='insert'"),
        hasLength(1),
      );

      await replicateAll();
      final peerShifts = envB.store.cashShifts();
      expect(peerShifts, hasLength(1));
      expect(peerShifts.first.id, shift.id);
      expect(peerShifts.first.status, 'open');

      envA.store.closeShift(countedMinor: 10000, note: 'Balanced');
      expect(
        envA.store.database.query("SELECT * FROM outbox WHERE entity='cash_shift' AND action='update'"),
        hasLength(1),
      );

      await replicateAll();
      expect(envB.store.cashShifts().first.status, 'closed');
    });
  });
}
