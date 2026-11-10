part of 'clinic_store.dart';

/// Clinical use cases: patients, appointments, encounters, prescriptions, dental chart.
extension ClinicStoreClinical on ClinicStore {
  // ------------------------------------------------------------------ patients

  List<Patient> patients({String search = '', bool includeInactive = false, int limit = 1000}) {
    require('patients', 'view');
    final rows = database.query(
      'SELECT * FROM patients ${includeInactive ? '' : 'WHERE active=1'} ORDER BY created_at DESC LIMIT ?',
      [limit],
    );
    var list = rows.map(Patient.fromRow).toList();
    if (search.trim().isNotEmpty) {
      list = list.where((p) => ArabicSearch.matches(search, [p.name, p.latinName, p.alias, p.mrn, p.phone, p.nationalId])).toList();
    }
    if (!seesClinical) {
      list = list.map((p) => Patient(
            id: p.id, mrn: p.mrn, name: p.name, latinName: p.latinName, alias: p.alias,
            sex: p.sex, birth: p.birth, phone: p.phone,
            email: p.email, address: p.address, nationalId: p.nationalId, occupation: p.occupation,
            emergencyName: p.emergencyName, emergencyPhone: p.emergencyPhone, bloodType: '',
            allergies: '', history: '', notes: '', active: p.active,
            createdAt: p.createdAt, updatedAt: p.updatedAt, version: p.version,
          )).toList();
    }
    return list;
  }

  Patient? patientById(String id) {
    require('patients', 'view');
    final rows = database.query('SELECT * FROM patients WHERE id=?', [id]);
    if (rows.isEmpty) return null;
    final p = Patient.fromRow(rows.first);
    if (seesClinical) return p;
    return Patient(
      id: p.id, mrn: p.mrn, name: p.name, latinName: p.latinName, alias: p.alias,
      sex: p.sex, birth: p.birth, phone: p.phone,
      email: p.email, address: p.address, nationalId: p.nationalId, occupation: p.occupation,
      emergencyName: p.emergencyName, emergencyPhone: p.emergencyPhone, bloodType: '',
      allergies: '', history: '', notes: '', active: p.active,
      createdAt: p.createdAt, updatedAt: p.updatedAt, version: p.version,
    );
  }

  /// Preflight duplicate search before registration.
  List<Patient> duplicateCandidates({required String name, String phone = '', String birth = '', String latinName = ''}) {
    require('patients', 'view');
    final normalized = ArabicSearch.normalize(name);
    return database.query('SELECT * FROM patients').map(Patient.fromRow).where((p) {
      final sameName = ArabicSearch.normalize(p.name) == normalized;
      final sameLatin = latinName.isNotEmpty && p.latinName.isNotEmpty && p.latinName.toLowerCase() == latinName.toLowerCase();
      final samePhone = phone.isNotEmpty && p.phone.isNotEmpty && p.phone == phone;
      final sameBirth = birth.isNotEmpty && p.birth == birth;
      return (sameName && (sameBirth || samePhone)) || (samePhone && (sameName || sameLatin));
    }).toList();
  }

  Patient addPatient({
    required String name,
    String latinName = '',
    String alias = '',
    required String sex,
    String birth = '',
    String phone = '',
    String email = '',
    String address = '',
    String nationalId = '',
    String occupation = '',
    String emergencyName = '',
    String emergencyPhone = '',
    String bloodType = '',
    String allergies = '',
    String history = '',
    String notes = '',
  }) {
    require('patients', 'create');
    final problem = PatientRules.validate(name: name, sex: sex, birth: birth, phone: phone);
    if (problem != null) throw ArgumentError(problem);
    final clinicalRequested = allergies.isNotEmpty || history.isNotEmpty || bloodType.isNotEmpty;
    if (clinicalRequested && !can('encounters', 'create')) {
      throw StateError('تسجيل البيانات السريرية يتطلب صلاحية طبية');
    }
    final id = newId;
    database.transaction(() {
      final mrn = documentNumber('MRN', nextDocumentSerial('patients', 'mrn', 'MRN'));
      database.execute(
        'INSERT INTO patients(id,mrn,name,latin_name,alias,normalized_name,sex,birth,phone,email,address,national_id,occupation,emergency_name,emergency_phone,blood_type,allergies,history,notes,created_at,updated_at,active,version) '
        'VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,1,1)',
        [
          id, mrn, name.trim(), latinName.trim(), alias.trim(), ArabicSearch.normalize(name), sex, birth, phone,
          email, address, nationalId, occupation, emergencyName, emergencyPhone,
          seesClinical ? bloodType : '', allergies, history, notes, now, now,
        ],
      );
      audit('patient.create', id, details: 'mrn=$mrn');
      enqueueOperation(entity: 'patient', entityId: id, action: 'insert', baseVersion: 1, payload: patientPayload(id));
    });
    updated();
    return patientById(id)!;
  }

  Map<String, Object?> patientPayload(String id) {
    final row = database.query('SELECT * FROM patients WHERE id=?', [id]).first;
    final payload = Map<String, Object?>.from(row);
    if (!seesClinical) {
      for (final k in ['allergies', 'history', 'blood_type']) {
        payload[k] = '';
      }
    }
    return payload;
  }

  void updatePatient(String id, Map<String, Object?> fields) {
    require('patients', 'edit');
    const allowed = {
      'name', 'latin_name', 'alias', 'sex', 'birth', 'phone', 'email', 'address', 'national_id', 'occupation',
      'emergency_name', 'emergency_phone', 'blood_type', 'allergies', 'history', 'notes', 'active',
    };
    final clinical = {'blood_type', 'allergies', 'history'};
    if (fields.keys.any(clinical.contains) && !can('encounters', 'edit')) {
      throw StateError('تعديل البيانات السريرية يتطلب صلاحية طبية');
    }
    final updates = <String, Object?>{};
    for (final e in fields.entries) {
      if (!allowed.contains(e.key)) continue;
      updates[e.key] = e.value;
    }
    if (updates.isEmpty) return;
    final existing = database.query('SELECT version FROM patients WHERE id=?', [id]);
    if (existing.isEmpty) throw StateError('المريض غير موجود');
    final baseVersion = existing.first['version'] as int;
    if (updates.containsKey('name')) {
      updates['normalized_name'] = ArabicSearch.normalize(updates['name'] as String);
    }
    database.transaction(() {
      final sets = updates.keys.map((k) => '$k=?').join(',');
      database.execute(
        'UPDATE patients SET $sets,updated_at=?,version=version+1 WHERE id=?',
        [...updates.values, now, id],
      );
      audit('patient.update', id, details: updates.keys.join(','));
      enqueueOperation(entity: 'patient', entityId: id, action: 'update', baseVersion: baseVersion, payload: patientPayload(id));
    });
    updated();
  }

