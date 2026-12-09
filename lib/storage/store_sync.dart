part of 'clinic_store.dart';

/// Result of feeding one remote envelope into the replication engine.
enum SyncOutcome { applied, duplicate, rejected, conflict }

class SyncApplyResult {
  const SyncApplyResult(
    this.outcome,
    this.opId, {
    this.reason = '',
    this.sequence,
  });
  final SyncOutcome outcome;
  final String opId;
  final String reason;
  final int? sequence;

  bool get ok =>
      outcome == SyncOutcome.applied || outcome == SyncOutcome.duplicate;
}

/// LAN replication: trust, scoped signed envelopes, idempotent apply, conflict queue.
extension ClinicStoreSync on ClinicStore {
  static const _clinicalAggregates = <String>{
    'encounter',
    'encounter_amendment',
    'dental_finding',
    'dental_procedure',
    'dental_lab_order',
    'procedure_consumable',
    'orthopedic_bone',
    'orthopedic_procedure',
    'orthopedic_consumable',
    'prescription',
    'patient_allergy',
    'patient_condition',
    'patient_medication',
    'patient_history',
    'form_response',
    'attachment',
  };

  static const _syncTables = <String, String>{
    'patient': 'patients',
    'appointment': 'appointments',
    'encounter': 'encounters',
    'encounter_amendment': 'encounter_amendments',
    'dental_finding': 'dental_findings',
    'dental_procedure': 'dental_procedures',
    'dental_lab_order': 'dental_lab_orders',
    'procedure_consumable': 'procedure_consumables',
    'orthopedic_bone': 'orthopedic_bones',
    'orthopedic_procedure': 'orthopedic_procedures',
    'orthopedic_consumable': 'orthopedic_consumables',
    'prescription': 'prescriptions',
    'invoice': 'invoices',
    'payment': 'payments',
    'refund': 'refunds',
    'service': 'service_catalog',
    'expense': 'expenses',
    'user': 'users',
    'device': 'devices',
    'patient_allergy': 'patient_allergies',
    'patient_condition': 'patient_conditions',
    'patient_medication': 'patient_medications',
    'patient_history': 'patient_history',
    'waiting_queue': 'waiting_queue',
    'cash_shift': 'cash_shifts',
    'form_response': 'clinical_form_responses',
  };

  bool get hasPendingOutbox => database
      .query(
        "SELECT 1 FROM outbox WHERE delivery_state IN ('pending','failed') LIMIT 1",
      )
      .isNotEmpty;

  // ------------------------------------------------------------------ trust

  bool isDeviceTrusted(String deviceId) {
    if (deviceId == identity.deviceId) return true;
    final revoked = database.query(
      'SELECT 1 FROM device_revocations WHERE device_id=?',
      [deviceId],
    );
    if (revoked.isNotEmpty) return false;
    final rows = database.query(
      "SELECT status FROM devices WHERE id=? AND status='active'",
      [deviceId],
    );
    return rows.isNotEmpty;
  }

  String? devicePublicKey(String deviceId) {
    final rows = database.query('SELECT public_key FROM devices WHERE id=?', [
      deviceId,
    ]);
    return rows.isEmpty ? null : rows.first['public_key'] as String;
  }

  bool deviceClinicalAccess(String deviceId) {
    final rows = database.query(
      'SELECT clinical_access FROM devices WHERE id=?',
      [deviceId],
    );
    return rows.isEmpty ? false : rows.first['clinical_access'] == 1;
  }

  void setDeviceClinicalAccess(String deviceId, bool allowed) {
    require('licensing', 'edit');
    if (!isOwner) {
      throw StateError('نطاق المزامنة السريرية من صلاحية المالك فقط');
    }
    if (deviceId == identity.deviceId) {
      throw StateError('لا يمكن تقييد الجهاز الحالي');
    }
    database.transaction(() {
      database.execute('UPDATE devices SET clinical_access=? WHERE id=?', [
        allowed ? 1 : 0,
        deviceId,
      ]);
      audit(
        'device.scope',
        deviceId,
        details: 'clinical_access=${allowed ? 1 : 0}',
      );
    });
    updated();
  }

  List<Map<String, Object?>> get deviceRevocations => database.query(
    'SELECT * FROM device_revocations ORDER BY revoked_at DESC',
  );

