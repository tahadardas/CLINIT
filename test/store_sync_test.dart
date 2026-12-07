import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:clinit/domain/canonical.dart';
import 'package:clinit/storage/clinic_store.dart';
import 'package:clinit/storage/database.dart';
import 'helpers.dart';

void main() {
  late TestEnv a;
  late TestEnv b;
  late ClinicStore primary;
  late ClinicStore peer;

  setUp(() async {
    a = await TestEnv.create(deviceName: 'جهاز المنسق', seed: 1);
    await a.configure();
    b = await TestEnv.create(deviceName: 'جهاز الاستقبال', seed: 2);
    a.linkPeer(b);
    primary = a.store;
    peer = b.store;
    await peer.login('owner', TestEnv.password);
  });

  tearDown(() async {
    await a.dispose();
    await b.dispose();
  });

  Future<List<Map<String, Object?>>> outgoing({String type = ''}) async {
    await primary.sealPendingOperations();
    final all = await primary.pendingEnvelopes(
      peerDeviceId: peer.identity.deviceId,
    );
    return type.isEmpty
        ? all
        : all.where((w) => w['aggregate_type'] == type).toList();
  }

  Future<List<SyncApplyResult>> deliver(
    List<Map<String, Object?>> wires, {
    bool markSent = true,
  }) async {
    final results = <SyncApplyResult>[];
    for (final w in wires) {
      final r = await peer.receiveEnvelope(
        w,
        transportDeviceId: primary.identity.deviceId,
      );
      results.add(r);
      if (markSent && r.ok) primary.markOperationSent(w['op_id'] as String);
    }
    return results;
  }

  Future<List<SyncApplyResult>> exchange(
    ClinicStore from,
    ClinicStore to, {
    String type = '',
  }) async {
    await from.sealPendingOperations();
    final all = await from.pendingEnvelopes(peerDeviceId: to.identity.deviceId);
    final wires = type.isEmpty
        ? all
        : all.where((w) => w['aggregate_type'] == type).toList();
    final results = <SyncApplyResult>[];
    for (final w in wires) {
      final r = await to.receiveEnvelope(
        w,
        transportDeviceId: from.identity.deviceId,
      );
      results.add(r);
      if (r.ok) from.markOperationSent(w['op_id'] as String);
    }
    return results;
  }

  /// Re-signs a wire after changing fields: exactly what a malicious or deposed device sends.
  Future<Map<String, Object?>> resigned(
    Map<String, Object?> wire,
    Map<String, Object?> changes, {
    ClinicStore? signer,
  }) async {
    final unsigned = {...wire, ...changes}
      ..remove('signature')
      ..remove('_sequence');
    final signature = await (signer ?? primary).identity.sign(
      utf8.encode(canonicalJson(unsigned)),
    );
    return {...unsigned, 'signature': signature};
  }

  test('a signed operation applies once and replays as a duplicate', () async {
    final patient = primary.addPatient(
      name: 'مريض المزامنة',
      sex: 'male',
      allergies: 'بنسلين',
    );
    final wires = await outgoing(type: 'patient');
    expect(wires.length, 1);
    final results = await deliver(wires);
    expect(results.single.outcome, SyncOutcome.applied);
    expect(peer.patientById(patient.id)!.name, 'مريض المزامنة');
    expect(peer.patientById(patient.id)!.allergies, 'بنسلين');

    final replay = await peer.receiveEnvelope(
      wires.single,
      transportDeviceId: primary.identity.deviceId,
    );
    expect(replay.outcome, SyncOutcome.duplicate);
    expect(peer.count('patients'), 1);
    expect(peer.verifyAuditChain(), isNull);
  });

  test('a tampered payload fails signature verification', () async {
    primary.addPatient(name: 'مريض أصلي', sex: 'male');
    final wire = (await outgoing(type: 'patient')).single;
    final tampered = {
      ...wire,
      'payload': {
        ...wire['payload'] as Map<String, Object?>,
        'name': 'مريض مزور',
      },
    };
    final result = await peer.receiveEnvelope(
      tampered,
      transportDeviceId: primary.identity.deviceId,
    );
    expect(result.outcome, SyncOutcome.rejected);
    expect(result.reason, 'signature');
    expect(peer.count('patients'), 0);
  });

  test('a foreign clinic and a mismatched transport are rejected', () async {
    primary.addPatient(name: 'مريض العيادة', sex: 'male');
    final wire = (await outgoing(type: 'patient')).single;
    final foreign = await peer.receiveEnvelope({
      ...wire,
      'clinic_id': 'other-clinic',
    }, transportDeviceId: primary.identity.deviceId);
    expect(foreign.reason, 'clinic');
    final mismatch = await peer.receiveEnvelope(
      wire,
      transportDeviceId: 'device-9999',
    );
    expect(mismatch.reason, 'origin');
    expect(peer.count('patients'), 0);
  });

  test(
    'a correctly signed envelope from an older schema is rejected',
    () async {
      primary.addPatient(name: 'مريض مخطط قديم', sex: 'male');
      final wire = (await outgoing(type: 'patient')).single;
      final oldSchema = await resigned(wire, {
        'schema_version': ClinicDatabase.latestSchemaVersion - 1,
      });
      final result = await peer.receiveEnvelope(
        oldSchema,
        transportDeviceId: primary.identity.deviceId,
      );
      expect(result.outcome, SyncOutcome.rejected);
      expect(result.reason, 'schema');
      expect(peer.count('patients'), 0);
    },
  );

  test('a revoked device can no longer replicate', () async {
    primary.addPatient(name: 'مريض قبل الإلغاء', sex: 'male');
    final wire = (await outgoing(type: 'patient')).single;
    peer.revokeDevice(primary.identity.deviceId, 'جهاز مفقود');
    final result = await peer.receiveEnvelope(
      wire,
      transportDeviceId: primary.identity.deviceId,
    );
    expect(result.outcome, SyncOutcome.rejected);
    expect(result.reason, 'untrusted');
    expect(peer.isDeviceTrusted(primary.identity.deviceId), false);
  });

  test('unknown payload columns are ignored instead of reaching SQL', () async {
    final patient = primary.addPatient(name: 'مريض الحقول', sex: 'male');
    primary.enqueueOperation(
      entity: 'patient',
      entityId: patient.id,
      action: 'update',
      payload: {
        'id': patient.id,
        'phone': '0599999999',
        'name); DROP TABLE patients;--': 'malicious',
        'version': 2,
      },
    );
    final results = await deliver(await outgoing(type: 'patient'));
    expect(results.last.outcome, SyncOutcome.applied);
    expect(peer.patientById(patient.id)!.phone, '0599999999');
    expect(peer.count('patients'), 1);
  });

  test(
    'clinical scope withholds encounters and redacts patient clinical fields',
    () async {
      primary.setDeviceClinicalAccess(peer.identity.deviceId, false);
      final patient = primary.addPatient(
        name: 'مريض مقيد',
        sex: 'female',
        allergies: 'لاتكس',
        history: 'سكري',
      );
      primary.addEncounter(
        patientId: patient.id,
        complaint: 'ألم ضرس',
        notes: 'فحص سريري',
      );
      await primary.sealPendingOperations();

      final replay = await primary.replayLog(
        peerDeviceId: peer.identity.deviceId,
      );
      expect(replay.any((w) => w['aggregate_type'] == 'encounter'), false);
      final patientWire = replay.firstWhere(
        (w) => w['aggregate_type'] == 'patient',
      );
      final payload = patientWire['payload'] as Map<String, Object?>;
      expect(payload['allergies'], '');
      expect(payload['history'], '');

      await deliver(replay, markSent: false);
      expect(peer.patientById(patient.id)!.allergies, '');
      expect(peer.database.query('SELECT * FROM encounters'), isEmpty);
    },
  );

  test(
    'overlapping bookings stay pending and queue an owner-resolvable conflict',
    () async {
      final patient = primary.addPatient(name: 'مريض الحجز', sex: 'male');
      await deliver(await outgoing(type: 'patient'));

      // Partition: both devices accept the same slot before they can see each other.
      peer.addAppointment(
        patientId: patient.id,
        doctorId: 'owner',
        chair: 'كرسي 1',
        start: DateTime.utc(2026, 11, 7, 10),
        end: DateTime.utc(2026, 11, 7, 11),
      );
      final mine = primary.addAppointment(
        patientId: patient.id,
        doctorId: 'owner',
        chair: 'كرسي 1',
        start: DateTime.utc(2026, 11, 7, 10, 30),
        end: DateTime.utc(2026, 11, 7, 11, 30),
      );
      final results = await deliver(await outgoing(type: 'appointment'));
      expect(results.single.outcome, SyncOutcome.conflict);
      expect(results.single.reason, 'booking_overlap');
      expect(
        peer.database.query(
          'SELECT commit_state FROM appointments WHERE id=?',
          [mine.id],
        ).first['commit_state'],
        'pending',
      );

      final conflicts = peer.syncConflicts();
      expect(conflicts.length, 1);
      expect(conflicts.single.conflictType, 'booking_overlap');
      expect(peer.conflictDetail(conflicts.single.id), isNotNull);
      peer.resolveConflict(
        conflicts.single.id,
        keepLocal: false,
        note: 'اعتماد حجز المنسق',
      );
      expect(peer.syncConflicts(), isEmpty);
      expect(
        peer.database.query(
          'SELECT commit_state FROM appointments WHERE id=?',
          [mine.id],
        ).first['commit_state'],
        'committed',
      );
      expect(peer.verifyAuditChain(), isNull);
    },
  );

  test(
    'concurrent collections beyond the invoice total stay pending',
    () async {
      final patient = primary.addPatient(name: 'مريض الدفع', sex: 'male');
      final invoice = primary.createInvoice(
        patientId: patient.id,
        lines: const [
          InvoiceLineInput(
            description: 'معالجة عصب',
            quantity: 1,
            unitMinor: 10000,
          ),
        ],
      );
      primary.collectPayment(
        invoiceId: invoice.id,
        amountMinor: 8000,
        method: 'cash',
        idempotencyKey: 'a-pay',
      );
      await deliver(await outgoing(type: 'patient'));
      await deliver(await outgoing(type: 'invoice'));
      expect(peer.invoiceById(invoice.id)!.remainingMinor, 10000);

      peer.collectPayment(
        invoiceId: invoice.id,
        amountMinor: 8000,
        method: 'cash',
        idempotencyKey: 'b-pay',
      );
      final results = await deliver(await outgoing(type: 'payment'));
      expect(results.single.outcome, SyncOutcome.conflict);
      expect(results.single.reason, 'payment_overrun');
      expect(peer.syncConflicts().single.conflictType, 'payment_overrun');
      final pending = peer.database
          .query(
            "SELECT commit_state FROM payments WHERE idempotency_key='a-pay'",
          )
          .first['commit_state'];
      expect(pending, 'pending');
    },
  );

  test('signed payment with billing create but no collect is rejected', () async {
    final patient = primary.addPatient(name: 'مريض قبض شبكة وهمي', sex: 'male');
    final invoice = primary.createInvoice(
      patientId: patient.id,
      lines: const [InvoiceLineInput(description: 'فحص', quantity: 1, unitMinor: 1000)],
    );
    final receptionist = await primary.createUser(
      name: 'استقبال شبكة', role: 'receptionist', password: TestEnv.password,
    );
    await deliver(await outgoing(type: 'patient'));
    await deliver(await outgoing(type: 'invoice'));
    await deliver(await outgoing(type: 'user'));
    primary.collectPayment(
      invoiceId: invoice.id, amountMinor: 100, method: 'cash', idempotencyKey: 'net-collect',
    );
    final wire = (await outgoing(type: 'payment')).single;
    final forged = await resigned(wire, {'actor_user_id': receptionist.id});
    final result = await peer.receiveEnvelope(
      forged, transportDeviceId: primary.identity.deviceId,
    );
    expect(result.outcome, SyncOutcome.rejected);
    expect(result.reason, 'actor_forbidden');
    expect(peer.database.query('SELECT id FROM payments'), isEmpty);
  });

  test('financial sync uses the local permissions for services and expenses', () async {
    final doctor = await primary.createUser(
      name: 'طبيب مالي وهمي', role: 'doctor', password: TestEnv.password,
    );
    final receptionist = await primary.createUser(
      name: 'استقبال مالي وهمي', role: 'receptionist', password: TestEnv.password,
    );
    await deliver(await outgoing(type: 'user'));
    expect(peer.can('billing', 'create', userId: doctor.id), isTrue);
    expect(peer.can('billing', 'edit', userId: doctor.id), isFalse);
    expect(peer.can('profits', 'edit', userId: receptionist.id), isFalse);

    primary.addService(code: 'SYN-01', name: 'خدمة اختبارية', priceMinor: 100);
    final service = (await outgoing(type: 'service')).single;
    final forgedService = await resigned(service, {'actor_user_id': doctor.id});
    final serviceResult = await peer.receiveEnvelope(
      forgedService, transportDeviceId: primary.identity.deviceId,
    );
    expect(serviceResult.reason, 'actor_forbidden');

    primary.addExpense(category: 'اختبار', amountMinor: 100);
    final expense = (await outgoing(type: 'expense')).single;
    final forgedExpense = await resigned(expense, {'actor_user_id': receptionist.id});
    final expenseResult = await peer.receiveEnvelope(
      forgedExpense, transportDeviceId: primary.identity.deviceId,
    );
    expect(expenseResult.reason, 'actor_forbidden');
    expect(peer.database.query('SELECT id FROM expenses'), isEmpty);
  });

  test('expense cancellation replicates without rewriting its historical amount', () async {
    final expense = primary.addExpense(category: 'اختبار', amountMinor: 2300);
    await deliver(await outgoing(type: 'expense'));
    primary.deleteExpense(expense.id, reason: 'إدخال مكرر');
    final cancellation = (await outgoing(type: 'expense')).single;
    final forgedAmount = await resigned(cancellation, {
      'op_id': 'forged-expense-amount',
      'payload': {
        ...cancellation['payload'] as Map<String, Object?>,
        'amount_minor': 0,
      },
    });
    final amountResult = await peer.receiveEnvelope(
      forgedAmount, transportDeviceId: primary.identity.deviceId,
    );
    expect(amountResult.reason, 'expense_immutable');
    final legacyDelete = await resigned(cancellation, {
      'op_id': 'forged-expense-delete',
      'action': 'delete',
      'payload': {'id': expense.id},
    });
    final deleteResult = await peer.receiveEnvelope(
      legacyDelete, transportDeviceId: primary.identity.deviceId,
    );
    expect(deleteResult.reason, 'expense_immutable');
    expect((await deliver([cancellation])).single.outcome, SyncOutcome.applied);
    expect(peer.expenses(), isEmpty);
    final saved = peer.database.query(
      'SELECT amount_minor,void_reason FROM expenses WHERE id=?', [expense.id],
    ).single;
    expect(saved['amount_minor'], 2300);
    expect(saved['void_reason'], 'إدخال مكرر');
  });

  test('cash shift sync preserves the opening amount and closes only once', () async {
    final shift = primary.openShift(openingMinor: 1000);
    final opening = (await outgoing(type: 'cash_shift')).single;
    final forgedOpener = await resigned(opening, {
      'op_id': 'forged-shift-opener',
      'payload': {...opening['payload'] as Map<String, Object?>, 'opened_by': 'other-user'},
    });
    final openerResult = await peer.receiveEnvelope(
      forgedOpener, transportDeviceId: primary.identity.deviceId,
    );
    expect(openerResult.reason, 'shift_open');
    expect((await deliver([opening])).single.outcome, SyncOutcome.applied);

    primary.closeShift(countedMinor: 1000);
    final closing = (await outgoing(type: 'cash_shift')).single;
    final forgedBalance = await resigned(closing, {
      'op_id': 'forged-shift-opening-balance',
      'payload': {...closing['payload'] as Map<String, Object?>, 'opening_minor': 0},
    });
    final balanceResult = await peer.receiveEnvelope(
      forgedBalance, transportDeviceId: primary.identity.deviceId,
    );
    expect(balanceResult.reason, 'shift_close');
    expect((await deliver([closing])).single.outcome, SyncOutcome.applied);
    final saved = peer.database.query(
      'SELECT opening_minor,status FROM cash_shifts WHERE id=?', [shift.id],
    ).single;
    expect(saved['opening_minor'], 1000);
    expect(saved['status'], 'closed');
    final repeated = await resigned(closing, {'op_id': 'forged-second-shift-close'});
    final repeatedResult = await peer.receiveEnvelope(
      repeated, transportDeviceId: primary.identity.deviceId,
    );
    expect(repeatedResult.reason, 'shift_state');
  });

  test('prescription sync obeys prescription permission despite encounter grant', () async {
    final patient = primary.addPatient(name: 'مريض وصفة اختبار وهمي', sex: 'male');
    final doctor = await primary.createUser(
      name: 'طبيب وصفة', role: 'doctor', password: TestEnv.password,
    );
    await deliver(await outgoing(type: 'patient'));
    await deliver(await outgoing(type: 'user'));
    primary.overridePermission(doctor.id, 'prescriptions', 'create', false);
    await deliver(await outgoing(type: 'permission_policy'));
    expect(peer.can('encounters', 'create', userId: doctor.id), isTrue);
    expect(peer.can('prescriptions', 'create', userId: doctor.id), isFalse);
    primary.addPrescription(patientId: patient.id, items: const [
      {'medication': 'دواء اختباري'},
    ]);
    final wire = (await outgoing(type: 'prescription')).single;
    final forged = await resigned(wire, {'actor_user_id': doctor.id});
    final result = await peer.receiveEnvelope(
      forged, transportDeviceId: primary.identity.deviceId,
    );
    expect(result.outcome, SyncOutcome.rejected);
    expect(result.reason, 'actor_forbidden');
    expect(peer.database.query('SELECT id FROM prescriptions'), isEmpty);
  });

  test('dental finding sync requires the same edit grant as local creation', () async {
    final patient = primary.addPatient(name: 'مريض سن وهمي', sex: 'male');
    final doctor = await primary.createUser(
      name: 'طبيب سن', role: 'doctor', password: TestEnv.password,
    );
    await deliver(await outgoing(type: 'patient'));
    await deliver(await outgoing(type: 'user'));
    primary.overridePermission(doctor.id, 'dental', 'edit', false);
    await deliver(await outgoing(type: 'permission_policy'));
    expect(peer.can('dental', 'create', userId: doctor.id), isTrue);
    expect(peer.can('dental', 'edit', userId: doctor.id), isFalse);
    primary.addFinding(
      patientId: patient.id, tooth: 11, surface: 'M', condition: 'caries',
    );
    final wire = (await outgoing(type: 'dental_finding')).single;
    final forged = await resigned(wire, {'actor_user_id': doctor.id});
    final result = await peer.receiveEnvelope(
      forged, transportDeviceId: primary.identity.deviceId,
    );
    expect(result.outcome, SyncOutcome.rejected);
    expect(result.reason, 'actor_forbidden');
    expect(peer.database.query('SELECT id FROM dental_findings'), isEmpty);
  });

  test('dental finding correction preserves the original and its reason', () async {
    final patient = primary.addPatient(name: 'مريض كشف وهمي', sex: 'male');
    await deliver(await outgoing(type: 'patient'));
    primary.addFinding(
      patientId: patient.id, tooth: 16, surface: 'M', condition: 'caries',
    );
    final findingId = primary.findings(patient.id).single.id;
    await deliver(await outgoing(type: 'dental_finding'));

    primary.deleteFinding(findingId, reason: 'تصحيح موثق');
    final correction = (await outgoing(type: 'dental_finding')).single;
    final changedClinicalText = await resigned(correction, {
      'op_id': 'forged-finding-correction',
      'payload': {
        ...correction['payload'] as Map<String, Object?>,
        'condition': 'healthy',
      },
    });
    final forgedResult = await peer.receiveEnvelope(
      changedClinicalText, transportDeviceId: primary.identity.deviceId,
    );
    expect(forgedResult.reason, 'finding_immutable');
    final missingReason = await resigned(correction, {
      'op_id': 'forged-finding-no-reason',
      'payload': {'id': findingId, 'status': 'deleted'},
    });
    final noReasonResult = await peer.receiveEnvelope(
      missingReason, transportDeviceId: primary.identity.deviceId,
    );
    expect(noReasonResult.reason, 'finding_immutable');

    expect((await deliver([correction])).single.outcome, SyncOutcome.applied);
    expect(peer.findings(patient.id), isEmpty);
    final original = peer.database.query(
      'SELECT condition,status FROM dental_findings WHERE id=?', [findingId],
    ).single;
    expect(original['condition'], 'caries');
    expect(original['status'], 'deleted');
    final logged = peer.database.query(
      'SELECT envelope FROM sync_log WHERE op_id=?', [correction['op_id']],
    ).single['envelope'] as String;
    expect(logged, contains('تصحيح موثق'));
  });

  test('clinical child records reject rewritten history and accept supported stops', () async {
    final patient = primary.addPatient(name: 'مريض تاريخ وهمي', sex: 'female');
    await deliver(await outgoing(type: 'patient'));
    primary.addAllergy(patient.id, 'بنسلين');
    primary.addCondition(patient.id, 'ربو');
    primary.addMedication(patient.id, 'دواء اختباري');
    for (final type in ['patient_allergy', 'patient_condition', 'patient_medication']) {
      final insert = (await outgoing(type: type)).single;
      final forgedAuthor = await resigned(insert, {
        'op_id': 'forged-$type-author',
        'payload': {...insert['payload'] as Map<String, Object?>, 'recorded_by': 'other-user'},
      });
      final authorResult = await peer.receiveEnvelope(
        forgedAuthor, transportDeviceId: primary.identity.deviceId,
      );
      expect(authorResult.reason, 'clinical_record_insert');
      expect((await deliver([insert])).single.outcome, SyncOutcome.applied);

      final historicalField = switch (type) {
        'patient_allergy' => 'substance',
        'patient_condition' => 'name',
        _ => 'drug',
      };
      final forgedUpdate = await resigned(insert, {
        'op_id': 'forged-$type-update',
        'action': 'update',
        'payload': {'id': insert['aggregate_id'], historicalField: 'نص متلاعب به'},
      });
      final updateResult = await peer.receiveEnvelope(
        forgedUpdate, transportDeviceId: primary.identity.deviceId,
      );
      expect(updateResult.reason, 'clinical_record_immutable');
    }

    final allergyId = primary.allergiesFor(patient.id).single['id'] as String;
    primary.removeAllergy(allergyId);
    expect((await deliver(await outgoing(type: 'patient_allergy'))).single.outcome,
        SyncOutcome.applied);
    expect(peer.allergiesFor(patient.id), isEmpty);

    final medicationId = primary.medicationsFor(patient.id).single['id'] as String;
    primary.stopMedication(medicationId);
    expect((await deliver(await outgoing(type: 'patient_medication'))).single.outcome,
        SyncOutcome.applied);
    expect(peer.medicationsFor(patient.id), isEmpty);
    expect(peer.conditionsFor(patient.id).single['name'], 'ربو');
  });

  test('patient history sync preserves record author and patient identity', () async {
    final patient = primary.addPatient(name: 'مريض تاريخ سريري وهمي', sex: 'male');
    final other = primary.addPatient(name: 'مريض آخر وهمي', sex: 'female');
    await deliver(await outgoing(type: 'patient'));
    primary.saveHistory(patient.id, riskNote: 'تنبيه سريري تجريبي');
    final wire = (await outgoing(type: 'patient_history')).single;
    final forgedAuthor = await resigned(wire, {
      'op_id': 'forged-history-author',
      'payload': {...wire['payload'] as Map<String, Object?>, 'recorded_by': 'other-user'},
    });
    final authorResult = await peer.receiveEnvelope(
      forgedAuthor, transportDeviceId: primary.identity.deviceId,
    );
    expect(authorResult.reason, 'history_identity');
    expect(peer.database.query('SELECT id FROM patient_history'), isEmpty);
    expect((await deliver([wire])).single.outcome, SyncOutcome.applied);
    final forgedPatient = await resigned(wire, {
      'op_id': 'forged-history-patient',
      'payload': {...wire['payload'] as Map<String, Object?>, 'patient_id': other.id},
    });
    final patientResult = await peer.receiveEnvelope(
      forgedPatient, transportDeviceId: primary.identity.deviceId,
    );
    expect(patientResult.reason, 'history_patient');
    expect(peer.historyFor(patient.id)['risk_note'], 'تنبيه سريري تجريبي');
    expect(peer.historyRecordsFor(other.id), isEmpty);
  });

  test('signed dental procedure cannot attribute another doctor or a negative price', () async {
    final patient = primary.addPatient(name: 'مريض إجراء وهمي', sex: 'male');
    await deliver(await outgoing(type: 'patient'));
    primary.addProcedure(
      patientId: patient.id, tooth: 16, surface: 'whole',
      procedureName: 'تاج', priceMinor: 12000,
    );
    final wire = (await outgoing(type: 'dental_procedure')).single;
    for (final change in [
      {'doctor_id': 'another-doctor'},
      {'price_minor': -1},
    ]) {
      final forged = await resigned(wire, {
        'op_id': 'forged-procedure-${change.keys.single}',
        'payload': {...wire['payload'] as Map<String, Object?>, ...change},
      });
      final result = await peer.receiveEnvelope(
        forged, transportDeviceId: primary.identity.deviceId,
      );
      expect(result.reason, 'procedure_insert');
    }
    expect(peer.database.query('SELECT id FROM dental_procedures'), isEmpty);
    expect((await deliver([wire])).single.outcome, SyncOutcome.applied);
  });

  test('signed prescription action cannot rewrite clinical text', () async {
    final patient = primary.addPatient(name: 'مريض توقيع وهمي', sex: 'male');
    await deliver(await outgoing(type: 'patient'));
    primary.addPrescription(patientId: patient.id, items: const [
      {'medication': 'دواء اختباري'},
    ]);
    final wire = (await outgoing(type: 'prescription')).single;
    await deliver([wire]);
    final altered = await resigned(wire, {
      'op_id': 'forged-prescription-sign',
      'action': 'sign',
      'payload': {'id': wire['aggregate_id'], 'status': 'signed', 'signed_at': primary.now, 'notes': 'نص مزور'},
    });
    final result = await peer.receiveEnvelope(
      altered, transportDeviceId: primary.identity.deviceId,
    );
    expect(result.outcome, SyncOutcome.rejected);
    expect(result.reason, 'prescription_action');
    expect(peer.database.query('SELECT notes FROM prescriptions WHERE id=?', [wire['aggregate_id']]).single['notes'], '');
  });

  test('completed dental treatment replicates its invoice line link', () async {
    final patient = primary.addPatient(name: 'مريض فاتورة سن وهمي', sex: 'male');
    final id = primary.recordDentalTreatment(
      patientId: patient.id, tooth: 16, surface: 'whole',
      procedureName: 'تاج', priceMinor: 18000, invoiceRequested: true,
    );
    final results = await deliver(await outgoing());
    expect(results.every((r) => r.ok), isTrue);
    final link = peer.database.query('SELECT invoice_line_id FROM dental_procedures WHERE id=?', [id]).single['invoice_line_id'];
    expect(link, isNot(''));
    final line = peer.database.query('SELECT invoice_id FROM invoice_lines WHERE id=?', [link]);
    expect(line, hasLength(1));
    expect(peer.invoices(patientId: patient.id).single.id, line.single['invoice_id']);
  });

  test('signed sync cannot rewrite historical invoice or procedure amounts', () async {
    final patient = primary.addPatient(name: 'مريض مبلغ تاريخي وهمي', sex: 'male');
    final procedureId = primary.recordDentalTreatment(
      patientId: patient.id, tooth: 16, surface: 'whole',
      procedureName: 'تاج', priceMinor: 18000, invoiceRequested: true,
    );
    final wires = await outgoing();
    expect((await deliver(wires)).every((r) => r.ok), isTrue);
    final invoice = peer.invoices(patientId: patient.id).single;
    final invoiceWire = wires.singleWhere((w) => w['aggregate_type'] == 'invoice');
    final alteredInvoice = await resigned(invoiceWire, {
      'op_id': 'forged-invoice-amount', 'action': 'update',
      'payload': {'id': invoice.id, 'status': 'void', 'total_minor': 1},
    });
    final invoiceResult = await peer.receiveEnvelope(alteredInvoice,
      transportDeviceId: primary.identity.deviceId);
    expect(invoiceResult.reason, 'invoice_immutable');
    expect(peer.invoiceById(invoice.id)!.totalMinor, 18000);

    final procedureWire = wires.firstWhere((w) => w['aggregate_type'] == 'dental_procedure');
    final alteredProcedure = await resigned(procedureWire, {
      'op_id': 'forged-procedure-amount', 'action': 'update',
      'payload': {'id': procedureId, 'price_minor': 1},
    });
    final procedureResult = await peer.receiveEnvelope(alteredProcedure,
      transportDeviceId: primary.identity.deviceId);
    expect(procedureResult.reason, 'procedure_immutable');
    expect(peer.procedures(patient.id).single.priceMinor, 18000);
  });

  test('signed payment update cannot rewrite amount but reasoned void replicates', () async {
    final patient = primary.addPatient(name: 'مريض دفعة وهمي', sex: 'male');
    final invoice = primary.createInvoice(patientId: patient.id,
      lines: const [InvoiceLineInput(description: 'فحص', quantity: 1, unitMinor: 1000)]);
    final payment = primary.collectPayment(invoiceId: invoice.id, amountMinor: 400,
      method: 'cash', idempotencyKey: 'historical-payment');
    await deliver(await outgoing(type: 'patient'));
    await deliver(await outgoing(type: 'invoice'));
    await deliver(await outgoing(type: 'payment'));
    primary.voidPayment(payment.id, 'إيصال مكرر');
    final wire = (await outgoing(type: 'payment')).single;
    final forged = await resigned(wire, {
      'op_id': 'forged-payment-amount',
      'payload': {...(wire['payload'] as Map<String, Object?>), 'amount_minor': 1},
    });
    final denied = await peer.receiveEnvelope(forged,
      transportDeviceId: primary.identity.deviceId);
    expect(denied.reason, 'payment_immutable');
    expect(peer.database.query('SELECT amount_minor FROM payments WHERE id=?', [payment.id]).single['amount_minor'], 400);
    final applied = await peer.receiveEnvelope(wire,
      transportDeviceId: primary.identity.deviceId);
    expect(applied.ok, isTrue);
    expect(peer.database.query('SELECT status,amount_minor FROM payments WHERE id=?', [payment.id]).single,
      containsPair('status', 'void'));
    expect(peer.database.query('SELECT amount_minor FROM payments WHERE id=?', [payment.id]).single['amount_minor'], 400);
  });

  test('patient sync denies clinical edits by a patient-only user', () async {
    final patient = primary.addPatient(
      name: 'مريض خصوصية وهمي', sex: 'male', allergies: 'حساسية أصلية',
    );
    final receptionist = await primary.createUser(
      name: 'استقبال خصوصية', role: 'receptionist', password: TestEnv.password,
    );
    await deliver(await outgoing(type: 'patient'));
    await deliver(await outgoing(type: 'user'));
    primary.updatePatient(patient.id, {'name': 'اسم معدّل'});
    final wire = (await outgoing(type: 'patient')).single;
    final forged = await resigned(wire, {
      'op_id': 'forged-patient-clinical',
      'actor_user_id': receptionist.id,
      'payload': {...(wire['payload'] as Map<String, Object?>), 'allergies': 'تغيير غير مخوّل'},
    });
    final denied = await peer.receiveEnvelope(forged,
      transportDeviceId: primary.identity.deviceId);
    expect(denied.reason, 'patient_clinical_forbidden');
    expect(peer.patientById(patient.id)!.allergies, 'حساسية أصلية');

    await primary.login(receptionist.id, TestEnv.password);
    primary.updatePatient(patient.id, {'phone': '0900000000'});
    final receptionistWire = (await outgoing(type: 'patient')).last;
    expect((receptionistWire['payload'] as Map<String, Object?>).containsKey('allergies'), isFalse);
    final applied = await peer.receiveEnvelope(receptionistWire,
      transportDeviceId: primary.identity.deviceId);
    expect(applied.ok, isTrue);
    expect(peer.patientById(patient.id)!.allergies, 'حساسية أصلية');

    await primary.login('owner', TestEnv.password);
    primary.updatePatient(patient.id, {'allergies': 'تعديل طبي'});
    peer.database.execute('UPDATE devices SET clinical_access=0 WHERE id=?', [primary.identity.deviceId]);
    final clinicalWire = (await outgoing(type: 'patient')).last;
    final deviceDenied = await peer.receiveEnvelope(clinicalWire,
      transportDeviceId: primary.identity.deviceId);
    expect(deviceDenied.reason, 'patient_clinical_forbidden');
    expect(peer.patientById(patient.id)!.allergies, 'حساسية أصلية');
  });

  test('signed encounter and amendment require sign permission and actor identity', () async {
    final patient = primary.addPatient(name: 'مريض زيارة وهمي', sex: 'female');
    final doctor = await primary.createUser(
      name: 'طبيب توقيع', role: 'doctor', password: TestEnv.password,
    );
    final encounter = primary.addEncounter(patientId: patient.id,
      complaint: 'عرض وهمي', notes: 'ملاحظة فحص وهمية');
    await deliver(await outgoing(type: 'patient'));
    await deliver(await outgoing(type: 'user'));
    await deliver(await outgoing(type: 'encounter'));
    primary.overridePermission(doctor.id, 'encounters', 'sign', false);
    await deliver(await outgoing(type: 'permission_policy'));
    expect(peer.can('encounters', 'edit', userId: doctor.id), isTrue);
    expect(peer.can('encounters', 'sign', userId: doctor.id), isFalse);

    primary.signEncounter(encounter.id);
    final signWire = (await outgoing(type: 'encounter')).single;
    final forgedSign = await resigned(signWire, {
      'op_id': 'forged-encounter-sign', 'actor_user_id': doctor.id,
      'payload': {...(signWire['payload'] as Map<String, Object?>), 'signed_by': doctor.id},
    });
    final deniedSign = await peer.receiveEnvelope(forgedSign,
      transportDeviceId: primary.identity.deviceId);
    expect(deniedSign.reason, 'actor_forbidden');
    expect((await peer.receiveEnvelope(signWire,
      transportDeviceId: primary.identity.deviceId)).ok, isTrue);
    final forgedEdit = await resigned(signWire, {
      'op_id': 'forged-signed-encounter-edit', 'action': 'update',
      'actor_user_id': doctor.id,
      'payload': {'id': encounter.id, 'notes': 'تغيير بعد الاعتماد'},
    });
    final deniedEdit = await peer.receiveEnvelope(forgedEdit,
      transportDeviceId: primary.identity.deviceId);
    expect(deniedEdit.reason, 'encounter_immutable');

    primary.amendEncounter(encounter.id, 'تصحيح موثق', 'ملاحظة مصححة');
    final amendmentWire = (await outgoing(type: 'encounter_amendment')).single;
    final forgedAmendment = await resigned(amendmentWire, {
      'op_id': 'forged-encounter-amendment', 'actor_user_id': doctor.id,
      'payload': {...(amendmentWire['payload'] as Map<String, Object?>), 'doctor_id': doctor.id},
    });
    final deniedAmendment = await peer.receiveEnvelope(forgedAmendment,
      transportDeviceId: primary.identity.deviceId);
    expect(deniedAmendment.reason, 'actor_forbidden');
    expect(peer.database.query('SELECT id FROM encounter_amendments'), isEmpty);
    expect((await peer.receiveEnvelope(amendmentWire,
      transportDeviceId: primary.identity.deviceId)).ok, isTrue);
  });

  test('signed clinical form sync cannot alter answers while signing or after sign', () async {
    final patient = primary.addPatient(name: 'مريض نموذج وهمي', sex: 'male');
    final form = primary.formDefinitionByCode('DENTAL-INTAKE')!;
    final response = primary.saveFormResponse(
      formId: form.id, patientId: patient.id,
      answers: {'bleeding_disorder': false},
    );
    await deliver(await outgoing(type: 'patient'));
    final inserted = await deliver(await outgoing(type: 'form_response'));
    expect(inserted.single.ok, isTrue);

    primary.updateFormResponse(responseId: response.id,
      answers: {'bleeding_disorder': true});
    final updateWire = (await outgoing(type: 'form_response')).single;
    final forgedUpdate = await resigned(updateWire, {
      'op_id': 'forged-form-update',
      'payload': {...(updateWire['payload'] as Map<String, Object?>), 'status': 'completed'},
    });
    expect((await peer.receiveEnvelope(forgedUpdate,
      transportDeviceId: primary.identity.deviceId)).reason, 'form_update_fields');
    expect((await peer.receiveEnvelope(updateWire,
      transportDeviceId: primary.identity.deviceId)).ok, isTrue);

    primary.signFormResponse(response.id);
    final signWire = (await outgoing(type: 'form_response')).last;
    final forgedSign = await resigned(signWire, {
      'op_id': 'forged-form-sign',
      'payload': {...(signWire['payload'] as Map<String, Object?>), 'answers_json': '{}'},
    });
    expect((await peer.receiveEnvelope(forgedSign,
      transportDeviceId: primary.identity.deviceId)).reason, 'form_sign_fields');
    expect((await peer.receiveEnvelope(signWire,
      transportDeviceId: primary.identity.deviceId)).ok, isTrue);
    expect(peer.formResponses(patientId: patient.id).single.answers['bleeding_disorder'], isTrue);

    final lateEdit = await resigned(updateWire, {'op_id': 'forged-form-late-edit'});
    expect((await peer.receiveEnvelope(lateEdit,
      transportDeviceId: primary.identity.deviceId)).reason, 'form_immutable');
  });

  test('two offline free-tier registrations preserve the excess as pending', () async {
    final sharedIds = <String>[];
    for (var index = 0; index < 24; index++) {
      sharedIds.add(primary.addPatient(name: 'مريض مشترك وهمي $index', sex: 'male').id);
    }
    final patientResults = await deliver(await outgoing(type: 'patient'));
    expect(patientResults.every((r) => r.ok), isTrue);
    final confirmations = await deliver(await outgoing(type: 'commit'));
    expect(confirmations.every((r) => r.ok), isTrue);
    expect(primary.totalPatientsCount, 24);
    expect(peer.totalPatientsCount, 24);

    final coordinatorPatient = primary.addPatient(name: 'مريض الجهاز الأول', sex: 'female');
    final offlinePatient = peer.addPatient(name: 'مريض الجهاز الثاني', sex: 'female');
    expect(primary.totalPatientsCount, 25);
    expect(peer.totalPatientsCount, 24);
    expect(peer.pendingPatientCount, 1);

    final results = await exchange(peer, primary, type: 'patient');
    final excess = results.singleWhere((r) => r.opId.isNotEmpty && r.reason == 'free_tier_limit');
    expect(excess.outcome, SyncOutcome.conflict);
    expect(primary.totalPatientsCount, 25);
    expect(primary.pendingPatientCount, 1);
    expect(primary.patientById(offlinePatient.id), isNotNull);
    expect(primary.patientById(coordinatorPatient.id), isNotNull);
    expect(primary.database.query('PRAGMA foreign_key_check'), isEmpty);

    final conflict = primary.syncConflicts().singleWhere((c) => c.conflictType == 'free_tier_limit');
    expect(() => primary.resolveConflict(conflict.id, keepLocal: true), throwsStateError);
    expect(primary.syncConflicts().any((c) => c.id == conflict.id), isTrue);
    primary.mergePatients(primaryId: sharedIds[0], duplicateId: sharedIds[1]);
    primary.resolveConflict(conflict.id, keepLocal: true, note: 'توفر مقعد بعد دمج المكرر');
    expect(primary.totalPatientsCount, 25);
    expect(primary.pendingPatientCount, 0);
    expect(primary.syncConflicts().any((c) => c.id == conflict.id), isFalse);
    expect(primary.database.query('SELECT registration_state FROM patients WHERE id=?', [offlinePatient.id]).single['registration_state'], 'committed');
  }, timeout: const Timeout(Duration(seconds: 120)));

  test('coordinator confirms an offline patient while a free slot remains', () async {
    final patient = peer.addPatient(name: 'مريض انتظار وهمي', sex: 'male');
    expect(peer.totalPatientsCount, 0);
    expect(peer.pendingPatientCount, 1);
    final results = await exchange(peer, primary, type: 'patient');
    expect(results.single.outcome, SyncOutcome.applied);
    expect(primary.totalPatientsCount, 1);
    expect(primary.patientById(patient.id), isNotNull);
    final confirmations = await exchange(primary, peer, type: 'commit');
    expect(confirmations.every((r) => r.ok), isTrue);
    expect(peer.totalPatientsCount, 1);
    expect(peer.pendingPatientCount, 0);
  });

  test(
    'a stale update queues a version conflict instead of overwriting',
    () async {
      final patient = primary.addPatient(
        name: 'مريض الإصدار',
        sex: 'male',
        phone: '0500000000',
      );
      await deliver(await outgoing(type: 'patient'));
      peer.updatePatient(patient.id, {'phone': '0511111111'});
      primary.updatePatient(patient.id, {'phone': '0522222222'});
      final results = await deliver(await outgoing(type: 'patient'));
      expect(results.single.outcome, SyncOutcome.conflict);
      expect(results.single.reason, 'version');
      expect(peer.patientById(patient.id)!.phone, '0511111111');
      expect(peer.syncConflicts().single.conflictType, 'stale_version');
    },
  );

  test('keeping the local side re-publishes it to the log', () async {
    final patient = primary.addPatient(
      name: 'مريض التعارض',
      sex: 'male',
      phone: '0500000000',
    );
    await deliver(await outgoing(type: 'patient'));
    peer.updatePatient(patient.id, {'phone': '0511111111'});
    primary.updatePatient(patient.id, {'phone': '0522222222'});
    await deliver(await outgoing(type: 'patient'));
    final conflict = peer.syncConflicts().single;
    final before = peer.pendingOperationCount;
    peer.resolveConflict(conflict.id, keepLocal: true, note: 'الاستقبال أدق');
    expect(peer.pendingOperationCount, before + 1);
    expect(peer.patientById(patient.id)!.phone, '0511111111');
    expect(peer.syncConflicts(), isEmpty);
  });

  test(
    'permission policy replicates with its version and is access checked',
    () async {
      final reception = await primary.createUser(
        name: 'موظف استقبال',
        role: 'receptionist',
        password: TestEnv.password,
      );
      await deliver(await outgoing(type: 'user'));
      expect(peer.userById(reception.id), isNotNull);
      expect(peer.can('profits', 'view', userId: reception.id), false);

      primary.overridePermission(reception.id, 'profits', 'view', true);
      final results = await deliver(await outgoing(type: 'permission_policy'));
      expect(results.single.outcome, SyncOutcome.applied);
      expect(peer.policyVersion, primary.policyVersion);
      expect(peer.can('profits', 'view', userId: reception.id), true);

      final replay = await outgoing(type: 'permission_policy');
      expect(replay, isEmpty);
    },
  );

  test(
    'the commit log replays in order and advances the peer cursor',
    () async {
      primary.addPatient(name: 'مريض أول', sex: 'male');
      primary.addPatient(name: 'مريض ثانٍ', sex: 'female');
      await primary.sealPendingOperations();
      final head = primary.logHeadSequence;
      expect(head, greaterThanOrEqualTo(2));
      final replay = await primary.replayLog(
        peerDeviceId: peer.identity.deviceId,
      );
      expect(replay.length, head);
      await deliver(replay, markSent: false);
      primary.acknowledgePeer(peer.identity.deviceId, head);
      expect(primary.peerAckSequence(peer.identity.deviceId), head);
      expect(
        await primary.replayLog(peerDeviceId: peer.identity.deviceId),
        isEmpty,
      );
      expect(peer.count('patients'), 2);
    },
  );

  test('commit-log replay clamps an invalid negative batch limit', () async {
    for (var i = 0; i < 205; i++) {
      primary.enqueueOperation(
        entity: 'patient',
        entityId: 'batch-$i',
        action: 'update',
        payload: {'id': 'batch-$i', 'version': 1},
      );
    }
    final replay = await primary.replayLog(
      peerDeviceId: peer.identity.deviceId,
      limit: -1,
    );
    expect(replay, hasLength(1));
  });

  test(
    'an acknowledgement outside the local commit-log range is rejected',
    () async {
      primary.addPatient(name: 'مريض ACK', sex: 'male');
      await primary.sealPendingOperations();
      final head = primary.logHeadSequence;
      expect(head, greaterThan(0));
      expect(
        () => primary.acknowledgePeer(peer.identity.deviceId, head + 1),
        throwsStateError,
      );
      expect(
        () => primary.acknowledgePeer(peer.identity.deviceId, -1),
        throwsStateError,
      );
      expect(primary.peerAckSequence(peer.identity.deviceId), 0);
      expect(
        primary.database.query(
          "SELECT * FROM sync_events WHERE device_id=? AND detail LIKE 'rejected ack%'",
          [peer.identity.deviceId],
        ),
        hasLength(2),
      );
    },
  );

  test(
    'a non-coordinator keeps bookings pending until the coordinator confirms',
    () async {
      final patient = primary.addPatient(name: 'مريض الاعتماد', sex: 'male');
      await deliver(await outgoing(type: 'patient'));

      final booking = peer.addAppointment(
        patientId: patient.id,
        doctorId: 'owner',
        chair: 'كرسي 1',
        start: DateTime.utc(2026, 11, 8, 9),
        end: DateTime.utc(2026, 11, 8, 10),
      );
      expect(peer.isCommitAuthority, false);
      expect(
        peer.database.query(
          'SELECT commit_state FROM appointments WHERE id=?',
          [booking.id],
        ).first['commit_state'],
        'pending',
      );

      final applied = await exchange(peer, primary, type: 'appointment');
      expect(applied.single.outcome, SyncOutcome.applied);
      expect(primary.isCommitAuthority, true);
      expect(
        primary.database.query(
          'SELECT commit_state FROM appointments WHERE id=?',
          [booking.id],
        ).first['commit_state'],
        'committed',
      );

      final confirmations = await exchange(primary, peer, type: 'commit');
      expect(confirmations.every((result) => result.ok), isTrue);
      expect(
        peer.database.query(
          'SELECT commit_state FROM appointments WHERE id=?',
          [booking.id],
        ).first['commit_state'],
        'committed',
      );
      expect(peer.verifyAuditChain(), isNull);
    },
  );

  test('a commit confirmation from a non-coordinator is refused', () async {
    final patient = primary.addPatient(name: 'مريض التأكيد', sex: 'male');
    await deliver(await outgoing(type: 'patient'));
    final booking = peer.addAppointment(
      patientId: patient.id,
      doctorId: 'owner',
      chair: 'كرسي 2',
      start: DateTime.utc(2026, 11, 8, 12),
      end: DateTime.utc(2026, 11, 8, 13),
    );
    await exchange(peer, primary, type: 'appointment');
    final confirmation = (await outgoing(type: 'commit')).singleWhere(
      (wire) => (wire['payload'] as Map<String, Object?>)['entity'] == 'appointment',
    );
    final forged = await resigned(confirmation, {
      'origin_device_id': peer.identity.deviceId,
    }, signer: peer);
    final result = await peer.receiveEnvelope(
      forged,
      transportDeviceId: peer.identity.deviceId,
    );
    expect(result.outcome, SyncOutcome.rejected);
    expect(result.reason, 'authority');
    expect(
      peer.database.query('SELECT commit_state FROM appointments WHERE id=?', [
        booking.id,
      ]).first['commit_state'],
      'pending',
    );
  });

  test(
    'an owner-signed election fences the previous coordinator epoch',
    () async {
      primary.setCoordinator(peer.identity.deviceId);
      expect(primary.coordinatorEpoch, 2);
      final elections = await exchange(primary, peer, type: 'coordinator');
      expect(elections.single.outcome, SyncOutcome.applied);
      expect(peer.coordinatorDeviceId, peer.identity.deviceId);
      expect(peer.coordinatorEpoch, 2);
      expect(peer.isCommitAuthority, true);

      primary.addPatient(name: 'مريض الحقبة', sex: 'male');
      final wire = (await outgoing(type: 'patient')).single;
      final stale = await resigned(wire, {'coordinator_epoch': 1});
      final result = await peer.receiveEnvelope(
        stale,
        transportDeviceId: primary.identity.deviceId,
      );
      expect(result.outcome, SyncOutcome.rejected);
      expect(result.reason, 'epoch');
      expect(peer.count('patients'), 0);
    },
  );

  test('an election without an owner signature is refused', () async {
    primary.setCoordinator(peer.identity.deviceId);
    final wire = (await outgoing(type: 'coordinator')).single;
    final forged = await resigned(wire, {'actor_user_id': 'ghost'});
    final result = await peer.receiveEnvelope(
      forged,
      transportDeviceId: primary.identity.deviceId,
    );
    expect(result.outcome, SyncOutcome.rejected);
    expect(result.reason, 'policy_forbidden');
    expect(peer.coordinatorDeviceId, primary.identity.deviceId);
    expect(peer.coordinatorEpoch, 1);
  });

  test('trusted device cannot sign a clinical event for a receptionist', () async {
    final receptionist = await primary.createUser(
      name: 'استقبال تجريبي', role: 'receptionist', password: TestEnv.password,
    );
    await deliver(await outgoing(type: 'user'));
    primary.addPatient(name: 'مريض مزامنة وهمي', sex: 'male');
    final patientWire = (await outgoing(type: 'patient')).single;
    final clinicalWire = await resigned(patientWire, {
      'aggregate_type': 'encounter',
      'aggregate_id': 'forged-encounter',
      'actor_user_id': receptionist.id,
      'payload': <String, Object?>{'patient_id': 'forged-patient'},
    });
    final result = await peer.receiveEnvelope(
      clinicalWire, transportDeviceId: primary.identity.deviceId,
    );
    expect(result.outcome, SyncOutcome.rejected);
    expect(result.reason, 'actor_forbidden');
    expect(peer.count('encounters'), 0);
  });

  test('data events signed for a different permission policy are rejected', () async {
    primary.addPatient(name: 'مريض سياسة وهمي', sex: 'male');
    final wire = (await outgoing(type: 'patient')).single;
    final stale = await resigned(wire, {'policy_version': 999});
    final result = await peer.receiveEnvelope(
      stale, transportDeviceId: primary.identity.deviceId,
    );
    expect(result.outcome, SyncOutcome.rejected);
    expect(result.reason, 'policy_version');
  });

  test('patient merge relocates synced and late clinical rows without deleting identity', () async {
    final main = primary.addPatient(name: 'مريض أساسي وهمي', sex: 'male');
    final duplicate = primary.addPatient(name: 'مريض مكرر وهمي', sex: 'male');
    final patientWires = await outgoing(type: 'patient');
    final oldDuplicate = patientWires.singleWhere((w) => w['aggregate_id'] == duplicate.id);
    await deliver(patientWires);
    final invoice = primary.createInvoice(patientId: duplicate.id,
      lines: const [InvoiceLineInput(description: 'إجراء وهمي', quantity: 1, unitMinor: 5000)]);
    await deliver(await outgoing(type: 'invoice'));
    primary.addAllergy(duplicate.id, 'مادة أ');
    await deliver(await outgoing(type: 'patient_allergy'));
    primary.addAllergy(duplicate.id, 'مادة ب');
    final lateAllergy = (await outgoing(type: 'patient_allergy')).single;

    primary.mergePatients(primaryId: main.id, duplicateId: duplicate.id);
    final mergeWire = (await outgoing(type: 'patient_merge')).single;
    final applied = await peer.receiveEnvelope(mergeWire,
      transportDeviceId: primary.identity.deviceId);
    expect(applied.outcome, SyncOutcome.applied);
    expect(peer.database.query('SELECT patient_id FROM patient_allergies').single['patient_id'], main.id);
    expect(peer.database.query('SELECT merged_into FROM patients WHERE id=?', [duplicate.id]).single['merged_into'], main.id);
    expect(peer.database.query('PRAGMA foreign_key_check'), isEmpty);
    expect(peer.invoiceById(invoice.id)!.patientId, main.id);

    final late = await peer.receiveEnvelope(lateAllergy,
      transportDeviceId: primary.identity.deviceId);
    expect(late.outcome, SyncOutcome.applied);
    expect(peer.database.query('SELECT COUNT(*) AS c FROM patient_allergies WHERE patient_id=?', [main.id]).single['c'], 2);
    expect((await peer.receiveEnvelope(mergeWire,
      transportDeviceId: primary.identity.deviceId)).outcome, SyncOutcome.duplicate);
    final stalePatient = await resigned(oldDuplicate, {
      'op_id': 'stale-duplicate-reactivation',
      'aggregate_id': duplicate.id,
      'action': 'update',
      'payload': <String, Object?>{'active': 1},
    });
    expect((await peer.receiveEnvelope(stalePatient,
      transportDeviceId: primary.identity.deviceId)).reason, 'merged_patient');
  });
}