  void setPatientActive(String id, bool active) {
    require('patients', 'edit');
    database.transaction(() {
      database.execute('UPDATE patients SET active=?,updated_at=?,version=version+1 WHERE id=?', [active ? 1 : 0, now, id]);
      audit(active ? 'patient.restore' : 'patient.archive', id);
      enqueueOperation(entity: 'patient', entityId: id, action: 'update', payload: {'id': id, 'active': active ? 1 : 0});
    });
    updated();
  }

  // ------------------------------------------------------------------ structured history

  List<Map<String, Object?>> allergiesFor(String patientId) {
    require('encounters', 'view');
    return database.query('SELECT * FROM patient_allergies WHERE patient_id=? AND active=1 ORDER BY created_at DESC', [patientId]);
  }

  void addAllergy(String patientId, String substance, {String reaction = '', String severity = '', String status = 'yes', String sourceDate = ''}) {
    require('encounters', 'create');
    if (substance.trim().isEmpty) throw ArgumentError('المادة المسببة للحساسية مطلوبة');
    if (!const ['yes', 'no', 'unknown'].contains(status)) throw ArgumentError('حالة الحساسية غير صالحة');
    database.transaction(() {
      final id = newId;
      database.execute(
        'INSERT INTO patient_allergies(id,patient_id,substance,reaction,severity,status,recorded_by,created_at,active,source_date) VALUES(?,?,?,?,?,?,?,?,1,?)',
        [id, patientId, substance.trim(), reaction, severity, status, currentUserId, now, sourceDate],
      );
      audit('patient.allergy', id, details: 'patient=$patientId status=$status');
      _refreshAllergySummary(patientId);
    });
    updated();
  }

  void removeAllergy(String id) {
    require('encounters', 'edit');
    final rows = database.query('SELECT patient_id FROM patient_allergies WHERE id=?', [id]);
    if (rows.isEmpty) return;
    database.transaction(() {
      database.execute('UPDATE patient_allergies SET active=0 WHERE id=?', [id]);
      audit('patient.allergy.remove', id);
      _refreshAllergySummary(rows.first['patient_id'] as String);
    });
    updated();
  }

  void _refreshAllergySummary(String patientId) {
    final rows = database.query("SELECT substance FROM patient_allergies WHERE patient_id=? AND active=1 AND status='yes'", [patientId]);
    final summary = rows.map((r) => r['substance']).join('، ');
    database.execute('UPDATE patients SET allergies=?,updated_at=? WHERE id=?', [summary, now, patientId]);
  }

  List<Map<String, Object?>> conditionsFor(String patientId) {
    require('encounters', 'view');
    return database.query('SELECT * FROM patient_conditions WHERE patient_id=? ORDER BY created_at DESC', [patientId]);
  }

  void addCondition(String patientId, String name, {String status = 'active', String onset = '', String notes = '', String sourceDate = ''}) {
    require('encounters', 'create');
    if (name.trim().isEmpty) throw ArgumentError('اسم الحالة مطلوب');
    if (!const ['active', 'inactive', 'unknown'].contains(status)) throw ArgumentError('حالة المرض غير صالحة');
    database.transaction(() {
      final id = newId;
      database.execute(
        'INSERT INTO patient_conditions(id,patient_id,name,status,onset,notes,recorded_by,created_at,source_date) VALUES(?,?,?,?,?,?,?,?,?)',
        [id, patientId, name.trim(), status, onset, notes, currentUserId, now, sourceDate],
      );
      audit('patient.condition', id, details: 'status=$status');
    });
    updated();
  }

  List<Map<String, Object?>> medicationsFor(String patientId) {
    require('encounters', 'view');
    return database.query('SELECT * FROM patient_medications WHERE patient_id=? AND active=1 ORDER BY created_at DESC', [patientId]);
  }

  void addMedication(String patientId, String drug, {String dose = '', String frequency = '', String startDate = '', String endDate = '', String notes = ''}) {
    require('encounters', 'create');
    if (drug.trim().isEmpty) throw ArgumentError('اسم الدواء مطلوب');
    database.transaction(() {
      final id = newId;
      database.execute(
        'INSERT INTO patient_medications(id,patient_id,drug,dose,frequency,start_date,end_date,notes,recorded_by,created_at,active) VALUES(?,?,?,?,?,?,?,?,?,?,1)',
        [id, patientId, drug.trim(), dose, frequency, startDate, endDate, notes, currentUserId, now],
      );
      audit('patient.medication', id);
    });
    updated();
  }

  void stopMedication(String id) {
    require('encounters', 'edit');
    database.transaction(() {
      database.execute('UPDATE patient_medications SET active=0,end_date=? WHERE id=?', [DateFmt.date(DateTime.now()), id]);
      audit('patient.medication.stop', id);
    });
    updated();
  }

  Map<String, Object?> historyFor(String patientId) {
    require('encounters', 'view');
    final rows = database.query('SELECT * FROM patient_history WHERE patient_id=?', [patientId]);
    return rows.isEmpty
        ? {'risk_note': '', 'surgical_history': '', 'family_history': '', 'social_history': '', 'version': 0}
        : rows.first;
  }

  void saveHistory(String patientId, {String riskNote = '', String surgical = '', String family = '', String social = ''}) {
    require('encounters', 'edit');
    database.transaction(() {
      database.execute(
        'INSERT INTO patient_history(id,patient_id,risk_note,surgical_history,family_history,social_history,version,recorded_by,updated_at) VALUES(?,?,?,?,?,?,1,?,?) '
        'ON CONFLICT(patient_id) DO UPDATE SET risk_note=excluded.risk_note,surgical_history=excluded.surgical_history,family_history=excluded.family_history,social_history=excluded.social_history,version=patient_history.version+1,recorded_by=excluded.recorded_by,updated_at=excluded.updated_at',
        [newId, patientId, riskNote, surgical, family, social, currentUserId, now],
      );
      database.execute('UPDATE patients SET history=?,updated_at=? WHERE id=?', [riskNote, now, patientId]);
      audit('patient.history', patientId);
    });
    updated();
  }

