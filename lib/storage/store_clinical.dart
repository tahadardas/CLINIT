part of 'clinic_store.dart';

/// Clinical use cases: patients, appointments, encounters, prescriptions, dental chart.
extension ClinicStoreClinical on ClinicStore {
  // ------------------------------------------------------------------ patients

  List<Patient> patients({String search = '', bool includeInactive = false, int limit = 1000, int offset = 0}) {
    require('patients', 'view');
    final trimmed = search.trim();
    final List<Map<String, Object?>> rows;
    if (trimmed.isEmpty) {
      rows = database.query(
        'SELECT * FROM patients ${includeInactive ? '' : 'WHERE active=1'} ORDER BY created_at DESC LIMIT ? OFFSET ?',
        [limit, offset],
      );
    } else {
      final normalized = ArabicSearch.normalize(trimmed);
      final rawPattern = '%$trimmed%';
      final normPattern = '%$normalized%';
      final activeClause = includeInactive ? '' : 'active=1 AND ';
      rows = database.query(
        'SELECT * FROM patients WHERE $activeClause'
        '(normalized_name LIKE ? OR normalized_name LIKE ? OR alias LIKE ? OR alias LIKE ? OR latin_name LIKE ? OR phone LIKE ? OR mrn LIKE ? OR national_id LIKE ?) '
        'ORDER BY created_at DESC LIMIT ? OFFSET ?',
        [normPattern, rawPattern, normPattern, rawPattern, rawPattern, rawPattern, rawPattern, rawPattern, limit, offset],
      );
    }
    return rows.map((row) => _projectPatient(Patient.fromRow(row))).toList();
  }

  Patient? patientById(String id) {
    require('patients', 'view');
    final rows = database.query('SELECT * FROM patients WHERE id=?', [id]);
    if (rows.isEmpty) return null;
    return _projectPatient(Patient.fromRow(rows.first));
  }

