import 'dart:convert';

import 'package:clinit/domain/models.dart';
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

  test('nonclinical roles cannot read clinical fields via any patient query', () async {
    const name = 'مريضة خصوصية وهمية';
    const phone = '0900000088';
    final patient = env.store.addPatient(
      name: name, phone: phone, sex: 'female', birth: '1990-01-01',
      bloodType: 'O+', allergies: 'حساسية صناعية', history: 'تاريخ وهمي',
      notes: 'ملاحظة سريرية وهمية',
    );
    final ownerId = env.store.currentUserId;
    for (final role in ['receptionist', 'manager', 'accountant']) {
      final user = await env.store.createUser(
        name: 'مستخدم $role', role: role, password: TestEnv.password,
      );
      env.store.logout();
      await env.store.login(user.id, TestEnv.password);
      final reads = <Patient>[
        env.store.patients(search: name).single,
        env.store.patientById(patient.id)!,
        env.store.duplicateCandidates(name: name, phone: phone, birth: '1990-01-01').single,
      ];
      for (final read in reads) {
        expect(read.bloodType, isEmpty, reason: role);
        expect(read.allergies, isEmpty, reason: role);
        expect(read.history, isEmpty, reason: role);
        expect(read.notes, isEmpty, reason: role);
      }
      final payload = env.store.patientPayload(patient.id);
      for (final column in ['blood_type', 'allergies', 'history', 'notes']) {
        expect(payload[column], isEmpty, reason: '$role/$column');
      }
      env.store.logout();
      await env.store.login(ownerId, TestEnv.password);
    }
  });

  test('explicit clinical denial overrides doctor role for duplicate lookup', () async {
    final patient = env.store.addPatient(
      name: 'مريض صلاحيات وهمي', phone: '0900000099', sex: 'male', allergies: 'تنبيه وهمي',
    );
    final doctor = await env.store.createUser(
      name: 'طبيب تجريبي', role: 'doctor', password: TestEnv.password,
    );
    env.store.overridePermission(doctor.id, 'encounters', 'view', false);
    env.store.logout();
    await env.store.login(doctor.id, TestEnv.password);
    expect(env.store.seesClinical, isFalse);
    expect(env.store.patientById(patient.id)!.allergies, isEmpty);
    expect(env.store.duplicateCandidates(
      name: patient.name, phone: patient.phone,
    ).single.allergies, isEmpty);
  });

  test('demographic edit preserves clinical fields in signed sync payload', () async {
    final patient = env.store.addPatient(
      name: 'مريض مزامنة وهمي', phone: '0900000077', sex: 'male',
      allergies: 'تنبيه مزامنة', history: 'سجل مصطنع',
    );
    final receptionist = await env.store.createUser(
      name: 'موظف إداري', role: 'receptionist', password: TestEnv.password,
    );
    env.store.logout();
    await env.store.login(receptionist.id, TestEnv.password);
    env.store.updatePatient(patient.id, {'phone': '0900000078'});
    expect(env.store.patientById(patient.id)!.allergies, isEmpty);
    final row = env.store.database.query(
      "SELECT payload FROM outbox WHERE entity='patient' AND entity_id=? AND action='update' ORDER BY rowid DESC LIMIT 1",
      [patient.id],
    ).single;
    final envelope = jsonDecode(row['payload'] as String) as Map<String, dynamic>;
    final payload = envelope['payload'] as Map<String, dynamic>;
    expect(payload['allergies'], 'تنبيه مزامنة');
    expect(payload['history'], 'سجل مصطنع');
  });
}