  // ------------------------------------------------------------------ appointments

  List<Appointment> appointments({DateTime? day, String? patientId, String? doctorId, int limit = 1000}) {
    require('appointments', 'view');
    final where = <String>[];
    final params = <Object?>[];
    if (day != null) {
      final start = DateTime(day.year, day.month, day.day).toUtc().toIso8601String();
      final end = DateTime(day.year, day.month, day.day, 23, 59, 59).toUtc().toIso8601String();
      where.add('a.start_at>=? AND a.start_at<=?');
      params.addAll([start, end]);
    }
    if (patientId != null) {
      where.add('a.patient_id=?');
      params.add(patientId);
    }
    if (doctorId != null) {
      where.add('a.doctor_id=?');
      params.add(doctorId);
    }
    final sql = 'SELECT a.*,p.name AS patient_name,p.phone AS patient_phone,u.name AS doctor_name '
        'FROM appointments a JOIN patients p ON p.id=a.patient_id LEFT JOIN users u ON u.id=a.doctor_id '
        '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} ORDER BY a.start_at DESC LIMIT ?';
    return database.query(sql, [...params, limit]).map(Appointment.fromRow).toList();
  }

  Appointment? appointmentById(String id) {
    final rows = database.query(
      'SELECT a.*,p.name AS patient_name,p.phone AS patient_phone,u.name AS doctor_name '
      'FROM appointments a JOIN patients p ON p.id=a.patient_id LEFT JOIN users u ON u.id=a.doctor_id WHERE a.id=?',
      [id],
    );
    return rows.isEmpty ? null : Appointment.fromRow(rows.first);
  }

  List<Appointment> conflictingAppointments({
    required String doctorId,
    required String chair,
    required DateTime start,
    required DateTime end,
    String? excludeId,
  }) {
    final rows = database.query(
      "SELECT a.*,p.name AS patient_name,p.phone AS patient_phone,u.name AS doctor_name FROM appointments a "
      'JOIN patients p ON p.id=a.patient_id LEFT JOIN users u ON u.id=a.doctor_id '
      "WHERE a.status NOT IN ('cancelled','no_show') AND a.start_at<? AND a.end_at>? AND (a.doctor_id=? OR a.chair=?)",
      [end.toUtc().toIso8601String(), start.toUtc().toIso8601String(), doctorId, chair],
    );
    return rows.map(Appointment.fromRow).where((a) => a.id != excludeId).toList();
  }

  Appointment addAppointment({
    required String patientId,
    required String doctorId,
    required String chair,
    required DateTime start,
    required DateTime end,
    String reason = '',
    String notes = '',
    int repeatWeeks = 0,
  }) {
    require('appointments', 'create');
    if (!start.isBefore(end)) throw ArgumentError('نهاية الموعد يجب أن تأتي بعد بدايته');
    if (end.difference(start).inMinutes > 480) throw ArgumentError('مدة الموعد غير منطقية');
    if (database.query('SELECT id FROM patients WHERE id=?', [patientId]).isEmpty) {
      throw StateError('المريض غير موجود');
    }
    final conflicts = conflictingAppointments(doctorId: doctorId, chair: chair, start: start, end: end);
    if (conflicts.isNotEmpty) {
      throw StateError('تعارض في الحجز: ${conflicts.first.patientName} — ${DateFmt.dateTime(conflicts.first.start)}');
    }
    final id = newId;
    final commit = initialCommitState();
    database.transaction(() {
      database.execute(
        'INSERT INTO appointments(id,patient_id,doctor_id,chair,start_at,end_at,status,commit_state,reason,notes,created_by,created_at,updated_at,version) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,1)',
        [id, patientId, doctorId, chair, start.toUtc().toIso8601String(), end.toUtc().toIso8601String(), 'scheduled', commit, reason, notes, currentUserId, now, now],
      );
      audit('appointment.create', id, details: 'commit=$commit');
      enqueueOperation(entity: 'appointment', entityId: id, action: 'insert', baseVersion: 1, payload: {
        'id': id, 'patient_id': patientId, 'doctor_id': doctorId, 'chair': chair,
        'start_at': start.toUtc().toIso8601String(), 'end_at': end.toUtc().toIso8601String(),
        'status': 'scheduled', 'reason': reason, 'notes': notes, 'version': 1,
      });

      for (var w = 1; w <= repeatWeeks; w++) {
        final recStart = start.add(Duration(days: 7 * w));
        final recEnd = end.add(Duration(days: 7 * w));
        final recConflicts = conflictingAppointments(doctorId: doctorId, chair: chair, start: recStart, end: recEnd);
        if (recConflicts.isEmpty) {
          final recId = newId;
          final recReason = reason.isEmpty ? 'متابعة دورية' : '$reason (متابعة $w)';
          database.execute(
            'INSERT INTO appointments(id,patient_id,doctor_id,chair,start_at,end_at,status,commit_state,reason,notes,created_by,created_at,updated_at,version) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,1)',
            [recId, patientId, doctorId, chair, recStart.toUtc().toIso8601String(), recEnd.toUtc().toIso8601String(), 'scheduled', commit, recReason, notes, currentUserId, now, now],
          );
          enqueueOperation(entity: 'appointment', entityId: recId, action: 'insert', baseVersion: 1, payload: {
            'id': recId, 'patient_id': patientId, 'doctor_id': doctorId, 'chair': chair,
            'start_at': recStart.toUtc().toIso8601String(), 'end_at': recEnd.toUtc().toIso8601String(),
            'status': 'scheduled', 'reason': recReason, 'notes': notes, 'version': 1,
          });
        }
      }
    });
    updated();
    return appointmentById(id)!;
  }

  void checkInWithUrgency(String appointmentId, {String urgency = 'normal'}) {
    require('appointments', 'edit');
    if (!const ['normal', 'priority', 'urgent'].contains(urgency)) throw ArgumentError('درجة أولوية غير صالحة');
    database.transaction(() {
      database.execute(
        "UPDATE appointments SET status='arrived',version=version+1,updated_at=? WHERE id=?",
        [now, appointmentId],
      );
      database.execute(
        "INSERT INTO waiting_queue(id,appointment_id,arrived_at,urgency,status) VALUES(?,?,?,?,'waiting') "
        'ON CONFLICT(appointment_id) DO UPDATE SET arrived_at=excluded.arrived_at,urgency=excluded.urgency,status=excluded.status',
        [newId, appointmentId, now, urgency],
      );
      audit('appointment.checkin', appointmentId, details: 'urgency=$urgency');
    });
    updated();
  }