  Patient _projectPatient(Patient p) {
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

  /// Preflight duplicate search before registration using indexed database query.
  List<Patient> duplicateCandidates({required String name, String phone = '', String birth = '', String latinName = ''}) {
    require('patients', 'view');
    final normalized = ArabicSearch.normalize(name);
    final rows = database.query(
      'SELECT * FROM patients WHERE normalized_name=? OR (phone != \'\' AND phone=?) LIMIT 50',
      [normalized, phone.trim()],
    );
    return rows.map(Patient.fromRow).where((p) {
      final sameName = ArabicSearch.normalize(p.name) == normalized;
      final sameLatin = latinName.isNotEmpty && p.latinName.isNotEmpty && p.latinName.toLowerCase() == latinName.toLowerCase();
      final samePhone = phone.isNotEmpty && p.phone.isNotEmpty && p.phone == phone;
      final sameBirth = birth.isNotEmpty && p.birth == birth;
      return (sameName && (sameBirth || samePhone)) || (samePhone && (sameName || sameLatin));
    }).map(_projectPatient).toList();
  }

  static const int freeTierMaxPatients = 25;

  int get totalPatientsCount {
    final row = database.query("SELECT COUNT(*) AS c FROM patients WHERE merged_into='' AND registration_state='committed'").first;
    return row['c'] as int;
  }

  int get pendingPatientCount =>
      database.query("SELECT COUNT(*) AS c FROM patients WHERE merged_into='' AND registration_state='pending'").first['c'] as int;

  String? get freeTierWarning {
    if (isCommercialLicensed) return null;
    final count = totalPatientsCount;
    if (count >= freeTierMaxPatients) {
      return 'تم بلوغ الحد الأقصى للنسخة المجانية ($freeTierMaxPatients مريضاً). ${pendingPatientCount > 0 ? 'يوجد $pendingPatientCount تسجيل معلق للمراجعة. ' : ''}يتطلب إنشاء ملفات جديدة ترقية الترخيص التجاري، مع استمرار كامل الوظائف للمرضى الحاليين.';
    }
    if (pendingPatientCount > 0) {
      return 'يوجد $pendingPatientCount تسجيل مريض معلق حتى تأكيد المنسق؛ البيانات محفوظة.';
    }
    if (count >= 23) {
      return 'تنبيه: اقتربت من الحد الأقصى للنسخة المجانية (مسجل $count من $freeTierMaxPatients مريضاً - تبقى ${freeTierMaxPatients - count}).';
    }
    if (count >= 20) {
      return 'تنبيه: تم تسجيل $count مريضاً من أصل $freeTierMaxPatients مسموحاً في النسخة المجانية.';
    }
    return null;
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

    // Phase E: Enforce strict FREE_25 limit on unlicensed clinics
    if (!isCommercialLicensed && totalPatientsCount >= freeTierMaxPatients) {
      audit('license.limit_reached', clinicId, details: 'patients=$totalPatientsCount limit=$freeTierMaxPatients');
      throw StateError('تم استنفاد الحد الأقصى للمرضى في النسخة المجانية ($freeTierMaxPatients مريضاً). لإضافة مريض جديد، يرجى ترقية الترخيص إلى النسخة التجارية.');
    }
    final clinicalRequested = allergies.isNotEmpty || history.isNotEmpty || bloodType.isNotEmpty;
    if (clinicalRequested && !can('encounters', 'create')) {
      throw StateError('تسجيل البيانات السريرية يتطلب صلاحية طبية');
    }
    final id = newId;
    database.transaction(() {
      final mrn = documentNumber('MRN', nextDocumentSerial('patients', 'mrn', 'MRN'));
      database.execute(
        'INSERT INTO patients(id,mrn,name,latin_name,alias,normalized_name,sex,birth,phone,email,address,national_id,occupation,emergency_name,emergency_phone,blood_type,allergies,history,notes,created_at,updated_at,active,version,registration_state) '
        'VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,1,1,?)',
        [
          id, mrn, name.trim(), latinName.trim(), alias.trim(), ArabicSearch.normalize(name), sex, birth, phone,
          email, address, nationalId, occupation, emergencyName, emergencyPhone,
          seesClinical ? bloodType : '', allergies, history, notes, now, now, initialCommitState(),
        ],
      );
      audit('patient.create', id, details: 'mrn=$mrn');
      enqueueOperation(entity: 'patient', entityId: id, action: 'insert', baseVersion: 1, payload: _patientSyncPayload(id));
      if (hasRemotePeers && isCommitAuthority) {
        enqueueOperation(entity: 'commit', entityId: id, action: 'confirm',
          payload: {'entity': 'patient', 'entity_id': id});
      }
    });
    updated();
    return patientById(id)!;
  }

  Map<String, Object?> patientPayload(String id) {
    require('patients', 'view');
    final payload = _patientSyncPayload(id);
    if (!seesClinical) {
      for (final k in ['allergies', 'history', 'blood_type', 'notes']) {
        payload[k] = '';
      }
    }
    return payload;
  }

  Map<String, Object?> _patientSyncPayload(String id) {
    final row = database.query('SELECT * FROM patients WHERE id=?', [id]).first;
    return Map<String, Object?>.from(row);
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
      final row = database.query('SELECT version,updated_at FROM patients WHERE id=?', [id]).single;
      enqueueOperation(entity: 'patient', entityId: id, action: 'update', baseVersion: baseVersion,
        payload: {'id': id, ...updates, 'version': row['version'], 'updated_at': row['updated_at']});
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

  /// Merges duplicate patient records into a primary patient record with complete audit.
  void mergePatients({required String primaryId, required String duplicateId}) {
    require('patients', 'edit');
    require('encounters', 'edit');
    if (primaryId == duplicateId) throw ArgumentError('لا يمكن دمج المريض في نفسه');
    final primary = patientById(primaryId);
    final duplicate = patientById(duplicateId);
    if (primary == null || duplicate == null) throw StateError('أحد المريضين غير موجود');
    if (!primary.active || !duplicate.active) throw StateError('لا يمكن دمج ملف مؤرشف');
    database.transaction(() {
      _movePatientRelations(database, primaryId, duplicateId);

      if (primary.allergies.isEmpty && duplicate.allergies.isNotEmpty) {
        database.execute('UPDATE patients SET allergies=? WHERE id=?', [duplicate.allergies, primaryId]);
      }
      if (primary.history.isEmpty && duplicate.history.isNotEmpty) {
        database.execute('UPDATE patients SET history=? WHERE id=?', [duplicate.history, primaryId]);
      }

      if (database.query('PRAGMA foreign_key_check').isNotEmpty) {
        throw StateError('فشل سلامة العلاقات أثناء دمج المرضى');
      }

      database.execute(
        'UPDATE patients SET active=0,merged_into=?,updated_at=?,version=version+1 WHERE id=?',
        [primaryId, now, duplicateId],
      );

      audit('patient.merge', primaryId, details: 'merged_duplicate=$duplicateId mrn=${duplicate.mrn}');
      enqueueOperation(entity: 'patient_merge', entityId: duplicateId,
        action: 'merge', baseVersion: duplicate.version,
        payload: {'primary_id': primaryId, 'duplicate_id': duplicateId,
          'primary_version': primary.version, 'duplicate_version': duplicate.version});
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
      enqueueOperation(
        entity: 'patient_allergy',
        entityId: id,
        action: 'insert',
        baseVersion: 1,
        payload: {
          'id': id,
          'patient_id': patientId,
          'substance': substance.trim(),
          'reaction': reaction,
          'severity': severity,
          'status': status,
          'recorded_by': currentUserId,
          'created_at': now,
          'active': 1,
          'source_date': sourceDate,
        },
      );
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
      enqueueOperation(
        entity: 'patient_allergy',
        entityId: id,
        action: 'delete',
        payload: {'id': id, 'active': 0},
      );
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
      enqueueOperation(
        entity: 'patient_condition',
        entityId: id,
        action: 'insert',
        baseVersion: 1,
        payload: {
          'id': id,
          'patient_id': patientId,
          'name': name.trim(),
          'status': status,
          'onset': onset,
          'notes': notes,
          'recorded_by': currentUserId,
          'created_at': now,
          'source_date': sourceDate,
        },
      );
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
      enqueueOperation(
        entity: 'patient_medication',
        entityId: id,
        action: 'insert',
        baseVersion: 1,
        payload: {
          'id': id,
          'patient_id': patientId,
          'drug': drug.trim(),
          'dose': dose,
          'frequency': frequency,
          'start_date': startDate,
          'end_date': endDate,
          'notes': notes,
          'recorded_by': currentUserId,
          'created_at': now,
          'active': 1,
        },
      );
    });
    updated();
  }

  void stopMedication(String id) {
    require('encounters', 'edit');
    database.transaction(() {
      database.execute('UPDATE patient_medications SET active=0,end_date=? WHERE id=?', [DateFmt.date(DateTime.now()), id]);
      audit('patient.medication.stop', id);
      enqueueOperation(
        entity: 'patient_medication',
        entityId: id,
        action: 'update',
        payload: {'id': id, 'active': 0, 'end_date': DateFmt.date(DateTime.now())},
      );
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

  /// All source histories remain visible after a merge, including late sync rows.
  List<Map<String, Object?>> historyRecordsFor(String patientId) {
    require('encounters', 'view');
    return database.query(
      'SELECT h.*, p.mrn AS source_mrn FROM patient_history h '
      'JOIN patients p ON p.id=h.patient_id '
      'WHERE h.patient_id=? OR p.merged_into=? '
      'ORDER BY h.updated_at DESC, h.id',
      [patientId, patientId],
    );
  }

  List<Map<String, Object?>> mergedClinicalSummariesFor(String patientId) {
    require('encounters', 'view');
    return database.query(
      'SELECT id,mrn,blood_type,allergies,history,notes FROM patients WHERE merged_into=? ORDER BY created_at',
      [patientId],
    );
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
      final histRow = database.query('SELECT * FROM patient_history WHERE patient_id=?', [patientId]).first;
      enqueueOperation(
        entity: 'patient_history',
        entityId: histRow['id'] as String,
        action: 'update',
        baseVersion: (histRow['version'] as num?)?.toInt() ?? 1,
        payload: Map<String, Object?>.from(histRow),
      );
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
    final appointment = appointmentById(appointmentId);
    if (appointment == null) throw StateError('الموعد غير موجود');
    if (!AppointmentRules.canTransition(appointment.status, 'arrived')) {
      throw StateError('لا يمكن تسجيل وصول موعد حالته ${appointment.statusLabel}');
    }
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
      enqueueOperation(entity: 'appointment', entityId: appointmentId, action: 'update', baseVersion: appointment.version, payload: {
        'id': appointmentId, 'status': 'arrived', 'version': appointment.version + 1,
      });
      final qRow = database.query('SELECT * FROM waiting_queue WHERE appointment_id=?', [appointmentId]).first;
      enqueueOperation(
        entity: 'waiting_queue',
        entityId: qRow['id'] as String,
        action: 'update',
        payload: Map<String, Object?>.from(qRow),
      );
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
      final qRow = database.query('SELECT * FROM waiting_queue WHERE id=?', [rows.first['id']]).first;
      enqueueOperation(
        entity: 'waiting_queue',
        entityId: qRow['id'] as String,
        action: 'update',
        payload: Map<String, Object?>.from(qRow),
      );
    });
    updated();
  }

  void callPatient(String appointmentId) {
    require('appointments', 'edit');
    final rows = database.query(
      "SELECT * FROM waiting_queue WHERE appointment_id=? AND status='waiting'",
      [appointmentId],
    );
    if (rows.isEmpty) throw StateError('المريض ليس في حالة انتظار قابلة للمناداة');
    final queueId = rows.first['id'] as String;
    database.transaction(() {
      database.execute(
        "UPDATE waiting_queue SET status='called',called_at=? WHERE id=? AND status='waiting'",
        [now, queueId],
      );
      audit('queue.call', appointmentId);
      final qRow = database.query('SELECT * FROM waiting_queue WHERE id=?', [queueId]).first;
      enqueueOperation(
        entity: 'waiting_queue',
        entityId: queueId,
        action: 'update',
        payload: Map<String, Object?>.from(qRow),
      );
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
    if (database.query('SELECT id FROM patients WHERE id=?', [patientId]).isEmpty) {
      throw StateError('المريض غير موجود');
    }
    if (appointmentId.isNotEmpty) {
      final appointment = appointmentById(appointmentId);
      if (appointment == null) throw StateError('الموعد غير موجود');
      if (appointment.patientId != patientId) {
        throw StateError('لا يمكن ربط الزيارة بموعد يعود إلى مريض آخر');
      }
      if (appointment.status != 'scheduled' && appointment.status != 'arrived') {
        throw StateError('لا يمكن بدء زيارة من موعد حالته ${appointment.statusLabel}');
      }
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

  void amendEncounter(String id, String reason, String revisedNotes, {String? revisedDiagnosis}) {
    require('encounters', 'sign');
    if (reason.trim().length < 5) throw ArgumentError('سبب التصحيح مطلوب (5 أحرف على الأقل)');
    final e = encounterById(id);
    if (e == null) throw StateError('الزيارة غير موجودة');
    if (!e.isSigned) throw StateError('التصحيح الموثق للزيارات المعتمدة فقط؛ عدّل المسودة مباشرة');
    final oldNotes = effectiveNotes(id);
    final oldDiagnosis = effectiveDiagnosis(id);
    final newNotes = revisedNotes.trim();
    final newDiagnosis = revisedDiagnosis?.trim() ?? oldDiagnosis;
    if (newNotes == oldNotes && newDiagnosis == oldDiagnosis) {
      throw StateError('يجب أن يغيّر التصحيح الملاحظات أو التشخيص');
    }
    database.transaction(() {
      final amendmentId = newId;
      database.execute(
        'INSERT INTO encounter_amendments(id,encounter_id,reason,old_notes,new_notes,doctor_id,created_at,old_diagnosis,new_diagnosis) VALUES(?,?,?,?,?,?,?,?,?)',
        [amendmentId, id, reason.trim(), oldNotes, newNotes, currentUserId, now, oldDiagnosis, newDiagnosis],
      );
      database.execute('UPDATE encounters SET version=version+1,updated_at=? WHERE id=?', [now, id]);
      audit('encounter.amend', id, details: reason);
      enqueueOperation(entity: 'encounter_amendment', entityId: amendmentId, action: 'insert', payload: {
        'id': amendmentId, 'encounter_id': id, 'reason': reason.trim(), 'old_notes': oldNotes,
        'new_notes': newNotes, 'old_diagnosis': oldDiagnosis, 'new_diagnosis': newDiagnosis,
        'doctor_id': currentUserId, 'created_at': now,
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

  String effectiveDiagnosis(String encounterId) {
    final rows = database.query('SELECT new_diagnosis FROM encounter_amendments WHERE encounter_id=? ORDER BY created_at DESC LIMIT 1', [encounterId]);
    if (rows.isNotEmpty) return rows.first['new_diagnosis'] as String;
    final e = database.query('SELECT diagnosis FROM encounters WHERE id=?', [encounterId]);
    return e.isEmpty ? '' : e.first['diagnosis'] as String;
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
      final rawItems = <Map<String, Object?>>[];
      for (final i in items) {
        final itemId = newId;
        database.execute(
          'INSERT INTO prescription_items(id,prescription_id,medication,strength,dose,route,frequency,duration,instructions) VALUES(?,?,?,?,?,?,?,?,?)',
          [itemId, id, i['medication'], i['strength'] ?? '', i['dose'] ?? '', i['route'] ?? '', i['frequency'] ?? '', i['duration'] ?? '', i['instructions'] ?? ''],
        );
        rawItems.add({
          'id': itemId,
          'prescription_id': id,
          'medication': i['medication'],
          'strength': i['strength'] ?? '',
          'dose': i['dose'] ?? '',
          'route': i['route'] ?? '',
          'frequency': i['frequency'] ?? '',
          'duration': i['duration'] ?? '',
          'instructions': i['instructions'] ?? '',
        });
      }
      audit('prescription.create', id, details: 'items=${items.length}');
      enqueueOperation(
        entity: 'prescription',
        entityId: id,
        action: 'insert',
        baseVersion: 1,
        payload: {
          'id': id,
          'encounter_id': encounterId,
          'patient_id': patientId,
          'issued_at': now,
          'status': 'draft',
          'notes': notes,
          'doctor_id': currentUserId,
          'items': rawItems,
        },
      );
    });
    updated();
    return id;
  }

  void signPrescription(String id) {
    require('prescriptions', 'sign');
    database.transaction(() {
      database.execute("UPDATE prescriptions SET status='signed',signed_at=? WHERE id=? AND status='draft'", [now, id]);
      audit('prescription.sign', id);
      enqueueOperation(
        entity: 'prescription',
        entityId: id,
        action: 'sign',
        payload: {'id': id, 'status': 'signed', 'signed_at': now},
      );
    });
    updated();
  }

  // ------------------------------------------------------------------ dental

  List<DentalFinding> findings(String patientId) {
    require('dental', 'view');
    return database.query("SELECT * FROM dental_findings WHERE patient_id=? AND status!='deleted' ORDER BY created_at DESC", [patientId]).map(DentalFinding.fromRow).toList();
  }

  void deleteFinding(String id, {required String reason}) {
    require('dental', 'edit');
    if (reason.trim().isEmpty) throw ArgumentError('سبب تصحيح الكشف مطلوب');
    database.transaction(() {
      database.execute("UPDATE dental_findings SET status='deleted' WHERE id=?", [id]);
      audit('dental.finding.delete', id, details: 'reason=${reason.trim()}');
      enqueueOperation(entity: 'dental_finding', entityId: id, action: 'update',
        payload: {'id': id, 'status': 'deleted', 'correction_reason': reason.trim()});
    });
    updated();
  }

  void clearToothFindings({required String patientId, required int tooth, required String reason}) {
    require('dental', 'edit');
    if (reason.trim().isEmpty) throw ArgumentError('سبب تصحيح الكشوف مطلوب');
    final rows = database.query("SELECT id FROM dental_findings WHERE patient_id=? AND tooth=? AND status!='deleted'", [patientId, tooth]);
    database.transaction(() {
      for (final r in rows) {
        final id = r['id'] as String;
        database.execute("UPDATE dental_findings SET status='deleted' WHERE id=?", [id]);
        audit('dental.finding.delete', id, details: 'reason=${reason.trim()}');
        enqueueOperation(entity: 'dental_finding', entityId: id, action: 'update',
          payload: {'id': id, 'status': 'deleted', 'correction_reason': reason.trim()});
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

  String addProcedure({
    required String patientId,
    required int tooth,
    required String surface,
    required String procedureName,
    String status = 'planned',
    int priceMinor = 0,
    String notes = '',
    String encounterId = '',
    String attachmentId = '',
    String addonName = '',
    int addonPriceMinor = 0,
    String labOrderId = '',
  }) {
    return addProcedures(
      patientId: patientId,
      teeth: [tooth],
      surface: surface,
      procedureName: procedureName,
      status: status,
      priceMinor: priceMinor,
      notes: notes,
      encounterId: encounterId,
      attachmentId: attachmentId,
      addonName: addonName,
      addonPriceMinor: addonPriceMinor,
      labOrderId: labOrderId,
    ).single;
  }

  List<String> addProcedures({
    required String patientId,
    required List<int> teeth,
    required String surface,
    required String procedureName,
    String status = 'planned',
    int priceMinor = 0,
    String notes = '',
    String encounterId = '',
    String attachmentId = '',
    String addonName = '',
    int addonPriceMinor = 0,
    String labOrderId = '',
  }) {
    require('dental', 'edit');
    if (teeth.isEmpty) throw ArgumentError('يجب تحديد سن واحد على الأقل');
    for (final t in teeth) {
      if (!DentalRules.valid(t)) throw ArgumentError('رقم سن غير صالح ($t)');
    }
    if (procedureName.trim().isEmpty) throw ArgumentError('اسم الإجراء مطلوب');
    if (!const ['planned', 'in_progress', 'completed', 'cancelled'].contains(status)) throw ArgumentError('حالة غير صالحة');
    if (priceMinor < 0) throw ArgumentError('السعر لا يمكن أن يكون سالباً');
    final createdIds = <String>[];
    database.transaction(() {
      for (final tooth in teeth) {
        final id = newId;
        createdIds.add(id);
        database.execute(
          'INSERT INTO dental_procedures(id,patient_id,tooth,surface,procedure_name,status,price_minor,doctor_id,planned_at,completed_at,notes,encounter_id,attachment_id,created_at,addon_name,addon_price_minor,lab_order_id) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
          [id, patientId, tooth, surface, procedureName.trim(), status, priceMinor, currentUserId, now, status == 'completed' ? now : null, notes, encounterId, attachmentId, now, addonName, addonPriceMinor, labOrderId],
        );
        audit('dental.procedure', id, details: 'tooth=$tooth status=$status encounter=$encounterId addon=$addonName');
        enqueueOperation(entity: 'dental_procedure', entityId: id, action: 'insert', payload: {
          'id': id, 'patient_id': patientId, 'tooth': tooth, 'surface': surface,
          'procedure_name': procedureName.trim(), 'status': status, 'price_minor': priceMinor,
          'doctor_id': currentUserId, 'created_at': now, 'notes': notes,
          'encounter_id': encounterId, 'attachment_id': attachmentId,
          'addon_name': addonName, 'addon_price_minor': addonPriceMinor, 'lab_order_id': labOrderId,
        });
      }
    });
    updated();
    return createdIds;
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

  void deleteProcedure(String id, {required String reason}) {
    require('dental', 'edit');
    if (reason.trim().isEmpty) throw ArgumentError('سبب تصحيح الإجراء مطلوب');
    database.transaction(() {
      database.execute("UPDATE dental_procedures SET status='cancelled' WHERE id=?", [id]);
      audit('dental.procedure.delete', id, details: 'reason=${reason.trim()}');
      enqueueOperation(entity: 'dental_procedure', entityId: id, action: 'update', payload: {'id': id, 'status': 'cancelled'});
    });
    updated();
  }

  void clearToothProcedures({required String patientId, required int tooth, required String reason}) {
    require('dental', 'edit');
    if (reason.trim().isEmpty) throw ArgumentError('سبب تصحيح الإجراءات مطلوب');
    final rows = database.query("SELECT id FROM dental_procedures WHERE patient_id=? AND tooth=? AND status!='cancelled'", [patientId, tooth]);
    database.transaction(() {
      for (final r in rows) {
        final id = r['id'] as String;
        database.execute("UPDATE dental_procedures SET status='cancelled' WHERE id=?", [id]);
        audit('dental.procedure.delete', id, details: 'reason=${reason.trim()}');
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
    String procedureId = '',
  }) {
    require('billing', 'create');
    if (procedureId.isNotEmpty) {
      final rows = database.query('SELECT patient_id,tooth,procedure_name,price_minor,invoice_line_id FROM dental_procedures WHERE id=?', [procedureId]);
      if (rows.isEmpty) throw StateError('الإجراء السني غير موجود');
      final p = rows.single;
      if (p['patient_id'] != patientId || p['tooth'] != tooth ||
          p['procedure_name'] != procedureName || p['price_minor'] != priceMinor) {
        throw StateError('تفاصيل الفاتورة لا تطابق الإجراء السني المحفوظ');
      }
      if ((p['invoice_line_id'] as String).isNotEmpty) {
        throw StateError('الإجراء السني مرتبط بفاتورة مسبقاً');
      }
    }
    late Invoice invoice;
    database.transaction(() {
      invoice = createInvoice(
        patientId: patientId,
        lines: [InvoiceLineInput(description: 'معالجة سن $tooth — $procedureName', quantity: 1, unitMinor: priceMinor)],
        notes: notes.isNotEmpty ? notes : 'معالجة سن $tooth في عيادة الأسنان',
      );
      if (procedureId.isNotEmpty) {
        final line = database.query('SELECT id FROM invoice_lines WHERE invoice_id=?', [invoice.id]).single;
        database.execute('UPDATE dental_procedures SET invoice_line_id=? WHERE id=?', [line['id'], procedureId]);
        audit('dental.procedure.invoice_link', procedureId, details: 'invoice=${invoice.id} line=${line['id']}');
        enqueueOperation(entity: 'dental_procedure', entityId: procedureId, action: 'update',
          payload: {'id': procedureId, 'invoice_line_id': line['id']});
      }
    });
    return invoice;
  }

  String recordDentalTreatment({
    required String patientId,
    required int tooth,
    required String surface,
    required String procedureName,
    required int priceMinor,
    required bool invoiceRequested,
    String notes = '',
    String addonName = '',
    int addonPriceMinor = 0,
  }) {
    require('dental', 'edit');
    if (invoiceRequested && priceMinor > 0) require('billing', 'create');
    late String procedureId;
    database.transaction(() {
      procedureId = addProcedure(patientId: patientId, tooth: tooth, surface: surface,
        procedureName: procedureName, status: 'completed', priceMinor: priceMinor,
        notes: notes, addonName: addonName, addonPriceMinor: addonPriceMinor);
      if (invoiceRequested && priceMinor > 0) {
        billDentalProcedure(patientId: patientId, tooth: tooth,
          procedureName: procedureName, priceMinor: priceMinor,
          notes: notes, procedureId: procedureId);
      }
    });
    return procedureId;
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

  // ------------------------------------------------------------------ dental lab orders (REQ-DENT-004)

  List<DentalLabOrder> dentalLabOrders({String patientId = '', int? tooth, String status = '', String labName = ''}) {
    require('dental', 'view');
    final where = <String>[];
    final params = <Object?>[];
    if (patientId.isNotEmpty) {
      where.add('o.patient_id=?');
      params.add(patientId);
    }
    if (tooth != null) {
      where.add('o.tooth=?');
      params.add(tooth);
    }
    if (status.isNotEmpty) {
      where.add('o.status=?');
      params.add(status);
    }
    if (labName.isNotEmpty) {
      where.add('o.lab_name LIKE ?');
      params.add('%$labName%');
    }
    final rows = database.query(
      'SELECT o.*,p.name AS patient_name FROM dental_lab_orders o '
      'JOIN patients p ON p.id=o.patient_id '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')} '}ORDER BY o.created_at DESC',
      params,
    );
    return rows.map(DentalLabOrder.fromRow).toList();
  }

  DentalLabOrder addDentalLabOrder({
    required String patientId,
    required int tooth,
    String procedureId = '',
    required String labName,
    required String workType,
    String shade = '',
    String notes = '',
    int costMinor = 0,
    DateTime? expectedAt,
  }) {
    require('dental', 'edit');
    if (labName.trim().isEmpty) throw ArgumentError('اسم المخبر مطلوب');
    if (workType.trim().isEmpty) throw ArgumentError('نوع العمل السني مطلوب');
    final id = newId;
    final expAt = expectedAt?.toUtc().toIso8601String();
    database.transaction(() {
      database.execute(
        'INSERT INTO dental_lab_orders(id,patient_id,tooth,procedure_id,lab_name,work_type,shade,notes,cost_minor,sent_at,expected_at,status,created_by,created_at) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        [id, patientId, tooth, procedureId, labName.trim(), workType.trim(), shade.trim(), notes.trim(), costMinor, now, expAt, 'sent', currentUserId, now],
      );
      if (procedureId.isNotEmpty) {
        database.execute('UPDATE dental_procedures SET lab_order_id=? WHERE id=?', [id, procedureId]);
      }
      // If there is an associated lab cost, log it as a clinic expense
      if (costMinor > 0 && can('profits', 'create')) {
        final expId = newId;
        database.execute(
          'INSERT INTO expenses(id,category,description,amount_minor,incurred_at,created_by,created_at,vendor,invoice_no) VALUES(?,?,?,?,?,?,?,?,?)',
          [expId, 'lab_fees', 'أجور مخبر سن $tooth — $workType', costMinor, now, currentUserId, now, labName.trim(), 'LAB-$id'],
        );
      }
      audit('dental.lab_order.create', id, details: 'lab=$labName tooth=$tooth work=$workType cost=$costMinor');
      enqueueOperation(entity: 'dental_lab_order', entityId: id, action: 'insert', payload: {
        'id': id, 'patient_id': patientId, 'tooth': tooth, 'procedure_id': procedureId,
        'lab_name': labName.trim(), 'work_type': workType.trim(), 'shade': shade.trim(),
        'notes': notes.trim(), 'cost_minor': costMinor, 'sent_at': now, 'expected_at': expAt,
        'status': 'sent', 'created_by': currentUserId, 'created_at': now,
      });
    });
    updated();
    return dentalLabOrders().firstWhere((o) => o.id == id);
  }

  void updateDentalLabOrderStatus(String id, String status, {DateTime? receivedAt, int? finalCostMinor}) {
    require('dental', 'edit');
    if (!const ['sent', 'in_progress', 'received', 'fitted', 'cancelled'].contains(status)) {
      throw ArgumentError('حالة غير صالحة لمعاملة المخبر');
    }
    database.transaction(() {
      // Fitting must not overwrite the date the work was received from the lab.
      final rec = status == 'received' ? (receivedAt ?? DateTime.now()).toUtc().toIso8601String() : null;
      final keepReceived = status == 'fitted';
      if (keepReceived) {
        database.execute('UPDATE dental_lab_orders SET status=?,received_at=COALESCE(received_at,?) WHERE id=?', [status, (receivedAt ?? DateTime.now()).toUtc().toIso8601String(), id]);
        if (finalCostMinor != null) database.execute('UPDATE dental_lab_orders SET cost_minor=? WHERE id=?', [finalCostMinor, id]);
      } else if (finalCostMinor != null) {
        database.execute('UPDATE dental_lab_orders SET status=?,received_at=?,cost_minor=? WHERE id=?', [status, rec, finalCostMinor, id]);
      } else {
        database.execute('UPDATE dental_lab_orders SET status=?,received_at=? WHERE id=?', [status, rec, id]);
      }
      audit('dental.lab_order.status', id, details: status);
      enqueueOperation(entity: 'dental_lab_order', entityId: id, action: 'update', payload: {'id': id, 'status': status});
    });
    updated();
  }

  void deleteDentalLabOrder(String id) {
    require('dental', 'edit');
    database.transaction(() {
      database.execute("UPDATE dental_lab_orders SET status='cancelled' WHERE id=?", [id]);
      audit('dental.lab_order.delete', id);
      enqueueOperation(entity: 'dental_lab_order', entityId: id, action: 'update', payload: {'id': id, 'status': 'cancelled'});
    });
    updated();
  }

  // ------------------------------------------------------------------ procedure consumables (REQ-DENT-005)

  List<ProcedureConsumable> procedureConsumables({required String patientId, int? tooth, String? procedureId}) {
    require('dental', 'view');
    final where = <String>['patient_id=?'];
    final params = <Object?>[patientId];
    if (tooth != null) {
      where.add('tooth=?');
      params.add(tooth);
    }
    if (procedureId != null && procedureId.isNotEmpty) {
      where.add('procedure_id=?');
      params.add(procedureId);
    }
    final rows = database.query(
      'SELECT * FROM procedure_consumables WHERE ${where.join(' AND ')} ORDER BY created_at DESC',
      params,
    );
    return rows.map(ProcedureConsumable.fromRow).toList();
  }

  ProcedureConsumable addProcedureConsumable({
    required String patientId,
    String procedureId = '',
    required int tooth,
    required String materialName,
    double qty = 1.0,
    String unit = 'قطعة',
    int costMinor = 0,
  }) {
    require('dental', 'edit');
    if (materialName.trim().isEmpty) throw ArgumentError('اسم المادة المستهلكة مطلوب');
    final id = newId;
    database.transaction(() {
      database.execute(
        'INSERT INTO procedure_consumables(id,procedure_id,patient_id,tooth,material_name,qty,unit,cost_minor,created_at,created_by) VALUES(?,?,?,?,?,?,?,?,?,?)',
        [id, procedureId, patientId, tooth, materialName.trim(), qty, unit.trim(), costMinor, now, currentUserId],
      );
      audit('dental.consumable.add', id, details: 'tooth=$tooth material=$materialName cost=$costMinor');
      enqueueOperation(entity: 'procedure_consumable', entityId: id, action: 'insert', payload: {
        'id': id, 'procedure_id': procedureId, 'patient_id': patientId, 'tooth': tooth,
        'material_name': materialName.trim(), 'qty': qty, 'unit': unit.trim(), 'cost_minor': costMinor,
        'created_at': now, 'created_by': currentUserId,
      });
    });
    updated();
    return procedureConsumables(patientId: patientId).firstWhere((c) => c.id == id);
  }

  void deleteProcedureConsumable(String id) {
    require('dental', 'edit');
    database.transaction(() {
      database.execute('DELETE FROM procedure_consumables WHERE id=?', [id]);
      audit('dental.consumable.delete', id);
      enqueueOperation(entity: 'procedure_consumable', entityId: id, action: 'delete', payload: {'id': id});
    });
    updated();
  }

  ({int revenueMinor, int labCostMinor, int consumablesCostMinor, int netProfitMinor}) calculateToothProfitability({
    required String patientId,
    required int tooth,
  }) {
    final procs = procedures(patientId).where((p) => p.tooth == tooth && p.status != 'cancelled');
    final revenue = procs.fold<int>(0, (s, p) => s + p.priceMinor);

    final labs = dentalLabOrders(patientId: patientId).where((o) => o.tooth == tooth && o.status != 'cancelled');
    final labCost = labs.fold<int>(0, (s, o) => s + o.costMinor);

    final mats = procedureConsumables(patientId: patientId, tooth: tooth);
    final matCost = mats.fold<int>(0, (s, m) => s + m.costMinor);

    final net = revenue - labCost - matCost;
    return (
      revenueMinor: revenue,
      labCostMinor: labCost,
      consumablesCostMinor: matCost,
      netProfitMinor: net,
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
      final respRow = database.query('SELECT * FROM clinical_form_responses WHERE id=?', [id]).first;
      enqueueOperation(
        entity: 'form_response',
        entityId: id,
        action: 'insert',
        baseVersion: 1,
        payload: Map<String, Object?>.from(respRow),
      );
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
      final respRow = database.query('SELECT * FROM clinical_form_responses WHERE id=?', [responseId]).first;
      enqueueOperation(
        entity: 'form_response',
        entityId: responseId,
        action: 'update',
        payload: {'id': responseId, 'answers_json': answersJson, 'updated_at': respRow['updated_at']},
      );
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
      final respRow = database.query('SELECT * FROM clinical_form_responses WHERE id=?', [responseId]).first;
      enqueueOperation(
        entity: 'form_response',
        entityId: responseId,
        action: 'sign',
        payload: {'id': responseId, 'status': 'completed', 'signed_at': respRow['signed_at'],
          'doctor_id': currentUserId, 'updated_at': respRow['updated_at']},
      );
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

void _movePatientRelations(ClinicDatabase database, String primaryId, String duplicateId) {
  final tables = database.query(
    "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'",
  );
  for (final tableRow in tables) {
    final table = tableRow['name'] as String;
    if (!RegExp(r'^[A-Za-z_][A-Za-z_0-9]*$').hasMatch(table)) {
      throw StateError('اسم جدول غير صالح أثناء الدمج');
    }
    if (table == 'patients') {
      continue;
    }
    final columns = database.query('PRAGMA table_info("$table")');
    if (!columns.any((column) => column['name'] == 'patient_id')) {
      continue;
    }
    if (table == 'patient_history' && database.query(
      'SELECT 1 FROM patient_history WHERE patient_id=?', [primaryId],
    ).isNotEmpty) {
      continue;
    }
    database.execute('UPDATE "$table" SET patient_id=? WHERE patient_id=?',
      [primaryId, duplicateId]);
  }
}
