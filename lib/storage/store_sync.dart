part of 'clinic_store.dart';

/// Result of feeding one remote envelope into the replication engine.
enum SyncOutcome { applied, duplicate, rejected, conflict }

class SyncApplyResult {
  const SyncApplyResult(this.outcome, this.opId, {this.reason = '', this.sequence});
  final SyncOutcome outcome;
  final String opId;
  final String reason;
  final int? sequence;

  bool get ok => outcome == SyncOutcome.applied || outcome == SyncOutcome.duplicate;
}

/// LAN replication: trust, scoped signed envelopes, idempotent apply, conflict queue.
extension ClinicStoreSync on ClinicStore {
  static const _clinicalAggregates = <String>{
    'encounter', 'encounter_amendment', 'dental_finding', 'dental_procedure',
    'prescription', 'patient_allergy', 'patient_condition', 'patient_medication',
    'patient_history', 'attachment',
  };

  static const _syncTables = <String, String>{
    'patient': 'patients',
    'appointment': 'appointments',
    'encounter': 'encounters',
    'encounter_amendment': 'encounter_amendments',
    'dental_finding': 'dental_findings',
    'dental_procedure': 'dental_procedures',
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
  };

  // ------------------------------------------------------------------ trust

  bool isDeviceTrusted(String deviceId) {
    if (deviceId == identity.deviceId) return true;
    final revoked = database.query('SELECT 1 FROM device_revocations WHERE device_id=?', [deviceId]);
    if (revoked.isNotEmpty) return false;
    final rows = database.query("SELECT status FROM devices WHERE id=? AND status='active'", [deviceId]);
    return rows.isNotEmpty;
  }

  String? devicePublicKey(String deviceId) {
    final rows = database.query('SELECT public_key FROM devices WHERE id=?', [deviceId]);
    return rows.isEmpty ? null : rows.first['public_key'] as String;
  }

  bool deviceClinicalAccess(String deviceId) {
    final rows = database.query('SELECT clinical_access FROM devices WHERE id=?', [deviceId]);
    return rows.isEmpty ? false : rows.first['clinical_access'] == 1;
  }

  void setDeviceClinicalAccess(String deviceId, bool allowed) {
    require('licensing', 'edit');
    if (!isOwner) throw StateError('نطاق المزامنة السريرية من صلاحية المالك فقط');
    if (deviceId == identity.deviceId) throw StateError('لا يمكن تقييد الجهاز الحالي');
    database.transaction(() {
      database.execute('UPDATE devices SET clinical_access=? WHERE id=?', [allowed ? 1 : 0, deviceId]);
      audit('device.scope', deviceId, details: 'clinical_access=${allowed ? 1 : 0}');
    });
    updated();
  }