  void updateAppointmentStatus(String id, String status) {
    require('appointments', 'edit');
    final current = appointmentById(id);
    if (current == null) throw StateError('الموعد غير موجود');
    if (!AppointmentRules.canTransition(current.status, status)) {
      throw StateError('لا يمكن الانتقال من ${current.statusLabel} إلى ${AppointmentRules.statuses[status]}');
    }
    database.transaction(() {
      database.execute(
        'UPDATE appointments SET status=?,version=version+1,updated_at=? WHERE id=?',
        [status, now, id],
      );
      if (status == 'arrived') {
        database.execute(
          "INSERT INTO waiting_queue(id,appointment_id,arrived_at,urgency,status) VALUES(?,?,?,'normal','waiting') "
          'ON CONFLICT(appointment_id) DO UPDATE SET arrived_at=excluded.arrived_at,status=excluded.status',
          [newId, id, now],
        );
      }
      if (status == 'in_progress' || status == 'completed' || status == 'cancelled' || status == 'no_show') {
        database.execute("UPDATE waiting_queue SET status='left',entered_at=? WHERE appointment_id=?", [now, id]);
      }
      audit('appointment.status', id, details: '${current.status}->$status');
      enqueueOperation(entity: 'appointment', entityId: id, action: 'update', baseVersion: current.version, payload: {
        'id': id, 'status': status, 'version': current.version + 1,
      });
    });
    updated();
  }

  void rescheduleAppointment(String id, DateTime start, DateTime end) {
    require('appointments', 'edit');
    final current = appointmentById(id);
    if (current == null) throw StateError('الموعد غير موجود');
    if (!start.isBefore(end)) throw ArgumentError('فترة غير صالحة');
    final conflicts = conflictingAppointments(
      doctorId: current.doctorId, chair: current.chair, start: start, end: end, excludeId: id,
    );
    if (conflicts.isNotEmpty) throw StateError('تعارض في الحجز عند إعادة الجدولة');
    database.transaction(() {
      database.execute(
        'UPDATE appointments SET start_at=?,end_at=?,version=version+1,updated_at=? WHERE id=?',
        [start.toUtc().toIso8601String(), end.toUtc().toIso8601String(), now, id],
      );
      audit('appointment.reschedule', id);
      enqueueOperation(entity: 'appointment', entityId: id, action: 'update', baseVersion: current.version, payload: {
        'id': id, 'start_at': start.toUtc().toIso8601String(), 'end_at': end.toUtc().toIso8601String(),
        'version': current.version + 1,
      });
    });
    updated();
  }

  List<({DateTime start, DateTime end})> freeSlots({
    required DateTime day,
    required String doctorId,
    required String chair,
    int slotMinutes = 30,
  }) {
    require('appointments', 'view');
    final busy = appointments(day: day)
        .where((a) => a.isActive && (a.doctorId == doctorId || a.chair == chair))
        .map((a) => (start: a.start, end: a.end))
        .toList();
    return AppointmentRules.freeSlots(day: day, slotMinutes: slotMinutes, busy: busy);
  }

  List<Map<String, Object?>> get waitingQueue {
    require('appointments', 'view');
    return database.query(
      "SELECT w.*,p.name AS patient_name,a.chair,a.start_at,u.name AS doctor_name FROM waiting_queue w "
      'JOIN appointments a ON a.id=w.appointment_id JOIN patients p ON p.id=a.patient_id '
      "LEFT JOIN users u ON u.id=a.doctor_id WHERE w.status IN ('waiting','called') "
      "ORDER BY CASE w.urgency WHEN 'urgent' THEN 0 WHEN 'priority' THEN 1 ELSE 2 END, w.arrived_at",
    );
  }

  void callNextPatient() {
    require('appointments', 'edit');
    final rows = database.query(
      "SELECT id,appointment_id FROM waiting_queue WHERE status='waiting' "
      "ORDER BY CASE urgency WHEN 'urgent' THEN 0 WHEN 'priority' THEN 1 ELSE 2 END, arrived_at LIMIT 1",
    );
    if (rows.isEmpty) throw StateError('لا يوجد مرضى في الانتظار');
    database.transaction(() {
      database.execute("UPDATE waiting_queue SET status='called',called_at=? WHERE id=?", [now, rows.first['id']]);
      audit('queue.call', rows.first['appointment_id'] as String);
    });
    updated();
  }

  // ------------------------------------------------------------------ encounters

  List<Encounter> encounters({String? patientId, int limit = 500}) {
    require('encounters', 'view');
    final rows = database.query(
      'SELECT e.*,p.name AS patient_name,u.name AS doctor_name FROM encounters e '
      'JOIN patients p ON p.id=e.patient_id LEFT JOIN users u ON u.id=e.doctor_id '
      '${patientId == null ? '' : 'WHERE e.patient_id=?'} ORDER BY e.visit_at DESC LIMIT ?',
      patientId == null ? [limit] : [patientId, limit],
    );
    return rows.map(Encounter.fromRow).toList();
  }

  Encounter? encounterById(String id) {
    final rows = database.query(
      'SELECT e.*,p.name AS patient_name,u.name AS doctor_name FROM encounters e '
      'JOIN patients p ON p.id=e.patient_id LEFT JOIN users u ON u.id=e.doctor_id WHERE e.id=?',
      [id],
    );
    return rows.isEmpty ? null : Encounter.fromRow(rows.first);
  }

  Encounter addEncounter({
    required String patientId,
    String appointmentId = '',
    String complaint = '',
    String notes = '',
    String examination = '',
    String diagnosis = '',
    String plan = '',
  }) {
    require('encounters', 'create');
    if (complaint.trim().isEmpty && notes.trim().isEmpty) {
      throw ArgumentError('أدخل سبب المراجعة أو ملاحظات الفحص');
    }
    final id = newId;
    database.transaction(() {
      database.execute(
        'INSERT INTO encounters(id,patient_id,doctor_id,appointment_id,visit_at,complaint,notes,examination,diagnosis,plan,is_signed,version,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?,?,?,0,1,?,?)',
        [id, patientId, currentUserId, appointmentId, now, complaint, notes, examination, diagnosis, plan, now, now],
      );
      if (appointmentId.isNotEmpty) {
        database.execute("UPDATE appointments SET status='in_progress',version=version+1 WHERE id=? AND status IN ('scheduled','arrived')", [appointmentId]);
      }
      audit('encounter.create', id, details: 'patient=$patientId');
      enqueueOperation(entity: 'encounter', entityId: id, action: 'insert', payload: {
        'id': id, 'patient_id': patientId, 'doctor_id': currentUserId, 'visit_at': now,
        'complaint': complaint, 'notes': notes, 'examination': examination, 'diagnosis': diagnosis,
        'plan': plan, 'is_signed': 0, 'version': 1,
      });
    });
    updated();
    return encounterById(id)!;
  }