  /// Registers an inbound pairing advertisement. Approval stays an owner action.
  Map<String, Object?> createPairingRequest({
    required String deviceId,
    required String name,
    required String platform,
    required String publicKey,
    required String xPublicKey,
    required String fingerprint,
    required String code,
  }) {
    if (!syncEnabled) throw StateError('المزامنة غير مفعلة على هذا الجهاز');
    if (deviceId == identity.deviceId) {
      throw StateError('لا يمكن اقتران الجهاز بنفسه');
    }
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      throw ArgumentError('رمز الاقتران يجب أن يكون 6 أرقام');
    }
    final revoked = database.query(
      'SELECT 1 FROM device_revocations WHERE device_id=?',
      [deviceId],
    );
    if (revoked.isNotEmpty) {
      throw StateError(
        'هذا الجهاز ملغى؛ لا يمكن إعادة اقترانه دون موافقة المالك',
      );
    }
    final id = newId;
    final expires = DateTime.now()
        .toUtc()
        .add(const Duration(minutes: 10))
        .toIso8601String();
    database.transaction(() {
      database.execute(
        "UPDATE pairing_requests SET status='expired' WHERE device_id=? AND status='pending'",
        [deviceId],
      );
      database.execute(
        'INSERT INTO pairing_requests(id,device_id,name,platform,public_key,x_public_key,fingerprint,code,created_at,expires_at,status) '
        "VALUES(?,?,?,?,?,?,?,?,?,?,'pending')",
        [
          id,
          deviceId,
          name,
          platform,
          publicKey,
          xPublicKey,
          fingerprint,
          code,
          now,
          expires,
        ],
      );
      audit(
        'device.pairing.request',
        deviceId,
        details: 'fingerprint=$fingerprint',
      );
    });
    updated();
    return {
      'id': id,
      'device_id': deviceId,
      'fingerprint': fingerprint,
      'expires_at': expires,
    };
  }

  // ------------------------------------------------------------------ outgoing

  int get logHeadSequence {
    final rows = database.query(
      'SELECT COALESCE(MAX(sequence),0) AS s FROM sync_log',
    );
    return rows.first['s'] as int;
  }

  int peerAckSequence(String deviceId) {
    final rows = database.query(
      'SELECT last_ack_sequence FROM sync_peer_state WHERE device_id=?',
      [deviceId],
    );
    return rows.isEmpty ? 0 : rows.first['last_ack_sequence'] as int;
  }

  void acknowledgePeer(String deviceId, int sequence) {
    final head = logHeadSequence;
    if (sequence < 0 || sequence > head) {
      recordSyncEvent(
        direction: 'in',
        deviceId: deviceId,
        detail: 'rejected ack sequence=$sequence head=$head',
      );
      throw StateError('مؤشر ACK خارج نطاق سجل المزامنة');
    }
    database.execute(
      'INSERT INTO sync_peer_state(device_id,last_ack_sequence,policy_version,schema_version,last_seen) VALUES(?,?,?,?,?) '
      'ON CONFLICT(device_id) DO UPDATE SET last_ack_sequence=MAX(last_ack_sequence,excluded.last_ack_sequence),'
      'policy_version=excluded.policy_version,schema_version=excluded.schema_version,last_seen=excluded.last_seen',
      [
        deviceId,
        sequence,
        policyVersion,
        ClinicDatabase.latestSchemaVersion,
        now,
      ],
    );
    database.execute('UPDATE devices SET last_seen=? WHERE id=?', [
      now,
      deviceId,
    ]);
  }

  /// How much of a peer's log this device has already applied (survives restarts).
  int peerInboundSequence(String deviceId) {
    final rows = database.query(
      'SELECT inbound_sequence FROM sync_peer_state WHERE device_id=?',
      [deviceId],
    );
    return rows.isEmpty ? 0 : rows.first['inbound_sequence'] as int;
  }

  void recordInboundSequence(String deviceId, int sequence) {
    if (sequence <= 0) return;
    database.execute(
      'INSERT INTO sync_peer_state(device_id,inbound_sequence,last_seen) VALUES(?,?,?) '
      'ON CONFLICT(device_id) DO UPDATE SET inbound_sequence=MAX(inbound_sequence,excluded.inbound_sequence),last_seen=excluded.last_seen',
      [deviceId, sequence, now],
    );
  }

  // ------------------------------------------------------------------ attachment transfers

  String startTransfer({
    required String attachmentId,
    required String peerDeviceId,
    required String direction,
    required int totalBytes,
    required String sha256,
    int chunkSize = 262144,
  }) {
    final existing = database.query(
      "SELECT id,state,transferred_bytes FROM sync_transfers WHERE attachment_id=? AND peer_device_id=? AND direction=? AND state IN ('queued','transferring','paused')",
      [attachmentId, peerDeviceId, direction],
    );
    if (existing.isNotEmpty) return existing.first['id'] as String;
    final id = newId;
    database.execute(
      "INSERT INTO sync_transfers(id,attachment_id,peer_device_id,direction,total_bytes,chunk_size,state,sha256,updated_at) VALUES(?,?,?,?,?,?,'queued',?,?)",
      [
        id,
        attachmentId,
        peerDeviceId,
        direction,
        totalBytes,
        chunkSize,
        sha256,
        now,
      ],
    );
    return id;
  }

  void updateTransfer(
    String id, {
    int? transferredBytes,
    String? state,
    String? error,
  }) {
    final rows = database.query(
      'SELECT transferred_bytes FROM sync_transfers WHERE id=?',
      [id],
    );
    if (rows.isEmpty) return;
    final bytes = transferredBytes ?? rows.first['transferred_bytes'] as int;
    database.execute(
      'UPDATE sync_transfers SET transferred_bytes=?,state=COALESCE(?,state),error=?,updated_at=? WHERE id=?',
      [bytes, state, error ?? '', now, id],
    );
  }

  /// Offer metadata of an in-flight inbound transfer, so a restart can resume the same file.
  void setTransferMeta(String id, String json) {
    database.execute(
      'UPDATE sync_transfers SET meta=?,updated_at=? WHERE id=?',
      [json, now, id],
    );
  }

  String? transferMeta(String attachmentId) {
    final rows = database.query(
      "SELECT meta FROM sync_transfers WHERE attachment_id=? AND direction='in' AND state IN ('transferring','paused') "
      'ORDER BY updated_at DESC LIMIT 1',
      [attachmentId],
    );
    if (rows.isEmpty) return null;
    final meta = rows.first['meta'] as String;
    return meta.isEmpty ? null : meta;
  }

  Map<String, Object?>? transferById(String id) {
    final rows = database.query('SELECT * FROM sync_transfers WHERE id=?', [
      id,
    ]);
    return rows.isEmpty ? null : rows.first;
  }

  List<Map<String, Object?>> transfers({
    String? peerDeviceId,
    String? state,
    int limit = 100,
  }) {
    final where = <String>[];
    final args = <Object?>[];
    if (peerDeviceId != null) {
      where.add('peer_device_id=?');
      args.add(peerDeviceId);
    }
    if (state != null) {
      where.add('state=?');
      args.add(state);
    }
    args.add(limit);
    return database.query(
      'SELECT * FROM sync_transfers ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} ORDER BY updated_at DESC LIMIT ?',
      args,
    );
  }

  /// Signed envelopes a peer has not acknowledged yet, filtered by its clinical scope.
  Future<List<Map<String, Object?>>> replayLog({
    required String peerDeviceId,
    int? afterSequence,
    int limit = 200,
  }) async {
    if (!isDeviceTrusted(peerDeviceId)) throw StateError('الجهاز غير موثوق');
    final safeLimit = limit.clamp(1, 200);
    // A device that only ever serves peers must still publish its own operations.
    await sealPendingOperations();
    final from = afterSequence ?? peerAckSequence(peerDeviceId);
    final rows = database.query(
      'SELECT sequence,envelope FROM sync_log WHERE sequence>? ORDER BY sequence LIMIT ?',
      [from, safeLimit],
    );
    final clinical = deviceClinicalAccess(peerDeviceId);
    final out = <Map<String, Object?>>[];
    for (final r in rows) {
      final envelope =
          jsonDecode(r['envelope'] as String) as Map<String, Object?>;
      if ((envelope['origin_device_id'] as String?) == peerDeviceId) {
        // A peer already holds what it produced; echoing it back would be rejected as a relay mismatch.
        acknowledgePeer(peerDeviceId, r['sequence'] as int);
        continue;
      }
      final scoped = await _scopeForPeer(
        envelope,
        clinical: clinical,
        peerDeviceId: peerDeviceId,
      );
      if (scoped == null) {
        // Withheld payloads must not stall the peer's cursor.
        acknowledgePeer(peerDeviceId, r['sequence'] as int);
        continue;
      }
      out.add({...scoped, '_sequence': r['sequence']});
    }
    return out;
  }

  /// Local operations still awaiting delivery. Sealing is idempotent.
  Future<List<Map<String, Object?>>> pendingEnvelopes({
    String? peerDeviceId,
    int limit = 200,
  }) async {
    await sealPendingOperations();
    final clinical = peerDeviceId == null
        ? true
        : deviceClinicalAccess(peerDeviceId);
    final rows = database.query(
      "SELECT id,payload,signature FROM outbox WHERE delivery_state IN ('pending','failed') AND signature!='' ORDER BY created_at LIMIT ?",
      [limit],
    );
    final out = <Map<String, Object?>>[];
    for (final r in rows) {
      final envelope =
          jsonDecode(r['payload'] as String) as Map<String, Object?>;
      final scoped = await _scopeForPeer(
        {...envelope, 'signature': r['signature']},
        clinical: clinical,
        peerDeviceId: peerDeviceId ?? '',
      );
      if (scoped == null) continue;
      out.add(scoped);
    }
    return out;
  }

  /// Returns null when the aggregate must never reach this peer, or a redacted copy.
  Future<Map<String, Object?>?> _scopeForPeer(
    Map<String, Object?> envelope, {
    required bool clinical,
    required String peerDeviceId,
  }) async {
    final type = envelope['aggregate_type'] as String? ?? '';
    final payload = Map<String, Object?>.from(
      envelope['payload'] as Map<String, Object?>? ?? {},
    );
    var redacted = false;

    // Password credentials must never be broadcast to peer devices
    if (type == 'user') {
      for (final k in const ['pass_hash', 'pass_salt', 'pass_iterations']) {
        if (payload.containsKey(k)) {
          payload.remove(k);
          redacted = true;
        }
      }
    }

    if (!clinical) {
      if (_clinicalAggregates.contains(type)) return null;
      if (type == 'patient') {
        for (final k in const ['allergies', 'history', 'blood_type', 'notes']) {
          if ((payload[k]?.toString() ?? '').isNotEmpty) {
            payload[k] = '';
            redacted = true;
          }
        }
      }
    }

    if (!redacted) return envelope;
    // The original signature covers the redacted fields, so a redacted copy is re-issued
    // and signed by this device instead of forwarding a signature that cannot verify.
    final sourceOpId = envelope['op_id'] as String? ?? '';
    final digest = await Sha256().hash(
      utf8.encode('$sourceOpId|$peerDeviceId|redacted'),
    );
    final derived = Map<String, Object?>.from(envelope)
      ..remove('signature')
      ..remove('_sequence')
      ..['op_id'] = 'r${hexEncode(digest.bytes).substring(0, 31)}'
      ..['origin_device_id'] = identity.deviceId
      ..['derived_from'] = sourceOpId
      ..['payload'] = payload;
    final signature = await identity.sign(utf8.encode(canonicalJson(derived)));
    return {...derived, 'signature': signature};
  }

  // ------------------------------------------------------------------ incoming

  Future<SyncApplyResult> receiveEnvelope(
    Map<String, Object?> wire, {
    String? transportDeviceId,
  }) async {
    final opId = (wire['op_id'] as String?) ?? '';
    if (opId.isEmpty) {
      return SyncApplyResult(
        SyncOutcome.rejected,
        opId,
        reason: 'معرّف العملية مفقود',
      );
    }

    final seen = database.query(
      'SELECT result FROM inbox_operations WHERE op_id=?',
      [opId],
    );
    // A rejection may be transient (device not yet approved), so only terminal results short-circuit.
    if (seen.isNotEmpty && seen.first['result'] != 'rejected') {
      return SyncApplyResult(SyncOutcome.duplicate, opId);
    }

    void reject(String reason) {
      database.execute(
        'INSERT INTO inbox_operations(op_id,device_id,received_at,result,rejection_reason) VALUES(?,?,?,?,?) '
        'ON CONFLICT(op_id) DO UPDATE SET received_at=excluded.received_at,result=excluded.result,rejection_reason=excluded.rejection_reason',
        [opId, transportDeviceId ?? '', now, 'rejected', reason],
      );
      recordSyncEvent(
        direction: 'in',
        deviceId: transportDeviceId ?? '',
        detail: 'rejected $opId: $reason',
      );
    }

    if (wire['protocol_version'] != ClinicStore.protocolVersion) {
      reject('إصدار بروتوكول غير مدعوم');
      return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'protocol');
    }
    if (wire['clinic_id'] != clinicId) {
      reject('معرّف العيادة غير مطابق');
      return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'clinic');
    }
    final schemaVersion = (wire['schema_version'] as num?)?.toInt() ?? 0;
    if (schemaVersion != ClinicDatabase.latestSchemaVersion) {
      reject('إصدار مخطط غير متطابق مع هذا الجهاز');
      return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'schema');
    }
    final origin = (wire['origin_device_id'] as String?) ?? '';
    if (transportDeviceId != null && transportDeviceId != origin) {
      reject('الجهاز الناقل لا يطابق مصدر العملية');
      return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'origin');
    }
    if (!isDeviceTrusted(origin)) {
      reject('جهاز غير موثوق أو ملغى');
      return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'untrusted');
    }
    final publicKey = devicePublicKey(origin);
    final signature = (wire['signature'] as String?) ?? '';
    if (publicKey == null || signature.isEmpty) {
      reject('توقيع أو مفتاح الجهاز مفقود');
      return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'signature');
    }
    final unsigned = Map<String, Object?>.from(wire)
      ..remove('signature')
      ..remove('_sequence');
    final valid = await DeviceIdentity.verify(
      publicKeyBase64: publicKey,
      bytes: utf8.encode(canonicalJson(unsigned)),
      signatureBase64: signature,
    );
    if (!valid) {
      reject('التوقيع غير صالح');
      return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'signature');
    }

    final type = (wire['aggregate_type'] as String?) ?? '';
    final action = (wire['action'] as String?) ?? '';
    final entityId = (wire['aggregate_id'] as String?) ?? '';
    final actorId = (wire['actor_user_id'] as String?) ?? '';
    final baseVersion = (wire['base_version'] as num?)?.toInt() ?? 0;
    final payload = Map<String, Object?>.from(
      wire['payload'] as Map<String, Object?>? ?? {},
    );
    final epoch = (wire['coordinator_epoch'] as num?)?.toInt() ?? 0;

    // Reject empty actor or unauthorized transmission
    if (actorId.isEmpty) {
      reject('معرّف فاعل العملية (actor_user_id) مفقود؛ تم رفض العملية');
      return SyncApplyResult(
        SyncOutcome.rejected,
        opId,
        reason: 'missing_actor',
      );
    }

    // Inbound clinical scope enforcement
    final originClinical = deviceClinicalAccess(origin);
    if (!originClinical && _clinicalAggregates.contains(type)) {
      reject('الجهاز الناقل لا يملك نطاق الوصول السريري');
      return SyncApplyResult(
        SyncOutcome.rejected,
        opId,
        reason: 'clinical_scope_denied',
      );
    }

    // Fencing: a deposed coordinator must not keep committing after a new term (REQ-SYN-011).
    if (epoch > 0 && epoch < coordinatorEpoch && type != 'coordinator') {
      reject('حقبة منسق قديمة؛ الجهاز الناقل معزول');
      return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'epoch');
    }

    if (type == 'permission_policy') {
      return _applyPermissionPolicy(wire, opId, actorId, payload, reject);
    }
    if (type == 'coordinator') {
      return _applyCoordinatorElection(
        wire,
        opId,
        actorId,
        payload,
        epoch,
        reject,
      );
    }
    if (type == 'commit') {
      return _applyCommitConfirmation(wire, opId, payload, reject);
    }
    final incomingPolicy = (wire['policy_version'] as num?)?.toInt() ?? 0;
    if (incomingPolicy != policyVersion) {
      reject('إصدار سياسة الصلاحيات غير مطابق');
      return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'policy_version');
    }
    if (type == 'patient_merge') {
      final primaryId = payload['primary_id'] as String? ?? '';
      final duplicateId = payload['duplicate_id'] as String? ?? '';
      if (!can('patients', 'edit', userId: actorId) ||
          !can('encounters', 'edit', userId: actorId)) {
        reject('الفاعل غير مخوّل بدمج الملفات الطبية');
        return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'actor_forbidden');
      }
      if (primaryId.isEmpty || duplicateId.isEmpty || primaryId == duplicateId ||
          entityId != duplicateId) {
        reject('معرّفات دمج المرضى غير صالحة');
        return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'merge_ids');
      }
      final primaryRows = database.query('SELECT * FROM patients WHERE id=?', [primaryId]);
      final duplicateRows = database.query('SELECT * FROM patients WHERE id=?', [duplicateId]);
      if (primaryRows.isEmpty || duplicateRows.isEmpty) {
        reject('ملفات الدمج لم تصل بعد');
        return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'merge_missing');
      }
      final primary = primaryRows.single;
      final duplicate = duplicateRows.single;
      if (duplicate['merged_into'] == primaryId) {
        return _recordAdminApply(wire, opId, () {}, 'merge already applied', result: 'duplicate');
      }
      if (duplicate['merged_into'] != '' || primary['merged_into'] != '' ||
          duplicate['version'] != payload['duplicate_version'] ||
          primary['version'] != payload['primary_version']) {
        reject('تعارض إصدار أو وجهة دمج المرضى');
        return SyncApplyResult(SyncOutcome.conflict, opId, reason: 'merge_conflict');
      }
      return _recordAdminApply(wire, opId, () {
        _movePatientRelations(database, primaryId, duplicateId);
        for (final field in const ['allergies', 'history']) {
          if (primary[field] == '' && duplicate[field] != '') {
            database.execute('UPDATE patients SET $field=? WHERE id=?',
              [duplicate[field], primaryId]);
          }
        }
        database.execute(
          'UPDATE patients SET active=0,merged_into=?,updated_at=?,version=version+1 WHERE id=?',
          [primaryId, now, duplicateId],
        );
        if (database.query('PRAGMA foreign_key_check').isNotEmpty) {
          throw StateError('فشل سلامة العلاقات أثناء مزامنة الدمج');
        }
        audit('patient.merge.sync', primaryId, details: 'merged_duplicate=$duplicateId');
      }, 'patient merge $duplicateId into $primaryId');
    }
    final permission = switch (type) {
      'patient' => ('patients', action == 'insert' ? 'create' : 'edit'),
      'appointment' || 'waiting_queue' => ('appointments', action == 'insert' ? 'create' : 'edit'),
      'payment' => ('billing', action == 'insert' ? 'collect' : 'edit'),
      'expense' => ('profits', 'edit'),
      'service' => ('billing', 'edit'),
      'cash_shift' => ('billing', 'create'),
      'invoice' || 'refund' =>
        ('billing', action == 'insert' ? 'create' : 'edit'),
      'user' || 'device' => ('users', 'edit'),
      'encounter' => ('encounters', action == 'insert' ? 'create' : action == 'sign' ? 'sign' : 'edit'),
      'encounter_amendment' => ('encounters', 'sign'),
      'form_response' => ('encounters', action == 'insert' ? 'create' : action == 'sign' ? 'sign' : 'edit'),
      'patient_allergy' ||
      'patient_condition' || 'patient_medication' || 'patient_history' =>
        ('encounters', action == 'insert' ? 'create' : 'edit'),
      'prescription' => ('prescriptions', action == 'insert' ? 'create' : 'sign'),
      'dental_finding' || 'dental_procedure' || 'dental_lab_order' ||
      'procedure_consumable' => ('dental', 'edit'),
      'orthopedic_bone' || 'orthopedic_procedure' || 'orthopedic_consumable' =>
        ('orthopedics', action == 'insert' ? 'create' : 'edit'),
      _ => null,
    };
    if (permission == null || !can(permission.$1, permission.$2, userId: actorId)) {
      reject('المستخدم الذي أنشأ الحدث غير مخوّل لهذه العملية');
      return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'actor_forbidden');
    }
    if (type == 'encounter') {
      if (!const {'insert', 'update', 'sign'}.contains(action)) {
        reject('نوع عملية الزيارة غير مدعوم');
        return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'encounter_action');
      }
      if (action == 'insert' && (payload['doctor_id'] != actorId || payload['is_signed'] == 1)) {
        reject('هوية منشئ الزيارة أو حالة الاعتماد غير صالحة');
        return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'encounter_actor');
      }
      if (action == 'sign') {
        const signFields = {'id', 'is_signed', 'signed_at', 'signed_by', 'version'};
        final existing = database.query('SELECT is_signed,notes,diagnosis FROM encounters WHERE id=?', [entityId]);
        if (payload.keys.any((key) => !signFields.contains(key)) ||
            payload['is_signed'] != 1 || payload['signed_by'] != actorId ||
            payload['signed_at'] is! String || existing.isEmpty ||
            existing.single['is_signed'] == 1 ||
            ((existing.single['notes'] as String).trim().isEmpty &&
                (existing.single['diagnosis'] as String).trim().isEmpty)) {
          reject('اعتماد زيارة غير صالح أو موقّع باسم مستخدم آخر');
          return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'encounter_sign_state');
        }
      }
      if (action == 'update') {
        final existing = database.query('SELECT is_signed FROM encounters WHERE id=?', [entityId]);
        if (existing.isEmpty || existing.single['is_signed'] == 1 ||
            payload.keys.any((key) => !const {'id', 'complaint', 'notes', 'examination', 'diagnosis', 'plan', 'version'}.contains(key))) {
          reject('لا يجوز تعديل زيارة معتمدة أو حقول محمية');
          return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'encounter_immutable');
        }
      }
    }
    if (type == 'encounter_amendment' &&
        (action != 'insert' || payload['doctor_id'] != actorId ||
            (payload['reason']?.toString().trim().length ?? 0) < 5)) {
      reject('تصحيح الزيارة يحتاج توقيع الطبيب وسبباً موثقاً');
      return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'amendment_forbidden');
    }
    if (type == 'encounter_amendment') {
      if (payload['encounter_id'] is! String || (payload['encounter_id'] as String).isEmpty) {
        reject('معرّف الزيارة المصححة مفقود');
        return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'amendment_state');
      }
      final parent = database.query('SELECT is_signed FROM encounters WHERE id=?', [payload['encounter_id']]);
      if (parent.isEmpty || parent.single['is_signed'] != 1) {
        reject('تصحيح زيارة غير معتمدة');
        return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'amendment_state');
      }
    }
    if (type == 'form_response') {
      if (action == 'insert') {
        if (payload['doctor_id'] != actorId || payload['status'] != 'draft') {
          reject('منشئ النموذج أو حالته غير صالحين');
          return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'form_actor');
        }
      } else {
        final existing = database.query('SELECT status FROM clinical_form_responses WHERE id=?', [entityId]);
        if (existing.isEmpty || existing.single['status'] == 'completed') {
          reject('النموذج مفقود أو معتمد مسبقاً');
          return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'form_immutable');
        }
        if (action == 'update') {
          if (payload['answers_json'] is! String ||
              payload.keys.any((key) => !const {'id', 'answers_json', 'updated_at'}.contains(key))) {
            reject('تحديث النموذج يتضمن حقولاً محمية');
            return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'form_update_fields');
          }
        } else if (action == 'sign') {
          if (payload['status'] != 'completed' || payload['doctor_id'] != actorId ||
              payload['signed_at'] is! String ||
              payload.keys.any((key) => !const {'id', 'status', 'signed_at', 'doctor_id', 'updated_at'}.contains(key))) {
            reject('توقيع النموذج يتضمن هوية أو حقولاً غير صالحة');
            return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'form_sign_fields');
          }
        } else {
          reject('عملية النموذج غير مدعومة');
          return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'form_action');
        }
      }
    }
    if (type == 'prescription') {
      final validInsert = action == 'insert' && payload['status'] == 'draft' &&
          !payload.containsKey('signed_at');
      final validSign = action == 'sign' && payload['status'] == 'signed' &&
          payload['signed_at'] is String &&
          payload.keys.every((key) => const {'id', 'status', 'signed_at'}.contains(key));
      if (!validInsert && !validSign) {
        reject('عملية وصفة أو حقول توقيع غير صالحة');
        return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'prescription_action');
      }
      if (validSign) {
        final existing = database.query('SELECT status FROM prescriptions WHERE id=?', [entityId]);
        if (existing.isEmpty || existing.single['status'] != 'draft') {
          reject('لا يمكن توقيع وصفة غير موجودة أو غير مسودة');
          return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'prescription_state');
        }
      }
    }
    if (type == 'patient_allergy' ||
        type == 'patient_condition' || type == 'patient_medication') {
      if (action == 'insert') {
        final validState = switch (type) {
          'patient_allergy' => payload['active'] == 1 &&
              const {'yes', 'no', 'unknown'}.contains(payload['status']) &&
              (payload['substance']?.toString().trim().isNotEmpty ?? false),
          'patient_condition' =>
            const {'active', 'inactive', 'unknown'}.contains(payload['status']) &&
              (payload['name']?.toString().trim().isNotEmpty ?? false),
          _ => payload['active'] == 1 &&
              (payload['drug']?.toString().trim().isNotEmpty ?? false),
        };
        if (payload['recorded_by'] != actorId || !validState) {
          reject('منشئ السجل السريري أو حالته غير صالحين');
          return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'clinical_record_insert');
        }
      } else {
        final validAllergyRemoval = type == 'patient_allergy' &&
            action == 'delete' && payload['active'] == 0 &&
            payload.keys.every((key) => const {'id', 'active'}.contains(key));
        final validMedicationStop = type == 'patient_medication' &&
            action == 'update' && payload['active'] == 0 &&
            (payload['end_date']?.toString().trim().isNotEmpty ?? false) &&
            payload.keys.every((key) =>
                const {'id', 'active', 'end_date'}.contains(key));
        if (!validAllergyRemoval && !validMedicationStop) {
          reject('لا يجوز تغيير تفاصيل السجل السريري المحفوظ');
          return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'clinical_record_immutable');
        }
        final table = _syncTables[type]!;
        final existing = database.query('SELECT active FROM $table WHERE id=?', [entityId]);
        if (existing.isEmpty || existing.single['active'] != 1) {
          reject('السجل السريري مفقود أو معطل مسبقاً');
          return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'clinical_record_state');
        }
      }
    }
    if (type == 'patient_history') {
      const historyFields = {
        'id', 'patient_id', 'risk_note', 'surgical_history',
        'family_history', 'social_history', 'version',
        'recorded_by', 'updated_at',
      };
      if (action != 'update' || payload['id'] != entityId ||
          payload['recorded_by'] != actorId ||
          payload['patient_id'] is! String ||
          (payload['patient_id'] as String).isEmpty ||
          payload['version'] is! int || (payload['version'] as int) < 1 ||
          payload.keys.any((key) => !historyFields.contains(key))) {
        reject('حدث التاريخ الطبي يغيّر هوية السجل أو يحتوي حقولاً غير صالحة');
        return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'history_identity');
      }
      final existing = database.query('SELECT patient_id FROM patient_history WHERE id=?', [entityId]);
      if (existing.isNotEmpty && existing.single['patient_id'] != payload['patient_id']) {
        reject('لا يجوز نقل سجل التاريخ الطبي إلى مريض آخر');
        return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'history_patient');
      }
      final duplicatePatient = database.query(
        'SELECT id FROM patient_history WHERE patient_id=? AND id!=?',
        [payload['patient_id'], entityId],
      );
      if (duplicatePatient.isNotEmpty) {
        reject('المريض لديه سجل تاريخ طبي آخر');
        return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'history_patient');
      }
    }
    if (type == 'invoice' && action != 'insert') {
      if (action != 'update' || payload['status'] != 'void' ||
          payload.keys.any((key) => !const {'id', 'status'}.contains(key))) {
        reject('تحديث الفاتورة يتضمن حقولاً مالية تاريخية غير مسموحة');
        return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'invoice_immutable');
      }
      final existing = database.query('SELECT paid_minor,status FROM invoices WHERE id=?', [entityId]);
      if (existing.isEmpty || existing.single['status'] == 'void' || (existing.single['paid_minor'] as int) > 0) {
        reject('لا يمكن إلغاء فاتورة مفقودة أو مدفوعة');
        return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'invoice_void_state');
      }
    }
    if (type == 'payment') {
      if (action == 'insert' && payload['user_id'] != actorId) {
        reject('هوية قابض الدفعة لا تطابق الفاعل');
        return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'payment_actor');
      }
      if (action != 'insert') {
        const voidFields = {'id', 'voided_at', 'void_reason', 'status'};
        if (action != 'update' || payload['status'] != 'void' ||
            payload['voided_at'] is! String ||
            (payload['void_reason']?.toString().trim().length ?? 0) < 3 ||
            payload.keys.any((key) => !voidFields.contains(key))) {
          reject('لا يجوز تغيير مبلغ أو إيصال دفعة محفوظة');
          return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'payment_immutable');
        }
        final existing = database.query('SELECT voided_at FROM payments WHERE id=?', [entityId]);
        final refunds = database.query('SELECT 1 FROM refunds WHERE payment_id=? LIMIT 1', [entityId]);
        if (existing.isEmpty || existing.single['voided_at'] != null || refunds.isNotEmpty) {
          reject('لا يمكن إلغاء دفعة مفقودة أو ملغاة أو ذات رد');
          return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'payment_void_state');
        }
      }
    }
    if (type == 'refund' && action != 'insert') {
      reject('سجل الرد المالي لا يقبل التعديل بعد إنشائه');
      return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'refund_immutable');
    }
    if (type == 'expense') {
      if (action == 'insert') {
        if (payload['created_by'] != actorId || payload['amount_minor'] is! int ||
            (payload['amount_minor'] as int) < 0 || payload['voided_at'] != null) {
          reject('منشئ المصروف أو مبلغه غير صالح');
          return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'expense_insert');
        }
      } else {
        if (action != 'update' || payload['voided_at'] is! String ||
            (payload['voided_at'] as String).isEmpty ||
            (payload['void_reason']?.toString().trim().isEmpty ?? true) ||
            payload.keys.any((key) =>
                !const {'id', 'voided_at', 'void_reason'}.contains(key))) {
          reject('لا يجوز تغيير مبلغ المصروف؛ الإلغاء يتطلب سبباً');
          return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'expense_immutable');
        }
        final existing = database.query('SELECT voided_at FROM expenses WHERE id=?', [entityId]);
        if (existing.isEmpty || existing.single['voided_at'] != null) {
          reject('المصروف مفقود أو ملغى مسبقاً');
          return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'expense_void_state');
        }
      }
    }
    if (type == 'cash_shift') {
      if (action == 'insert') {
        if (payload['opened_by'] != actorId || payload['status'] != 'open' ||
            payload['opening_minor'] is! int ||
            (payload['opening_minor'] as int) < 0 ||
            payload['expected_minor'] != payload['opening_minor'] ||
            payload['closed_at'] != null || payload['counted_minor'] != null) {
          reject('بيانات فتح الصندوق غير صالحة');
          return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'shift_open');
        }
      } else {
        const closeFields = {
          'id', 'closed_at', 'expected_minor', 'counted_minor', 'note', 'status',
        };
        if (action != 'update' || payload['status'] != 'closed' ||
            payload['closed_at'] is! String ||
            (payload['closed_at'] as String).isEmpty ||
            payload['expected_minor'] is! int ||
            (payload['expected_minor'] as int) < 0 ||
            payload['counted_minor'] is! int ||
            (payload['counted_minor'] as int) < 0 ||
            payload.keys.any((key) => !closeFields.contains(key))) {
          reject('إغلاق الصندوق يتضمن حقولاً تاريخية أو مبالغ غير صالحة');
          return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'shift_close');
        }
        final existing = database.query('SELECT status FROM cash_shifts WHERE id=?', [entityId]);
        if (existing.isEmpty || existing.single['status'] != 'open') {
          reject('جلسة الصندوق مفقودة أو مغلقة مسبقاً');
          return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'shift_state');
        }
      }
    }
    if (type == 'dental_finding') {
      if (action == 'insert') {
        if (payload['doctor_id'] != actorId || payload['status'] != 'active') {
          reject('منشئ الكشف السني أو حالته غير صالحين');
          return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'finding_actor');
        }
      } else {
        if (action != 'update' || payload['status'] != 'deleted' ||
            (payload['correction_reason']?.toString().trim().isEmpty ?? true) ||
            payload.keys.any((key) =>
                !const {'id', 'status', 'correction_reason'}.contains(key))) {
          reject('تصحيح الكشف السني يحتاج سبباً ولا يغير تفاصيل الكشف الأصلي');
          return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'finding_immutable');
        }
        final existing = database.query('SELECT status FROM dental_findings WHERE id=?', [entityId]);
        if (existing.isEmpty || existing.single['status'] == 'deleted') {
          reject('الكشف السني مفقود أو مصحح مسبقاً');
          return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'finding_state');
        }
      }
    }
    if (type == 'dental_procedure' && action == 'insert') {
      if (payload['doctor_id'] != actorId ||
          !const {'planned', 'in_progress', 'completed', 'cancelled'}.contains(payload['status']) ||
          payload['price_minor'] is! int || (payload['price_minor'] as int) < 0) {
        reject('منشئ الإجراء السني أو حالته أو سعره غير صالح');
        return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'procedure_insert');
      }
    }
    if (type == 'dental_procedure' && action != 'insert') {
      const mutable = {'id', 'status', 'invoice_line_id', 'lab_order_id'};
      if (action != 'update' || payload.keys.any((key) => !mutable.contains(key))) {
        reject('تعديل التكلفة أو هوية الإجراء السني المحفوظ غير مسموح');
        return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'procedure_immutable');
      }
      final status = payload['status'];
      if (status != null && !const {'planned', 'in_progress', 'completed', 'cancelled'}.contains(status)) {
        reject('حالة إجراء سني غير صالحة');
        return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'procedure_status');
      }
      final linkedLine = payload['invoice_line_id'];
      if (linkedLine != null) {
        if (linkedLine is! String || linkedLine.isEmpty) {
          reject('معرّف بند الفاتورة غير صالح');
          return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'procedure_invoice_link');
        }
        final procedure = database.query('SELECT patient_id,price_minor,invoice_line_id FROM dental_procedures WHERE id=?', [entityId]);
        final invoiceLine = database.query(
          'SELECT i.patient_id,l.line_total_minor FROM invoice_lines l JOIN invoices i ON i.id=l.invoice_id WHERE l.id=?',
          [linkedLine],
        );
        if (procedure.isEmpty || invoiceLine.isEmpty ||
            ((procedure.single['invoice_line_id'] as String).isNotEmpty && procedure.single['invoice_line_id'] != linkedLine) ||
            procedure.single['patient_id'] != invoiceLine.single['patient_id'] ||
            procedure.single['price_minor'] != invoiceLine.single['line_total_minor']) {
          reject('ربط الإجراء السني ببند فاتورة غير مطابق');
          return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'procedure_invoice_link');
        }
      }
    }
    final table = _syncTables[type];
    if (table == null) {
      reject('نوع الكيان غير مدعوم: $type');
      return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'aggregate');
    }
    if (entityId.isEmpty) {
      reject('معرّف الكيان مفقود');
      return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'entity');
    }
    if (type == 'patient') {
      const clinicalFields = {'blood_type', 'allergies', 'history'};
      final local = database.query('SELECT blood_type,allergies,history FROM patients WHERE id=?', [entityId]);
      final clinicalChanged = clinicalFields.any((field) => payload.containsKey(field) &&
          (action == 'insert'
              ? (payload[field]?.toString() ?? '').isNotEmpty
              : local.isEmpty || payload[field] != local.single[field]));
      if (clinicalChanged && (!originClinical || !can('encounters', action == 'insert' ? 'create' : 'edit', userId: actorId))) {
        reject('تعديل البيانات السريرية يتطلب صلاحية المستخدم والجهاز');
        return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'patient_clinical_forbidden');
      }
      final merged = database.query('SELECT merged_into FROM patients WHERE id=?', [entityId]);
      if (merged.isNotEmpty && (merged.first['merged_into'] as String).isNotEmpty &&
          action != 'insert') {
        reject('الملف المدمج مؤرشف؛ لا تُقبل تحديثات قديمة تعيد تنشيطه');
        return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'merged_patient');
      }
    } else if (type != 'patient_history' && payload['patient_id'] is String) {
      final pid = payload['patient_id'] as String;
      final merged = database.query('SELECT merged_into FROM patients WHERE id=?', [pid]);
      if (merged.isNotEmpty && (merged.first['merged_into'] as String).isNotEmpty) {
        payload['patient_id'] = merged.first['merged_into'];
      }
    }

    // Protect user credentials and owner account from remote manipulation
    if (type == 'user') {
      if (payload['role'] == 'owner' || entityId == 'owner') {
        reject('لا يمكن تعديل أو ترقية حساب المالك عبر المزامنة');
        return SyncApplyResult(
          SyncOutcome.rejected,
          opId,
          reason: 'owner_tampering',
        );
      }
      payload.remove('pass_hash');
      payload.remove('pass_salt');
      payload.remove('pass_iterations');
      // Set non-loginable sentinel credentials so synced user accounts satisfy SQLite NOT NULL
      // without exposing actual password secrets to peer machines.
      payload['pass_hash'] = '!synced_user_no_remote_auth!';
      payload['pass_salt'] = '!synced!';
      payload['pass_iterations'] = PasswordService.defaultIterations;
    }

    if (type == 'device' && action == 'revoke') {
      final actorRow = database.query('SELECT role FROM users WHERE id=?', [
        actorId,
      ]);
      if (actorRow.isEmpty || actorRow.first['role'] != 'owner') {
        reject('إلغاء اعتماد الأجهزة يتطلب تفويض المالك حصراً');
        return SyncApplyResult(
          SyncOutcome.rejected,
          opId,
          reason: 'unauthorized_revoke',
        );
      }
    }

    var outcome = SyncOutcome.applied;
    var reason = '';
    int? sequence;
    database.transaction(() {
      final columns = database
          .query('PRAGMA table_info($table)')
          .map((r) => r['name'] as String)
          .toSet();
      // Column names come from the network: only accept names the local schema declares.
      final fields = <String, Object?>{};
      for (final e in payload.entries) {
        if (type == 'patient' && e.key == 'registration_state') continue;
        if (columns.contains(e.key) && e.key != 'id') fields[e.key] = e.value;
      }
      if (type == 'patient' && action == 'insert') {
        fields['registration_state'] = isCommitAuthority &&
                (isCommercialLicensed || totalPatientsCount < ClinicStoreClinical.freeTierMaxPatients)
            ? 'committed' : 'pending';
      }
      final localRows = database.query('SELECT * FROM $table WHERE id=?', [
        entityId,
      ]);
      final local = localRows.isEmpty ? null : localRows.first;

      if (type == 'device' && action == 'revoke') {
        database.execute("UPDATE devices SET status='revoked' WHERE id=?", [
          entityId,
        ]);
        database.execute(
          'INSERT INTO device_revocations(device_id,revoked_at,approved_by,reason) VALUES(?,?,?,?) '
          'ON CONFLICT(device_id) DO UPDATE SET revoked_at=excluded.revoked_at,reason=excluded.reason',
          [
            entityId,
            now,
            actorId,
            payload['reason']?.toString() ?? 'replicated',
          ],
        );
      } else if (action == 'insert' || local == null) {
        if (local != null) {
          outcome = SyncOutcome.duplicate;
        } else {
          final insertFields = <String, Object?>{'id': entityId, ...fields};
          final names = insertFields.keys.toList();
          database.execute(
            'INSERT INTO $table(${names.join(',')}) VALUES(${List.filled(names.length, '?').join(',')})',
            insertFields.values.toList(),
          );
          // Domain handler for invoice lines
          if (type == 'invoice' &&
              payload.containsKey('lines') &&
              payload['lines'] is List) {
            final rawLines = (payload['lines'] as List)
                .cast<Map<String, dynamic>>();
            for (final l in rawLines) {
              database.execute(
                'INSERT OR REPLACE INTO invoice_lines(id,invoice_id,description,qty,unit_minor,discount_minor,service_id,tax_bp,line_total_minor) VALUES(?,?,?,?,?,?,?,?,?)',
                [
                  l['id'] ?? newId,
                  entityId,
                  (l['description'] ?? '').toString().trim(),
                  (l['qty'] as num?)?.toInt() ?? 1,
                  (l['unit_minor'] as num?)?.toInt() ?? 0,
                  (l['discount_minor'] as num?)?.toInt() ?? 0,
                  l['service_id']?.toString() ?? '',
                  (l['tax_bp'] as num?)?.toInt() ?? 0,
                  (l['line_total_minor'] as num?)?.toInt() ?? 0,
                ],
              );
            }
          }
          // Domain handler for prescription items
          if (type == 'prescription' &&
              payload.containsKey('items') &&
              payload['items'] is List) {
            final rawItems = (payload['items'] as List)
                .cast<Map<String, dynamic>>();
            for (final it in rawItems) {
              database.execute(
                'INSERT OR REPLACE INTO prescription_items(id,prescription_id,medication,strength,dose,route,frequency,duration,instructions) VALUES(?,?,?,?,?,?,?,?,?)',
                [
                  it['id'] ?? newId,
                  entityId,
                  (it['medication'] ?? '').toString().trim(),
                  it['strength']?.toString() ?? '',
                  it['dose']?.toString() ?? '',
                  it['route']?.toString() ?? '',
                  it['frequency']?.toString() ?? '',
                  it['duration']?.toString() ?? '',
                  it['instructions']?.toString() ?? '',
                ],
              );
            }
          }
        }
      } else if (action == 'delete') {
        // Clinical and financial rows are never hard-deleted by replication.
        if (columns.contains('active')) {
          database.execute('UPDATE $table SET active=0 WHERE id=?', [entityId]);
        } else if (columns.contains('status')) {
          database.execute("UPDATE $table SET status='cancelled' WHERE id=?", [
            entityId,
          ]);
        }
      } else {
        final localVersion = (local['version'] as num?)?.toInt() ?? 0;
        if (baseVersion > 0 && localVersion > baseVersion) {
          outcome = SyncOutcome.conflict;
          reason = 'version';
          _queueConflict(
            entity: type,
            entityId: entityId,
            remoteOpId: opId,
            conflictType: 'stale_version',
            detail: {
              'remote': unsigned,
              'local': local,
              'local_version': localVersion,
              'base_version': baseVersion,
            },
          );
        } else if (fields.isNotEmpty) {
          final names = fields.keys.toList();
          database.execute(
            'UPDATE $table SET ${names.map((n) => '$n=?').join(',')} WHERE id=?',
            [...fields.values, entityId],
          );
          if (type == 'invoice' &&
              payload.containsKey('lines') &&
              payload['lines'] is List) {
            database.execute('DELETE FROM invoice_lines WHERE invoice_id=?', [
              entityId,
            ]);
            final rawLines = (payload['lines'] as List)
                .cast<Map<String, dynamic>>();
            for (final l in rawLines) {
              database.execute(
                'INSERT OR REPLACE INTO invoice_lines(id,invoice_id,description,qty,unit_minor,discount_minor,service_id,tax_bp,line_total_minor) VALUES(?,?,?,?,?,?,?,?,?)',
                [
                  l['id'] ?? newId,
                  entityId,
                  (l['description'] ?? '').toString().trim(),
                  (l['qty'] as num?)?.toInt() ?? 1,
                  (l['unit_minor'] as num?)?.toInt() ?? 0,
                  (l['discount_minor'] as num?)?.toInt() ?? 0,
                  l['service_id']?.toString() ?? '',
                  (l['tax_bp'] as num?)?.toInt() ?? 0,
                  (l['line_total_minor'] as num?)?.toInt() ?? 0,
                ],
              );
            }
          }
        }
      }

      // Maintain summaries for child clinical records
      if (type == 'patient_allergy') {
        final pid =
            payload['patient_id']?.toString() ??
            (local?['patient_id']?.toString() ?? '');
        if (pid.isNotEmpty) _refreshAllergySummary(pid);
      }

      if (outcome == SyncOutcome.applied) {
        final conflictReason = _postApplyGuards(
          type: type,
          entityId: entityId,
          table: table,
          columns: columns,
        );
        if (conflictReason != null) {
          outcome = SyncOutcome.conflict;
          reason = conflictReason;
          _queueConflict(
            entity: type,
            entityId: entityId,
            remoteOpId: opId,
            conflictType: conflictReason,
            detail: {
              'remote': unsigned,
              'local': database.query('SELECT * FROM $table WHERE id=?', [
                entityId,
              ]).first,
            },
          );
        }
      }

      final wireJson = canonicalJson({...unsigned, 'signature': signature});
      database.execute(
        'INSERT OR IGNORE INTO sync_log(op_id,envelope,committed_at,committed_by) VALUES(?,?,?,?)',
        [opId, wireJson, now, origin],
      );
      sequence =
          (database.query('SELECT sequence FROM sync_log WHERE op_id=?', [
                opId,
              ]).first['sequence']
              as int);
      database.execute(
        'INSERT INTO inbox_operations(op_id,device_id,received_at,applied_at,result,rejection_reason) VALUES(?,?,?,?,?,?) '
        'ON CONFLICT(op_id) DO UPDATE SET applied_at=excluded.applied_at,result=excluded.result,rejection_reason=excluded.rejection_reason',
        [
          opId,
          origin,
          now,
          outcome == SyncOutcome.conflict ? null : now,
          outcome.name,
          reason,
        ],
      );
      audit(
        'sync.apply',
        entityId,
        details: '$type/$action outcome=${outcome.name} op=$opId',
        actor: actorId,
      );
    });
    recordSyncEvent(
      direction: 'in',
      deviceId: origin,
      detail: '${outcome.name} $type/$entityId op=$opId',
    );
    updated();
    return SyncApplyResult(outcome, opId, reason: reason, sequence: sequence);
  }

  /// Partition safety rules that must hold after a remote row lands (AGENTS.md rule 5).
  String? _postApplyGuards({
    required String type,
    required String entityId,
    required String table,
    required Set<String> columns,
  }) {
    if (type == 'patient' && columns.contains('registration_state')) {
      final state = database.query('SELECT registration_state FROM patients WHERE id=?', [entityId]).single['registration_state'];
      if (state == 'pending' && isCommitAuthority && !isCommercialLicensed &&
          totalPatientsCount >= ClinicStoreClinical.freeTierMaxPatients) {
        return 'free_tier_limit';
      }
      _confirmCommit(type, entityId, table, columns);
    }
    if (type == 'appointment' && columns.contains('commit_state')) {
      final row = database.query('SELECT * FROM appointments WHERE id=?', [
        entityId,
      ]).first;
      final status = row['status'] as String;
      if (AppointmentRules.blocksSlot(status)) {
        final overlaps = database.query(
          "SELECT id FROM appointments WHERE id!=? AND status NOT IN ('cancelled','no_show') "
          'AND start_at<? AND end_at>? AND (doctor_id=? OR chair=?)',
          [
            entityId,
            row['end_at'],
            row['start_at'],
            row['doctor_id'],
            row['chair'],
          ],
        );
        if (overlaps.isNotEmpty) {
          database.execute(
            "UPDATE appointments SET commit_state='pending' WHERE id=?",
            [entityId],
          );
          return 'booking_overlap';
        }
      }
      _confirmCommit(type, entityId, table, columns);
    }
    if (type == 'payment' || type == 'refund' || type == 'invoice') {
      final invoiceId = type == 'invoice'
          ? entityId
          : (database.query('SELECT invoice_id FROM $table WHERE id=?', [
                  entityId,
                ]).first['invoice_id']
                as String);
      final inv = database.query(
        'SELECT total_minor,status FROM invoices WHERE id=?',
        [invoiceId],
      );
      if (inv.isEmpty) return null;
      final collected =
          (database.query(
                'SELECT COALESCE(SUM(amount_minor),0) AS s FROM payments WHERE invoice_id=? AND voided_at IS NULL',
                [invoiceId],
              ).first['s']
              as int);
      final refunded =
          (database.query(
                'SELECT COALESCE(SUM(amount_minor),0) AS s FROM refunds WHERE invoice_id=?',
                [invoiceId],
              ).first['s']
              as int);
      final paid = collected - refunded;
      final total = inv.first['total_minor'] as int;
      if (paid > total) {
        if (columns.contains('commit_state')) {
          database.execute(
            "UPDATE $table SET commit_state='pending' WHERE id=?",
            [entityId],
          );
        }
        return 'payment_overrun';
      }
      _confirmCommit(type, entityId, table, columns);
      _recomputeInvoiceBalance(invoiceId);
    }
    return null;
  }

  /// Commit authority is the elected coordinator; everyone else waits for its confirmation.
  void _confirmCommit(
    String type,
    String entityId,
    String table,
    Set<String> columns,
  ) {
    if (type == 'patient') {
      if (!isCommitAuthority) return;
      database.execute("UPDATE patients SET registration_state='committed' WHERE id=?", [entityId]);
      if (hasRemotePeers) {
        enqueueOperation(entity: 'commit', entityId: entityId, action: 'confirm',
          payload: {'entity': type, 'entity_id': entityId});
      }
      return;
    }
    if (!columns.contains('commit_state') || !isCommitAuthority) return;
    database.execute("UPDATE $table SET commit_state='committed' WHERE id=?", [
      entityId,
    ]);
    if (hasRemotePeers) {
      enqueueOperation(
        entity: 'commit',
        entityId: entityId,
        action: 'confirm',
        payload: {'entity': type, 'entity_id': entityId},
      );
    }
  }

  SyncApplyResult _applyCommitConfirmation(
    Map<String, Object?> wire,
    String opId,
    Map<String, Object?> payload,
    void Function(String) reject,
  ) {
    final origin = wire['origin_device_id'] as String? ?? '';
    if (origin != coordinatorDeviceId) {
      reject('تأكيد الالتزام يصدر عن المنسق فقط');
      return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'authority');
    }
    final entity = payload['entity'] as String? ?? '';
    final entityId = payload['entity_id'] as String? ?? '';
    if (!_syncTables.containsKey(entity)) {
      reject('كيان غير معروف في تأكيد الالتزام');
      return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'aggregate');
    }
    if (entity == 'patient' && !isCommercialLicensed &&
        totalPatientsCount >= ClinicStoreClinical.freeTierMaxPatients) {
      final existing = database.query('SELECT registration_state FROM patients WHERE id=?', [entityId]);
      if (existing.isNotEmpty && existing.single['registration_state'] == 'pending') {
        _queueConflict(entity: 'patient', entityId: entityId, remoteOpId: opId,
          conflictType: 'free_tier_limit', detail: {'coordinator': origin});
        return SyncApplyResult(SyncOutcome.conflict, opId, reason: 'free_tier_limit');
      }
    }
    return _recordAdminApply(wire, opId, () {
      markEntityCommitted(entity, entityId);
      audit(
        'sync.commit',
        entityId,
        details: '$entity confirmed by coordinator',
      );
    }, 'commit $entity/$entityId');
  }

  /// Manual, owner-signed re-election. A higher epoch fences the previous coordinator.
  SyncApplyResult _applyCoordinatorElection(
    Map<String, Object?> wire,
    String opId,
    String actorId,
    Map<String, Object?> payload,
    int epoch,
    void Function(String) reject,
  ) {
    final actor = database.query('SELECT role FROM users WHERE id=?', [
      actorId,
    ]);
    if (actor.isEmpty || actor.first['role'] != 'owner') {
      reject('انتخاب المنسق يتطلب توقيع المالك');
      return SyncApplyResult(
        SyncOutcome.rejected,
        opId,
        reason: 'policy_forbidden',
      );
    }
    final deviceId = payload['coordinator_device_id'] as String? ?? '';
    if (deviceId.isEmpty || !isDeviceTrusted(deviceId)) {
      reject('المنسق المنتخب غير موثوق');
      return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'untrusted');
    }
    if (epoch <= coordinatorEpoch) {
      return _recordAdminApply(
        wire,
        opId,
        () {},
        'stale election',
        result: 'duplicate',
      );
    }
    return _recordAdminApply(wire, opId, () {
      database.execute(
        "INSERT INTO settings(k,v) VALUES('coordinator_device_id',?) ON CONFLICT(k) DO UPDATE SET v=excluded.v",
        [deviceId],
      );
      database.execute(
        "INSERT INTO settings(k,v) VALUES('coordinator_epoch',?) ON CONFLICT(k) DO UPDATE SET v=excluded.v",
        [epoch.toString()],
      );
      database.execute("UPDATE devices SET role='peer'");
      database.execute("UPDATE devices SET role='coordinator' WHERE id=?", [
        deviceId,
      ]);
      audit(
        'sync.coordinator',
        deviceId,
        details: 'epoch=$epoch replicated',
        actor: actorId,
      );
    }, 'coordinator epoch=$epoch');
  }

  /// Shared bookkeeping for administrative aggregates that have no domain table.
  SyncApplyResult _recordAdminApply(
    Map<String, Object?> wire,
    String opId,
    void Function() apply,
    String detail, {
    String result = 'applied',
  }) {
    final origin = wire['origin_device_id'] as String? ?? '';
    int? sequence;
    database.transaction(() {
      apply();
      final unsigned = Map<String, Object?>.from(wire)
        ..remove('signature')
        ..remove('_sequence');
      database.execute(
        'INSERT OR IGNORE INTO sync_log(op_id,envelope,committed_at,committed_by) VALUES(?,?,?,?)',
        [
          opId,
          canonicalJson({...unsigned, 'signature': wire['signature']}),
          now,
          origin,
        ],
      );
      sequence =
          database.query('SELECT sequence FROM sync_log WHERE op_id=?', [
                opId,
              ]).first['sequence']
              as int;
      database.execute(
        'INSERT INTO inbox_operations(op_id,device_id,received_at,applied_at,result) VALUES(?,?,?,?,?) '
        "ON CONFLICT(op_id) DO UPDATE SET applied_at=excluded.applied_at,result=excluded.result,rejection_reason=''",
        [opId, origin, now, now, result],
      );
    });
    recordSyncEvent(direction: 'in', deviceId: origin, detail: detail);
    updated();
    return SyncApplyResult(
      result == 'applied' ? SyncOutcome.applied : SyncOutcome.duplicate,
      opId,
      sequence: sequence,
    );
  }

  SyncApplyResult _applyPermissionPolicy(
    Map<String, Object?> wire,
    String opId,
    String actorId,
    Map<String, Object?> payload,
    void Function(String) reject,
  ) {
    final incomingVersion = (payload['policy_version'] as num?)?.toInt() ?? 0;
    if (actorId.isEmpty || !can('users', 'edit', userId: actorId)) {
      reject('الفاعل لا يملك صلاحية تعديل سياسة الصلاحيات');
      return SyncApplyResult(
        SyncOutcome.rejected,
        opId,
        reason: 'policy_forbidden',
      );
    }
    if (incomingVersion <= policyVersion) {
      database.execute(
        'INSERT OR IGNORE INTO inbox_operations(op_id,device_id,received_at,applied_at,result) VALUES(?,?,?,?,?)',
        [opId, wire['origin_device_id'], now, now, 'duplicate'],
      );
      return SyncApplyResult(SyncOutcome.duplicate, opId);
    }
    final overrides = (payload['overrides'] as List?) ?? const [];
    int? sequence;
    database.transaction(() {
      database.execute('DELETE FROM permission_overrides');
      for (final raw in overrides) {
        final o = raw as Map<String, Object?>;
        final userId = o['user_id'] as String? ?? '';
        final resource = o['resource'] as String? ?? '';
        final action = o['action'] as String? ?? '';
        if (userId.isEmpty ||
            !resources.containsKey(resource) ||
            !actions.contains(action)) {
          continue;
        }
        database.execute(
          'INSERT INTO permission_overrides(user_id,resource,action,allowed,policy_version,updated_at,updated_by) VALUES(?,?,?,?,?,?,?)',
          [
            userId,
            resource,
            action,
            o['allowed'] == 1 ? 1 : 0,
            incomingVersion,
            now,
            actorId,
          ],
        );
      }
      database.execute(
        "INSERT INTO settings(k,v) VALUES('policy_version',?) ON CONFLICT(k) DO UPDATE SET v=excluded.v",
        [incomingVersion.toString()],
      );
      final unsigned = Map<String, Object?>.from(wire)
        ..remove('signature')
        ..remove('_sequence');
      database.execute(
        'INSERT OR IGNORE INTO sync_log(op_id,envelope,committed_at,committed_by) VALUES(?,?,?,?)',
        [
          opId,
          canonicalJson({...unsigned, 'signature': wire['signature']}),
          now,
          wire['origin_device_id'],
        ],
      );
      sequence =
          (database.query('SELECT sequence FROM sync_log WHERE op_id=?', [
                opId,
              ]).first['sequence']
              as int);
      database.execute(
        'INSERT INTO inbox_operations(op_id,device_id,received_at,applied_at,result) VALUES(?,?,?,?,?) '
        "ON CONFLICT(op_id) DO UPDATE SET applied_at=excluded.applied_at,result=excluded.result,rejection_reason=''",
        [opId, wire['origin_device_id'], now, now, 'applied'],
      );
      audit(
        'sync.policy',
        clinicId,
        details: 'policy_version=$incomingVersion',
        actor: actorId,
      );
    });
    recordSyncEvent(
      direction: 'in',
      deviceId: wire['origin_device_id'] as String? ?? '',
      detail: 'policy v$incomingVersion',
    );
    updated();
    return SyncApplyResult(SyncOutcome.applied, opId, sequence: sequence);
  }

  void _queueConflict({
    required String entity,
    required String entityId,
    required String remoteOpId,
    required String conflictType,
    required Map<String, Object?> detail,
  }) {
    final existing = database.query(
      "SELECT id FROM sync_conflicts WHERE entity=? AND entity_id=? AND conflict_type=? AND status='open'",
      [entity, entityId, conflictType],
    );
    if (existing.isNotEmpty) return;
    final localOp = database.query(
      "SELECT id FROM outbox WHERE entity=? AND entity_id=? AND delivery_state IN ('pending','failed') ORDER BY created_at DESC LIMIT 1",
      [entity, entityId],
    );
    database.execute(
      'INSERT INTO sync_conflicts(id,entity,entity_id,local_op_id,remote_op_id,conflict_type,status,created_at,detail) '
      "VALUES(?,?,?,?,?,?,'open',?,?)",
      [
        newId,
        entity,
        entityId,
        localOp.isEmpty ? '' : localOp.first['id'],
        remoteOpId,
        conflictType,
        now,
        canonicalJson(detail),
      ],
    );
    audit('sync.conflict', entityId, details: '$entity/$conflictType');
  }

  // ------------------------------------------------------------------ conflicts

  List<SyncConflict> syncConflicts({bool openOnly = true}) {
    require('licensing', 'view');
    return database
        .query(
          "SELECT * FROM sync_conflicts ${openOnly ? "WHERE status='open'" : ''} ORDER BY created_at DESC",
        )
        .map(SyncConflict.fromRow)
        .toList();
  }

  Map<String, Object?>? conflictDetail(String conflictId) {
    require('licensing', 'view');
    final rows = database.query(
      'SELECT detail FROM sync_conflicts WHERE id=?',
      [conflictId],
    );
    if (rows.isEmpty || (rows.first['detail'] as String).isEmpty) return null;
    return jsonDecode(rows.first['detail'] as String) as Map<String, Object?>;
  }

  /// Owner-only resolution. `keepLocal` re-publishes the local row; otherwise the remote payload wins.
  void resolveConflict(
    String conflictId, {
    required bool keepLocal,
    String note = '',
  }) {
    require('licensing', 'edit');
    if (!isOwner) throw StateError('حل التعارضات من صلاحية المالك فقط');
    final rows = database.query('SELECT * FROM sync_conflicts WHERE id=?', [
      conflictId,
    ]);
    if (rows.isEmpty) throw StateError('التعارض غير موجود');
    final conflict = rows.first;
    if (conflict['status'] != 'open') {
      throw StateError('تمت معالجة هذا التعارض مسبقاً');
    }
    final entity = conflict['entity'] as String;
    final entityId = conflict['entity_id'] as String;
    if (conflict['conflict_type'] == 'free_tier_limit') {
      if (entity != 'patient' || !isCommitAuthority) {
        throw StateError('اعتماد تسجيل المريض المعلّق يتطلب المنسق الحالي');
      }
      final patient = database.query('SELECT registration_state,merged_into FROM patients WHERE id=?', [entityId]);
      if (patient.isEmpty || patient.single['registration_state'] != 'pending' ||
          (patient.single['merged_into'] as String).isNotEmpty) {
        throw StateError('ملف المريض المعلّق غير صالح للاعتماد');
      }
      database.transaction(() {
        markEntityCommitted('patient', entityId);
        enqueueOperation(entity: 'commit', entityId: entityId, action: 'confirm',
          payload: {'entity': 'patient', 'entity_id': entityId});
        database.execute(
          "UPDATE sync_conflicts SET status='resolved',resolved_at=?,detail=? WHERE id=?",
          [now, canonicalJson({
            ...(jsonDecode(conflict['detail'] as String) as Map<String, Object?>),
            'resolution': 'registration_confirmed', 'note': note,
            'resolved_by': currentUserId}), conflictId],
        );
        audit('patient.registration.confirm', entityId, details: 'conflict=$conflictId $note');
      });
      updated();
      return;
    }
    final table = _syncTables[entity];
    final detail =
        jsonDecode(conflict['detail'] as String) as Map<String, Object?>;
    database.transaction(() {
      if (keepLocal) {
        if (table != null) {
          final local = database.query('SELECT * FROM $table WHERE id=?', [
            entityId,
          ]);
          if (local.isNotEmpty) {
            enqueueOperation(
              entity: entity,
              entityId: entityId,
              action: 'update',
              payload: local.first,
            );
          }
        }
      } else {
        final remote =
            (detail['remote'] as Map<String, Object?>?)?['payload']
                as Map<String, Object?>?;
        if (table != null && remote != null) {
          final columns = database
              .query('PRAGMA table_info($table)')
              .map((r) => r['name'] as String)
              .toSet();
          final fields = <String, Object?>{};
          for (final e in remote.entries) {
            if (columns.contains(e.key) && e.key != 'id') {
              fields[e.key] = e.value;
            }
          }
          if (fields.isNotEmpty) {
            database.execute(
              'UPDATE $table SET ${fields.keys.map((n) => '$n=?').join(',')} WHERE id=?',
              [...fields.values, entityId],
            );
          }
        }
        if (entity == 'appointment') {
          database.execute(
            "UPDATE appointments SET commit_state='committed' WHERE id=?",
            [entityId],
          );
        }
        if (entity == 'payment' || entity == 'refund' || entity == 'invoice') {
          markEntityCommitted(entity, entityId);
        }
      }
      database.execute(
        "UPDATE sync_conflicts SET status='resolved',resolved_at=?,detail=? WHERE id=?",
        [
          now,
          canonicalJson({
            ...detail,
            'resolution': keepLocal ? 'local' : 'remote',
            'note': note,
            'resolved_by': currentUserId,
          }),
          conflictId,
        ],
      );
      audit(
        'sync.conflict.resolve',
        entityId,
        details: '${keepLocal ? 'local' : 'remote'} $note',
      );
    });
    updated();
  }

  // ------------------------------------------------------------------ diagnostics

  void recordSyncEvent({
    required String direction,
    required String deviceId,
    required String detail,
  }) {
    database.execute(
      'INSERT INTO sync_events(id,direction,device_id,detail,created_at) VALUES(?,?,?,?,?)',
      [newId, direction, deviceId, detail, now],
    );
  }

  List<Map<String, Object?>> syncEvents({int limit = 100}) => database.query(
    'SELECT * FROM sync_events ORDER BY created_at DESC LIMIT ?',
    [limit],
  );

  List<Map<String, Object?>> get peerStates => database.query(
    'SELECT s.*,d.name,d.status FROM sync_peer_state s LEFT JOIN devices d ON d.id=s.device_id ORDER BY d.name',
  );

  /// Trusted peers this device can talk to right now.
  List<Device> get syncPeers {
    require('licensing', 'view');
    return database
        .query(
          "SELECT * FROM devices WHERE status='active' AND id!=? AND id NOT IN (SELECT device_id FROM device_revocations) ORDER BY name",
          [identity.deviceId],
        )
        .map((r) => Device.fromRow(r, selfId: identity.deviceId))
        .toList();
  }
}