  List<Map<String, Object?>> get deviceRevocations =>
      database.query('SELECT * FROM device_revocations ORDER BY revoked_at DESC');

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
    if (deviceId == identity.deviceId) throw StateError('لا يمكن اقتران الجهاز بنفسه');
    if (!RegExp(r'^\d{6}$').hasMatch(code)) throw ArgumentError('رمز الاقتران يجب أن يكون 6 أرقام');
    final revoked = database.query('SELECT 1 FROM device_revocations WHERE device_id=?', [deviceId]);
    if (revoked.isNotEmpty) throw StateError('هذا الجهاز ملغى؛ لا يمكن إعادة اقترانه دون موافقة المالك');
    final id = newId;
    final expires = DateTime.now().toUtc().add(const Duration(minutes: 10)).toIso8601String();
    database.transaction(() {
      database.execute(
        "UPDATE pairing_requests SET status='expired' WHERE device_id=? AND status='pending'",
        [deviceId],
      );
      database.execute(
        'INSERT INTO pairing_requests(id,device_id,name,platform,public_key,x_public_key,fingerprint,code,created_at,expires_at,status) '
        "VALUES(?,?,?,?,?,?,?,?,?,?,'pending')",
        [id, deviceId, name, platform, publicKey, xPublicKey, fingerprint, code, now, expires],
      );
      audit('device.pairing.request', deviceId, details: 'fingerprint=$fingerprint');
    });
    updated();
    return {'id': id, 'device_id': deviceId, 'fingerprint': fingerprint, 'expires_at': expires};
  }

  // ------------------------------------------------------------------ outgoing

  int get logHeadSequence {
    final rows = database.query('SELECT COALESCE(MAX(sequence),0) AS s FROM sync_log');
    return rows.first['s'] as int;
  }

  int peerAckSequence(String deviceId) {
    final rows = database.query('SELECT last_ack_sequence FROM sync_peer_state WHERE device_id=?', [deviceId]);
    return rows.isEmpty ? 0 : rows.first['last_ack_sequence'] as int;
  }

  void acknowledgePeer(String deviceId, int sequence) {
    database.execute(
      'INSERT INTO sync_peer_state(device_id,last_ack_sequence,policy_version,schema_version,last_seen) VALUES(?,?,?,?,?) '
      'ON CONFLICT(device_id) DO UPDATE SET last_ack_sequence=MAX(last_ack_sequence,excluded.last_ack_sequence),'
      'policy_version=excluded.policy_version,schema_version=excluded.schema_version,last_seen=excluded.last_seen',
      [deviceId, sequence, policyVersion, ClinicDatabase.latestSchemaVersion, now],
    );
    database.execute('UPDATE devices SET last_seen=? WHERE id=?', [now, deviceId]);
  }

  /// Signed envelopes a peer has not acknowledged yet, filtered by its clinical scope.
  List<Map<String, Object?>> replayLog({
    required String peerDeviceId,
    int? afterSequence,
    int limit = 200,
  }) {
    if (!isDeviceTrusted(peerDeviceId)) throw StateError('الجهاز غير موثوق');
    final from = afterSequence ?? peerAckSequence(peerDeviceId);
    final rows = database.query(
      'SELECT sequence,envelope FROM sync_log WHERE sequence>? ORDER BY sequence LIMIT ?',
      [from, limit],
    );
    final clinical = deviceClinicalAccess(peerDeviceId);
    final out = <Map<String, Object?>>[];
    for (final r in rows) {
      final envelope = jsonDecode(r['envelope'] as String) as Map<String, Object?>;
      final scoped = _scopeForPeer(envelope, clinical: clinical);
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
  Future<List<Map<String, Object?>>> pendingEnvelopes({String? peerDeviceId, int limit = 200}) async {
    await sealPendingOperations();
    final clinical = peerDeviceId == null ? true : deviceClinicalAccess(peerDeviceId);
    final rows = database.query(
      "SELECT id,payload,signature FROM outbox WHERE delivery_state IN ('pending','failed') AND signature!='' ORDER BY created_at LIMIT ?",
      [limit],
    );
    final out = <Map<String, Object?>>[];
    for (final r in rows) {
      final envelope = jsonDecode(r['payload'] as String) as Map<String, Object?>;
      final scoped = _scopeForPeer(envelope, clinical: clinical);
      if (scoped == null) continue;
      out.add({...scoped, 'signature': r['signature']});
    }
    return out;
  }

  /// Returns null when the aggregate must never reach this peer, or a redacted copy.
  Map<String, Object?>? _scopeForPeer(Map<String, Object?> envelope, {required bool clinical}) {
    final type = envelope['aggregate_type'] as String? ?? '';
    if (clinical) return envelope;
    if (_clinicalAggregates.contains(type)) return null;
    if (type == 'patient') {
      final payload = Map<String, Object?>.from(envelope['payload'] as Map<String, Object?>? ?? {});
      for (final k in ['allergies', 'history', 'blood_type', 'notes']) {
        if (payload.containsKey(k)) payload[k] = '';
      }
      return {...envelope, 'payload': payload};
    }
    return envelope;
  }

  // ------------------------------------------------------------------ incoming

  Future<SyncApplyResult> receiveEnvelope(Map<String, Object?> wire, {String? transportDeviceId}) async {
    final opId = (wire['op_id'] as String?) ?? '';
    if (opId.isEmpty) return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'معرّف العملية مفقود');

    final seen = database.query('SELECT result FROM inbox_operations WHERE op_id=?', [opId]);
    if (seen.isNotEmpty) return SyncApplyResult(SyncOutcome.duplicate, opId);

    void reject(String reason) {
      database.execute(
        'INSERT OR IGNORE INTO inbox_operations(op_id,device_id,received_at,result,rejection_reason) VALUES(?,?,?,?,?)',
        [opId, transportDeviceId ?? '', now, 'rejected', reason],
      );
      recordSyncEvent(direction: 'in', deviceId: transportDeviceId ?? '', detail: 'rejected $opId: $reason');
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
    if (schemaVersion > ClinicDatabase.latestSchemaVersion) {
      reject('مخطط أحدث من هذا الجهاز');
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
    final unsigned = Map<String, Object?>.from(wire)..remove('signature')..remove('_sequence');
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
    final payload = Map<String, Object?>.from(wire['payload'] as Map<String, Object?>? ?? {});

    if (type == 'permission_policy') {
      return _applyPermissionPolicy(wire, opId, actorId, payload, reject);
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

    var outcome = SyncOutcome.applied;
    var reason = '';
    int? sequence;
    database.transaction(() {
      final columns = database.query('PRAGMA table_info($table)').map((r) => r['name'] as String).toSet();
      // Column names come from the network: only accept names the local schema declares.
      final fields = <String, Object?>{};
      for (final e in payload.entries) {
        if (columns.contains(e.key) && e.key != 'id') fields[e.key] = e.value;
      }
      final localRows = database.query('SELECT * FROM $table WHERE id=?', [entityId]);
      final local = localRows.isEmpty ? null : localRows.first;

      if (type == 'device' && action == 'revoke') {
        database.execute("UPDATE devices SET status='revoked' WHERE id=?", [entityId]);
        database.execute(
          'INSERT INTO device_revocations(device_id,revoked_at,approved_by,reason) VALUES(?,?,?,?) '
          'ON CONFLICT(device_id) DO UPDATE SET revoked_at=excluded.revoked_at,reason=excluded.reason',
          [entityId, now, actorId, payload['reason']?.toString() ?? 'replicated'],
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
        }
      } else if (action == 'delete') {
        // Clinical and financial rows are never hard-deleted by replication.
        if (columns.contains('active')) {
          database.execute('UPDATE $table SET active=0 WHERE id=?', [entityId]);
        } else if (columns.contains('status')) {
          database.execute("UPDATE $table SET status='cancelled' WHERE id=?", [entityId]);
        }
      } else {
        final localVersion = (local['version'] as num?)?.toInt() ?? 0;
        if (baseVersion > 0 && localVersion > baseVersion) {
          outcome = SyncOutcome.conflict;
          reason = 'version';
          _queueConflict(
            entity: type, entityId: entityId, remoteOpId: opId, conflictType: 'stale_version',
            detail: {'remote': unsigned, 'local': local, 'local_version': localVersion, 'base_version': baseVersion},
          );
        } else if (fields.isNotEmpty) {
          final names = fields.keys.toList();
          database.execute(
            'UPDATE $table SET ${names.map((n) => '$n=?').join(',')} WHERE id=?',
            [...fields.values, entityId],
          );
        }
      }

      if (outcome == SyncOutcome.applied) {
        final conflictReason = _postApplyGuards(type: type, entityId: entityId, table: table, columns: columns);
        if (conflictReason != null) {
          outcome = SyncOutcome.conflict;
          reason = conflictReason;
          _queueConflict(
            entity: type, entityId: entityId, remoteOpId: opId, conflictType: conflictReason,
            detail: {'remote': unsigned, 'local': database.query('SELECT * FROM $table WHERE id=?', [entityId]).first},
          );
        }
      }

      final wireJson = canonicalJson({...unsigned, 'signature': signature});
      database.execute(
        'INSERT OR IGNORE INTO sync_log(op_id,envelope,committed_at,committed_by) VALUES(?,?,?,?)',
        [opId, wireJson, now, origin],
      );
      sequence = (database.query('SELECT sequence FROM sync_log WHERE op_id=?', [opId]).first['sequence'] as int);
      database.execute(
        'INSERT INTO inbox_operations(op_id,device_id,received_at,applied_at,result,rejection_reason) VALUES(?,?,?,?,?,?)',
        [opId, origin, now, outcome == SyncOutcome.conflict ? null : now, outcome.name, reason],
      );
      audit('sync.apply', entityId, details: '$type/$action outcome=${outcome.name} op=$opId', actor: actorId);
    });
    recordSyncEvent(direction: 'in', deviceId: origin, detail: '${outcome.name} $type/$entityId op=$opId');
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
    if (type == 'appointment' && columns.contains('commit_state')) {
      final row = database.query('SELECT * FROM appointments WHERE id=?', [entityId]).first;
      final status = row['status'] as String;
      if (AppointmentRules.blocksSlot(status)) {
        final overlaps = database.query(
          "SELECT id FROM appointments WHERE id!=? AND status NOT IN ('cancelled','no_show') "
          'AND start_at<? AND end_at>? AND (doctor_id=? OR chair=?)',
          [entityId, row['end_at'], row['start_at'], row['doctor_id'], row['chair']],
        );
        if (overlaps.isNotEmpty) {
          database.execute("UPDATE appointments SET commit_state='pending' WHERE id=?", [entityId]);
          return 'booking_overlap';
        }
      }
      database.execute("UPDATE appointments SET commit_state='committed' WHERE id=?", [entityId]);
    }
    if (type == 'payment' || type == 'refund' || type == 'invoice') {
      final invoiceId = type == 'invoice'
          ? entityId
          : (database.query('SELECT invoice_id FROM $table WHERE id=?', [entityId]).first['invoice_id'] as String);
      final inv = database.query('SELECT total_minor,status FROM invoices WHERE id=?', [invoiceId]);
      if (inv.isEmpty) return null;
      final collected = (database.query(
        'SELECT COALESCE(SUM(amount_minor),0) AS s FROM payments WHERE invoice_id=? AND voided_at IS NULL',
        [invoiceId],
      ).first['s'] as int);
      final refunded = (database.query(
        'SELECT COALESCE(SUM(amount_minor),0) AS s FROM refunds WHERE invoice_id=?',
        [invoiceId],
      ).first['s'] as int);
      final paid = collected - refunded;
      final total = inv.first['total_minor'] as int;
      if (inv.first['status'] != 'void') {
        final status = paid <= 0 ? 'unpaid' : (paid >= total ? 'paid' : 'partially_paid');
        database.execute('UPDATE invoices SET paid_minor=?,status=? WHERE id=?', [paid.clamp(0, total).toInt(), status, invoiceId]);
      }
      if (paid > total) {
        if (columns.contains('commit_state')) {
          database.execute("UPDATE $table SET commit_state='pending' WHERE id=?", [entityId]);
        }
        return 'payment_overrun';
      }
      if (columns.contains('commit_state')) {
        database.execute("UPDATE $table SET commit_state='committed' WHERE id=?", [entityId]);
      }
    }
    return null;
  }

  SyncApplyResult _applyPermissionPolicy(
    Map<String, Object?> wire,
    String opId,
    String actorId,
    Map<String, Object?> payload,
    void Function(String) reject,
  ) {
    final incomingVersion = (payload['policy_version'] as num?)?.toInt() ?? 0;
    if (actorId.isNotEmpty && !can('users', 'edit', userId: actorId)) {
      reject('الفاعل لا يملك صلاحية تعديل سياسة الصلاحيات');
      return SyncApplyResult(SyncOutcome.rejected, opId, reason: 'policy_forbidden');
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
        if (userId.isEmpty || !resources.containsKey(resource) || !actions.contains(action)) continue;
        database.execute(
          'INSERT INTO permission_overrides(user_id,resource,action,allowed,policy_version,updated_at,updated_by) VALUES(?,?,?,?,?,?,?)',
          [userId, resource, action, o['allowed'] == 1 ? 1 : 0, incomingVersion, now, actorId],
        );
      }
      database.execute(
        "INSERT INTO settings(k,v) VALUES('policy_version',?) ON CONFLICT(k) DO UPDATE SET v=excluded.v",
        [incomingVersion.toString()],
      );
      final unsigned = Map<String, Object?>.from(wire)..remove('signature')..remove('_sequence');
      database.execute(
        'INSERT OR IGNORE INTO sync_log(op_id,envelope,committed_at,committed_by) VALUES(?,?,?,?)',
        [opId, canonicalJson({...unsigned, 'signature': wire['signature']}), now, wire['origin_device_id']],
      );
      sequence = (database.query('SELECT sequence FROM sync_log WHERE op_id=?', [opId]).first['sequence'] as int);
      database.execute(
        'INSERT INTO inbox_operations(op_id,device_id,received_at,applied_at,result) VALUES(?,?,?,?,?)',
        [opId, wire['origin_device_id'], now, now, 'applied'],
      );
      audit('sync.policy', clinicId, details: 'policy_version=$incomingVersion', actor: actorId);
    });
    recordSyncEvent(direction: 'in', deviceId: wire['origin_device_id'] as String? ?? '', detail: 'policy v$incomingVersion');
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
      [newId, entity, entityId, localOp.isEmpty ? '' : localOp.first['id'], remoteOpId, conflictType, now, canonicalJson(detail)],
    );
    audit('sync.conflict', entityId, details: '$entity/$conflictType');
  }

  // ------------------------------------------------------------------ conflicts

  List<SyncConflict> syncConflicts({bool openOnly = true}) {
    require('licensing', 'view');
    return database.query(
      "SELECT * FROM sync_conflicts ${openOnly ? "WHERE status='open'" : ''} ORDER BY created_at DESC",
    ).map(SyncConflict.fromRow).toList();
  }

  Map<String, Object?>? conflictDetail(String conflictId) {
    require('licensing', 'view');
    final rows = database.query('SELECT detail FROM sync_conflicts WHERE id=?', [conflictId]);
    if (rows.isEmpty || (rows.first['detail'] as String).isEmpty) return null;
    return jsonDecode(rows.first['detail'] as String) as Map<String, Object?>;
  }

  /// Owner-only resolution. `keepLocal` re-publishes the local row; otherwise the remote payload wins.
  void resolveConflict(String conflictId, {required bool keepLocal, String note = ''}) {
    require('licensing', 'edit');
    if (!isOwner) throw StateError('حل التعارضات من صلاحية المالك فقط');
    final rows = database.query('SELECT * FROM sync_conflicts WHERE id=?', [conflictId]);
    if (rows.isEmpty) throw StateError('التعارض غير موجود');
    final conflict = rows.first;
    if (conflict['status'] != 'open') throw StateError('تمت معالجة هذا التعارض مسبقاً');
    final entity = conflict['entity'] as String;
    final entityId = conflict['entity_id'] as String;
    final table = _syncTables[entity];
    final detail = jsonDecode(conflict['detail'] as String) as Map<String, Object?>;
    database.transaction(() {
      if (keepLocal) {
        if (table != null) {
          final local = database.query('SELECT * FROM $table WHERE id=?', [entityId]);
          if (local.isNotEmpty) {
            enqueueOperation(entity: entity, entityId: entityId, action: 'update', payload: local.first);
          }
        }
      } else {
        final remote = (detail['remote'] as Map<String, Object?>?)?['payload'] as Map<String, Object?>?;
        if (table != null && remote != null) {
          final columns = database.query('PRAGMA table_info($table)').map((r) => r['name'] as String).toSet();
          final fields = <String, Object?>{};
          for (final e in remote.entries) {
            if (columns.contains(e.key) && e.key != 'id') fields[e.key] = e.value;
          }
          if (fields.isNotEmpty) {
            database.execute(
              'UPDATE $table SET ${fields.keys.map((n) => '$n=?').join(',')} WHERE id=?',
              [...fields.values, entityId],
            );
          }
        }
        if (entity == 'appointment') {
          database.execute("UPDATE appointments SET commit_state='committed' WHERE id=?", [entityId]);
        }
        if (entity == 'payment' || entity == 'refund' || entity == 'invoice') {
          markEntityCommitted(entity, entityId);
        }
      }
      database.execute(
        "UPDATE sync_conflicts SET status='resolved',resolved_at=?,detail=? WHERE id=?",
        [now, canonicalJson({...detail, 'resolution': keepLocal ? 'local' : 'remote', 'note': note, 'resolved_by': currentUserId}), conflictId],
      );
      audit('sync.conflict.resolve', entityId, details: '${keepLocal ? 'local' : 'remote'} $note');
    });
    updated();
  }

  // ------------------------------------------------------------------ diagnostics

  void recordSyncEvent({required String direction, required String deviceId, required String detail}) {
    database.execute(
      'INSERT INTO sync_events(id,direction,device_id,detail,created_at) VALUES(?,?,?,?,?)',
      [newId, direction, deviceId, detail, now],
    );
  }

  List<Map<String, Object?>> syncEvents({int limit = 100}) =>
      database.query('SELECT * FROM sync_events ORDER BY created_at DESC LIMIT ?', [limit]);

  List<Map<String, Object?>> get peerStates =>
      database.query('SELECT s.*,d.name,d.status FROM sync_peer_state s LEFT JOIN devices d ON d.id=s.device_id ORDER BY d.name');

  /// Trusted peers this device can talk to right now.
  List<Device> get syncPeers {
    require('licensing', 'view');
    return database.query(
      "SELECT * FROM devices WHERE status='active' AND id!=? AND id NOT IN (SELECT device_id FROM device_revocations) ORDER BY name",
      [identity.deviceId],
    ).map((r) => Device.fromRow(r, selfId: identity.deviceId)).toList();
  }
}