  void updateEncounter(String id, Map<String, String> fields) {
    require('encounters', 'edit');
    final e = encounterById(id);
    if (e == null) throw StateError('الزيارة غير موجودة');
    if (e.isSigned) throw StateError('الزيارة معتمدة؛ استخدم التصحيح الموثق بدلاً من التعديل');
    const allowed = {'complaint', 'notes', 'examination', 'diagnosis', 'plan'};
    final updates = fields.entries.where((x) => allowed.contains(x.key)).toList();
    if (updates.isEmpty) return;
    database.transaction(() {
      final sets = updates.map((x) => '${x.key}=?').join(',');
      database.execute('UPDATE encounters SET $sets,updated_at=?,version=version+1 WHERE id=?', [...updates.map((x) => x.value), now, id]);
      audit('encounter.update', id);
      enqueueOperation(entity: 'encounter', entityId: id, action: 'update', baseVersion: e.version, payload: {
        'id': id, ...Map.fromEntries(updates), 'version': e.version + 1,
      });
    });
    updated();
  }

  void signEncounter(String id) {
    require('encounters', 'sign');
    final e = encounterById(id);
    if (e == null) throw StateError('الزيارة غير موجودة');
    if (e.isSigned) throw StateError('الزيارة معتمدة مسبقاً');
    if (e.diagnosis.trim().isEmpty && e.notes.trim().isEmpty) {
      throw StateError('لا يمكن اعتماد زيارة بلا ملاحظات أو تشخيص');
    }
    database.transaction(() {
      database.execute(
        'UPDATE encounters SET is_signed=1,signed_at=?,signed_by=?,version=version+1,updated_at=? WHERE id=?',
        [now, currentUserId, now, id],
      );
      audit('encounter.sign', id, details: 'version=${e.version + 1}');
      enqueueOperation(entity: 'encounter', entityId: id, action: 'sign', baseVersion: e.version, payload: {
        'id': id, 'is_signed': 1, 'signed_at': now, 'signed_by': currentUserId, 'version': e.version + 1,
      });
    });
    updated();
  }

  void amendEncounter(String id, String reason, String revisedNotes, {String revisedDiagnosis = ''}) {
    require('encounters', 'sign');
    if (reason.trim().length < 5) throw ArgumentError('سبب التصحيح مطلوب (5 أحرف على الأقل)');
    final e = encounterById(id);
    if (e == null) throw StateError('الزيارة غير موجودة');
    if (!e.isSigned) throw StateError('التصحيح الموثق للزيارات المعتمدة فقط؛ عدّل المسودة مباشرة');
    database.transaction(() {
      final amendmentId = newId;
      database.execute(
        'INSERT INTO encounter_amendments(id,encounter_id,reason,old_notes,new_notes,doctor_id,created_at) VALUES(?,?,?,?,?,?,?)',
        [amendmentId, id, reason, effectiveNotes(id), revisedNotes, currentUserId, now],
      );
      database.execute('UPDATE encounters SET version=version+1,updated_at=? WHERE id=?', [now, id]);
      audit('encounter.amend', id, details: reason);
      enqueueOperation(entity: 'encounter_amendment', entityId: amendmentId, action: 'insert', payload: {
        'id': amendmentId, 'encounter_id': id, 'reason': reason, 'old_notes': effectiveNotes(id),
        'new_notes': revisedNotes, 'doctor_id': currentUserId, 'created_at': now,
      });
    });
    updated();
  }

  List<Map<String, Object?>> amendmentsFor(String encounterId) {
    require('encounters', 'view');
    return database.query('SELECT * FROM encounter_amendments WHERE encounter_id=? ORDER BY created_at DESC', [encounterId]);
  }

  String effectiveNotes(String encounterId) {
    final rows = database.query('SELECT new_notes FROM encounter_amendments WHERE encounter_id=? ORDER BY created_at DESC LIMIT 1', [encounterId]);
    if (rows.isNotEmpty) return rows.first['new_notes'] as String;
    final e = database.query('SELECT notes FROM encounters WHERE id=?', [encounterId]);
    return e.isEmpty ? '' : e.first['notes'] as String;
  }

  // ------------------------------------------------------------------ prescriptions

  List<Map<String, Object?>> prescriptions({String? patientId, int limit = 500}) {
    require('prescriptions', 'view');
    return database.query(
      'SELECT rx.*,p.name AS patient_name,u.name AS doctor_name FROM prescriptions rx '
      'JOIN patients p ON p.id=rx.patient_id LEFT JOIN users u ON u.id=rx.doctor_id '
      '${patientId == null ? '' : 'WHERE rx.patient_id=?'} ORDER BY rx.issued_at DESC LIMIT ?',
      patientId == null ? [limit] : [patientId, limit],
    );
  }

  List<Map<String, Object?>> prescriptionsFor(String patientId) {
    require('prescriptions', 'view');
    return database.query('SELECT * FROM prescriptions WHERE patient_id=? ORDER BY issued_at DESC', [patientId]);
  }

  List<Map<String, Object?>> prescriptionItems(String prescriptionId) =>
      database.query('SELECT * FROM prescription_items WHERE prescription_id=?', [prescriptionId]);

  String addPrescription({
    required String patientId,
    String encounterId = '',
    String notes = '',
    required List<Map<String, String>> items,
  }) {
    require('prescriptions', 'create');
    if (items.isEmpty) throw ArgumentError('أضف دواءً واحداً على الأقل');
    for (final i in items) {
      if ((i['medication'] ?? '').trim().isEmpty) throw ArgumentError('اسم الدواء مطلوب');
    }
    final id = newId;
    database.transaction(() {
      database.execute(
        "INSERT INTO prescriptions(id,encounter_id,patient_id,issued_at,status,notes,doctor_id) VALUES(?,?,?,?,'draft',?,?)",
        [id, encounterId, patientId, now, notes, currentUserId],
      );
      for (final i in items) {
        database.execute(
          'INSERT INTO prescription_items(id,prescription_id,medication,strength,dose,route,frequency,duration,instructions) VALUES(?,?,?,?,?,?,?,?,?)',
          [newId, id, i['medication'], i['strength'] ?? '', i['dose'] ?? '', i['route'] ?? '', i['frequency'] ?? '', i['duration'] ?? '', i['instructions'] ?? ''],
        );
      }
      audit('prescription.create', id, details: 'items=${items.length}');
    });
    updated();
    return id;
  }

  void signPrescription(String id) {
    require('prescriptions', 'sign');
    database.transaction(() {
      database.execute("UPDATE prescriptions SET status='signed',signed_at=? WHERE id=? AND status='draft'", [now, id]);
      audit('prescription.sign', id);
    });
    updated();
  }

  // ------------------------------------------------------------------ dental

  List<DentalFinding> findings(String patientId) {
    require('dental', 'view');
    return database.query("SELECT * FROM dental_findings WHERE patient_id=? AND status!='deleted' ORDER BY created_at DESC", [patientId]).map(DentalFinding.fromRow).toList();
  }

  void deleteFinding(String id) {
    require('dental', 'edit');
    database.transaction(() {
      database.execute("UPDATE dental_findings SET status='deleted' WHERE id=?", [id]);
      audit('dental.finding.delete', id);
      enqueueOperation(entity: 'dental_finding', entityId: id, action: 'update', payload: {'id': id, 'status': 'deleted'});
    });
    updated();
  }

  void clearToothFindings({required String patientId, required int tooth}) {
    require('dental', 'edit');
    final rows = database.query("SELECT id FROM dental_findings WHERE patient_id=? AND tooth=? AND status!='deleted'", [patientId, tooth]);
    database.transaction(() {
      for (final r in rows) {
        final id = r['id'] as String;
        database.execute("UPDATE dental_findings SET status='deleted' WHERE id=?", [id]);
        audit('dental.finding.delete', id);
        enqueueOperation(entity: 'dental_finding', entityId: id, action: 'update', payload: {'id': id, 'status': 'deleted'});
      }
    });
    updated();
  }

  List<DentalProcedure> procedures(String patientId) {
    require('dental', 'view');
    return database.query('SELECT * FROM dental_procedures WHERE patient_id=? ORDER BY created_at DESC', [patientId]).map(DentalProcedure.fromRow).toList();
  }

  Map<int, Map<String, String>> chartFor(String patientId) => DentalRules.project(findings(patientId));

  void addFinding({
    required String patientId,
    required int tooth,
    required String surface,
    required String condition,
    String severity = '',
    String notes = '',
    String encounterId = '',
  }) {
    require('dental', 'edit');
    if (!DentalRules.valid(tooth)) throw ArgumentError('رقم سن غير صالح');
    if (!DentalRules.surfaces(tooth).contains(surface) && surface != 'whole') {
      throw ArgumentError('سطح غير صالح لهذا السن');
    }
    if (!DentalRules.conditions.containsKey(condition)) throw ArgumentError('حالة سنية غير معروفة');
    final id = newId;
    database.transaction(() {
      database.execute(
        'INSERT INTO dental_findings(id,patient_id,tooth,surface,condition,severity,notes,doctor_id,encounter_id,created_at,status) VALUES(?,?,?,?,?,?,?,?,?,?,?)',
        [id, patientId, tooth, surface, condition, severity, notes, currentUserId, encounterId, now, 'active'],
      );
      audit('dental.finding', id, details: 'tooth=$tooth surface=$surface condition=$condition');
      enqueueOperation(entity: 'dental_finding', entityId: id, action: 'insert', payload: {
        'id': id, 'patient_id': patientId, 'tooth': tooth, 'surface': surface, 'condition': condition,
        'severity': severity, 'notes': notes, 'doctor_id': currentUserId, 'created_at': now, 'status': 'active',
      });
    });
    updated();
  }

  void addProcedure({
    required String patientId,
    required int tooth,
    required String surface,
    required String procedureName,
    String status = 'planned',
    int priceMinor = 0,
    String notes = '',
    String encounterId = '',
    String attachmentId = '',
  }) {
    addProcedures(
      patientId: patientId,
      teeth: [tooth],
      surface: surface,
      procedureName: procedureName,
      status: status,
      priceMinor: priceMinor,
      notes: notes,
      encounterId: encounterId,
      attachmentId: attachmentId,
    );
  }

  void addProcedures({
    required String patientId,
    required List<int> teeth,
    required String surface,
    required String procedureName,
    String status = 'planned',
    int priceMinor = 0,
    String notes = '',
    String encounterId = '',
    String attachmentId = '',
  }) {
    require('dental', 'edit');
    if (teeth.isEmpty) throw ArgumentError('يجب تحديد سن واحد على الأقل');
    for (final t in teeth) {
      if (!DentalRules.valid(t)) throw ArgumentError('رقم سن غير صالح ($t)');
    }
    if (procedureName.trim().isEmpty) throw ArgumentError('اسم الإجراء مطلوب');
    if (!const ['planned', 'in_progress', 'completed', 'cancelled'].contains(status)) throw ArgumentError('حالة غير صالحة');
    if (priceMinor < 0) throw ArgumentError('السعر لا يمكن أن يكون سالباً');
    database.transaction(() {
      for (final tooth in teeth) {
        final id = newId;
        database.execute(
          'INSERT INTO dental_procedures(id,patient_id,tooth,surface,procedure_name,status,price_minor,doctor_id,planned_at,completed_at,notes,encounter_id,attachment_id,created_at) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
          [id, patientId, tooth, surface, procedureName.trim(), status, priceMinor, currentUserId, now, status == 'completed' ? now : null, notes, encounterId, attachmentId, now],
        );
        audit('dental.procedure', id, details: 'tooth=$tooth status=$status encounter=$encounterId');
        enqueueOperation(entity: 'dental_procedure', entityId: id, action: 'insert', payload: {
          'id': id, 'patient_id': patientId, 'tooth': tooth, 'surface': surface,
          'procedure_name': procedureName.trim(), 'status': status, 'price_minor': priceMinor,
          'doctor_id': currentUserId, 'created_at': now, 'notes': notes,
          'encounter_id': encounterId, 'attachment_id': attachmentId,
        });
      }
    });
    updated();
  }

  void updateProcedureStatus(String id, String status) {
    require('dental', 'edit');
    if (!const ['planned', 'in_progress', 'completed', 'cancelled'].contains(status)) throw ArgumentError('حالة غير صالحة');
    database.transaction(() {
      database.execute(
        'UPDATE dental_procedures SET status=?,completed_at=? WHERE id=?',
        [status, status == 'completed' ? now : null, id],
      );
      audit('dental.procedure.status', id, details: status);
      enqueueOperation(entity: 'dental_procedure', entityId: id, action: 'update', payload: {'id': id, 'status': status});
    });
    updated();
  }

  void deleteProcedure(String id) {
    require('dental', 'edit');
    database.transaction(() {
      database.execute("UPDATE dental_procedures SET status='cancelled' WHERE id=?", [id]);
      audit('dental.procedure.delete', id);
      enqueueOperation(entity: 'dental_procedure', entityId: id, action: 'update', payload: {'id': id, 'status': 'cancelled'});
    });
    updated();
  }

  void clearToothProcedures({required String patientId, required int tooth}) {
    require('dental', 'edit');
    final rows = database.query("SELECT id FROM dental_procedures WHERE patient_id=? AND tooth=? AND status!='cancelled'", [patientId, tooth]);
    database.transaction(() {
      for (final r in rows) {
        final id = r['id'] as String;
        database.execute("UPDATE dental_procedures SET status='cancelled' WHERE id=?", [id]);
        audit('dental.procedure.delete', id);
        enqueueOperation(entity: 'dental_procedure', entityId: id, action: 'update', payload: {'id': id, 'status': 'cancelled'});
      }
    });
    updated();
  }

  Invoice billDentalProcedure({
    required String patientId,
    required int tooth,
    required String procedureName,
    required int priceMinor,
    String notes = '',
  }) {
    return createInvoice(
      patientId: patientId,
      lines: [
        InvoiceLineInput(
          description: 'معالجة سن $tooth — $procedureName',
          quantity: 1,
          unitMinor: priceMinor,
        ),
      ],
      notes: notes.isNotEmpty ? notes : 'معالجة سن $tooth في عيادة الأسنان',
    );
  }

  ({int planned, int completed, int plannedMinor, int completedMinor}) planSummary(String patientId) {
    final rows = procedures(patientId);
    return (
      planned: rows.where((p) => p.status == 'planned' || p.status == 'in_progress').length,
      completed: rows.where((p) => p.status == 'completed').length,
      plannedMinor: rows.where((p) => p.status == 'planned' || p.status == 'in_progress').fold(0, (s, p) => s + p.priceMinor),
      completedMinor: rows.where((p) => p.status == 'completed').fold(0, (s, p) => s + p.priceMinor),
    );
  }

  // ------------------------------------------------------------------ referrals & clinical reports (REQ-PAT-012)

  List<ClinicalReferral> referrals({String? patientId}) {
    require('prescriptions', 'view');
    final rows = database.query(
      'SELECT r.*,p.name AS patient_name,u.name AS doctor_name FROM clinical_referrals r '
      'JOIN patients p ON p.id=r.patient_id LEFT JOIN users u ON u.id=r.doctor_id '
      '${patientId == null ? '' : 'WHERE r.patient_id=? '}ORDER BY r.created_at DESC',
      patientId == null ? const [] : [patientId],
    );
    return rows.map(ClinicalReferral.fromRow).toList();
  }

  ClinicalReferral addReferral({
    required String patientId,
    required String specialty,
    required String destination,
    required String reason,
    String encounterId = '',
    String notes = '',
  }) {
    require('prescriptions', 'create');
    if (specialty.trim().isEmpty) throw ArgumentError('التخصص مطلوب');
    if (destination.trim().isEmpty) throw ArgumentError('الجهة المحال إليها مطلوبة');
    if (reason.trim().length < 3) throw ArgumentError('سبب الإحالة مطلوب');
    final id = newId;
    database.transaction(() {
      database.execute(
        "INSERT INTO clinical_referrals(id,patient_id,encounter_id,doctor_id,specialty,destination,reason,notes,status,created_at,version) VALUES(?,?,?,?,?,?,?,?,'draft',?,1)",
        [id, patientId, encounterId, currentUserId, specialty.trim(), destination.trim(), reason.trim(), notes.trim(), now],
      );
      audit('referral.create', id, details: 'destination=$destination');
      enqueueOperation(entity: 'referral', entityId: id, action: 'insert', baseVersion: 1, payload: {
        'id': id, 'patient_id': patientId, 'specialty': specialty, 'destination': destination,
      });
    });
    updated();
    return referrals(patientId: patientId).firstWhere((r) => r.id == id);
  }

  void signReferral(String id) {
    require('prescriptions', 'sign');
    final rows = database.query('SELECT * FROM clinical_referrals WHERE id=?', [id]);
    if (rows.isEmpty) throw StateError('الإحالة غير موجودة');
    if (rows.first['status'] == 'signed') throw StateError('الإحالة معتمدة وموقعة مسبقاً');
    database.transaction(() {
      database.execute(
        "UPDATE clinical_referrals SET status='signed',signed_at=?,doctor_id=?,version=version+1 WHERE id=?",
        [now, currentUserId, id],
      );
      audit('referral.sign', id);
      enqueueOperation(entity: 'referral', entityId: id, action: 'update', payload: {'id': id, 'status': 'signed', 'signed_at': now});
    });
    updated();
  }

  // ── Clinical Form Store Methods ── REQ-INP-005 / REQ-MOD-004 ──────────────────

  // Form Definitions ─────────────────────────────────────────────────────────────

  List<ClinicalFormDefinition> formDefinitions({String? specialty}) {
    require('encounters', 'view');
    final rows = specialty == null
        ? database.query(
            'SELECT * FROM clinical_form_definitions WHERE is_active=1 ORDER BY specialty, title',
          )
        : database.query(
            'SELECT * FROM clinical_form_definitions WHERE is_active=1 AND specialty=? ORDER BY title',
            [specialty],
          );
    return rows.map(ClinicalFormDefinition.fromRow).toList();
  }

  ClinicalFormDefinition? formDefinitionByCode(String code) {
    require('encounters', 'view');
    final rows = database.query(
      'SELECT * FROM clinical_form_definitions WHERE code=? AND is_active=1',
      [code],
    );
    if (rows.isEmpty) return null;
    return ClinicalFormDefinition.fromRow(rows.first);
  }

  ClinicalFormDefinition addFormDefinition({
    required String specialty,
    required String code,
    required String title,
    String description = '',
    required String schemaJson,
  }) {
    require('settings', 'edit');
    if (code.trim().isEmpty) throw ArgumentError('كود النموذج مطلوب');
    if (title.trim().isEmpty) throw ArgumentError('عنوان النموذج مطلوب');
    if (schemaJson.trim().isEmpty) throw ArgumentError('مخطط النموذج مطلوب');
    final id = newId;
    database.transaction(() {
      database.execute(
        'INSERT INTO clinical_form_definitions'
        '(id,specialty,code,title,description,version,schema_json,is_active,created_by,created_at,updated_at)'
        ' VALUES(?,?,?,?,?,1,?,1,?,?,?)',
        [id, specialty.trim(), code.trim().toUpperCase(), title.trim(), description.trim(), schemaJson, currentUserId, now, now],
      );
      audit('form_def.create', id, details: 'code=$code');
    });
    updated();
    return formDefinitions().firstWhere((f) => f.id == id);
  }

  // Form Responses ────────────────────────────────────────────────────────────────

  List<ClinicalFormResponse> formResponses({required String patientId, String? encounterId}) {
    require('encounters', 'view');
    final rows = encounterId == null
        ? database.query(
            'SELECT r.*, p.name AS patient_name, u.name AS doctor_name '
            'FROM clinical_form_responses r '
            'JOIN patients p ON p.id=r.patient_id '
            'LEFT JOIN users u ON u.id=r.doctor_id '
            'WHERE r.patient_id=? ORDER BY r.created_at DESC',
            [patientId],
          )
        : database.query(
            'SELECT r.*, p.name AS patient_name, u.name AS doctor_name '
            'FROM clinical_form_responses r '
            'JOIN patients p ON p.id=r.patient_id '
            'LEFT JOIN users u ON u.id=r.doctor_id '
            'WHERE r.patient_id=? AND r.encounter_id=? ORDER BY r.created_at DESC',
            [patientId, encounterId],
          );
    return rows.map(ClinicalFormResponse.fromRow).toList();
  }

  ClinicalFormResponse saveFormResponse({
    required String formId,
    required String patientId,
    String encounterId = '',
    required Map<String, dynamic> answers,
  }) {
    require('encounters', 'create');
    final formRows = database.query(
      'SELECT * FROM clinical_form_definitions WHERE id=?',
      [formId],
    );
    if (formRows.isEmpty) throw StateError('النموذج غير موجود');
    final form = ClinicalFormDefinition.fromRow(formRows.first);
    final answersJson = _jsonEncode(answers);
    final id = newId;
    database.transaction(() {
      database.execute(
        'INSERT INTO clinical_form_responses'
        '(id,form_id,form_code,form_title,form_version,patient_id,patient_name,'
        'encounter_id,doctor_id,doctor_name,answers_json,status,created_at,updated_at) '
        "SELECT ?,?,?,?,?,?,p.name,?,?,u.name,?,'draft',?,? "
        'FROM patients p LEFT JOIN users u ON u.id=? WHERE p.id=?',
        [
          id, formId, form.code, form.title, form.version,
          patientId, encounterId,
          currentUserId,
          answersJson, now, now,
          currentUserId, patientId,
        ],
      );
      audit('form_response.save', id, details: 'form=$formId');
    });
    updated();
    return formResponses(patientId: patientId).firstWhere((r) => r.id == id);
  }

  ClinicalFormResponse updateFormResponse({
    required String responseId,
    required Map<String, dynamic> answers,
  }) {
    require('encounters', 'edit');
    final rows = database.query('SELECT * FROM clinical_form_responses WHERE id=?', [responseId]);
    if (rows.isEmpty) throw StateError('الاستجابة غير موجودة');
    if (rows.first['status'] == 'completed') throw StateError('النموذج موقع ولا يمكن تعديله');
    final answersJson = _jsonEncode(answers);
    database.transaction(() {
      database.execute(
        'UPDATE clinical_form_responses SET answers_json=?,updated_at=? WHERE id=?',
        [answersJson, now, responseId],
      );
      audit('form_response.update', responseId);
    });
    updated();
    final r = database.query(
      'SELECT r.*, p.name AS patient_name, u.name AS doctor_name '
      'FROM clinical_form_responses r '
      'JOIN patients p ON p.id=r.patient_id '
      'LEFT JOIN users u ON u.id=r.doctor_id '
      'WHERE r.id=?',
      [responseId],
    );
    return ClinicalFormResponse.fromRow(r.first);
  }

  ClinicalFormResponse signFormResponse(String responseId) {
    require('encounters', 'sign');
    final rows = database.query('SELECT * FROM clinical_form_responses WHERE id=?', [responseId]);
    if (rows.isEmpty) throw StateError('الاستجابة غير موجودة');
    if (rows.first['status'] == 'completed') throw StateError('النموذج موقع مسبقاً');
    database.transaction(() {
      database.execute(
        "UPDATE clinical_form_responses SET status='completed',signed_at=?,doctor_id=?,updated_at=? WHERE id=?",
        [now, currentUserId, now, responseId],
      );
      audit('form_response.sign', responseId);
    });
    updated();
    final r = database.query(
      'SELECT r.*, p.name AS patient_name, u.name AS doctor_name '
      'FROM clinical_form_responses r '
      'JOIN patients p ON p.id=r.patient_id '
      'LEFT JOIN users u ON u.id=r.doctor_id '
      'WHERE r.id=?',
      [responseId],
    );
    return ClinicalFormResponse.fromRow(r.first);
  }

  String _jsonEncode(Map<String, dynamic> data) {
    final buf = StringBuffer('{');
    var first = true;
    data.forEach((k, v) {
      if (!first) buf.write(',');
      first = false;
      final ek = k.replaceAll(r'\', r'\\').replaceAll('"', r'\"');
      buf.write('"$ek":');
      if (v == null) {
        buf.write('null');
      } else if (v is bool) {
        buf.write(v ? 'true' : 'false');
      } else if (v is num) {
        buf.write(v);
      } else {
        final s = v.toString().replaceAll(r'\', r'\\').replaceAll('"', r'\"');
        buf.write('"$s"');
      }
    });
    buf.write('}');
    return buf.toString();
  }
}
