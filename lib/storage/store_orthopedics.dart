part of 'clinic_store.dart';

/// Orthopedic and Musculoskeletal Clinical Storage Layer.
/// Implements REQ-MOD-002, REQ-MOD-005, and bone-level dossier tracking.
extension ClinicStoreOrthopedics on ClinicStore {
  /// Fetches bone records for a patient, optionally filtered by anatomical region or status.
  List<OrthopedicBoneRecord> orthopedicBones({
    required String patientId,
    String? region,
    String? status,
  }) {
    require('orthopedics', 'view');
    var sql = 'SELECT * FROM orthopedic_bones WHERE patient_id=?';
    final params = <Object?>[patientId];
    if (region != null && region.isNotEmpty && region != 'all') {
      sql += ' AND region=?';
      params.add(region);
    }
    if (status != null && status.isNotEmpty && status != 'all') {
      sql += ' AND status=?';
      params.add(status);
    }
    sql += ' ORDER BY created_at DESC';
    return database.query(sql, params).map(OrthopedicBoneRecord.fromRow).toList();
  }

  /// Fetches a specific bone record by its unique ID.
  OrthopedicBoneRecord? orthopedicBone(String id) {
    require('orthopedics', 'view');
    final rows = database.query('SELECT * FROM orthopedic_bones WHERE id=?', [id]);
    return rows.isEmpty ? null : OrthopedicBoneRecord.fromRow(rows.first);
  }

  /// Fetches the active bone record for a specific bone identifier on a patient.
  OrthopedicBoneRecord? orthopedicBoneByCode({
    required String patientId,
    required String boneId,
  }) {
    require('orthopedics', 'view');
    final rows = database.query(
      'SELECT * FROM orthopedic_bones WHERE patient_id=? AND bone_id=? AND status != \'resolved\' ORDER BY created_at DESC LIMIT 1',
      [patientId, boneId],
    );
    return rows.isEmpty ? null : OrthopedicBoneRecord.fromRow(rows.first);
  }

  /// Saves or updates a bone record with condition, classification, ROM, and healing stage.
  OrthopedicBoneRecord saveOrthopedicBone({
    required String patientId,
    required String boneId,
    required String boneName,
    required String region,
    required String conditionType,
    String classification = '',
    String romDegrees = '',
    String healingStage = 'acute',
    String notes = '',
    String status = 'active',
  }) {
    require('orthopedics', 'create');
    final existing = orthopedicBoneByCode(patientId: patientId, boneId: boneId);
    final timestamp = now;

    if (existing != null) {
      database.transaction(() {
        database.execute(
          'UPDATE orthopedic_bones SET condition_type=?, classification=?, rom_degrees=?, healing_stage=?, notes=?, status=?, updated_at=? WHERE id=?',
          [conditionType, classification, romDegrees, healingStage, notes, status, timestamp, existing.id],
        );

        audit(
          'orthopedic.bone_updated',
          existing.id,
          details: 'تحديث حالة العظمة $boneName ($boneId): $conditionType, $healingStage',
        );

        enqueueOperation(
          entity: 'orthopedic_bone',
          entityId: existing.id,
          action: 'update',
          payload: {
            'id': existing.id,
            'patient_id': patientId,
            'bone_id': boneId,
            'bone_name': boneName,
            'region': region,
            'condition_type': conditionType,
            'classification': classification,
            'rom_degrees': romDegrees,
            'healing_stage': healingStage,
            'notes': notes,
            'status': status,
            'updated_at': timestamp,
          },
        );
      });

      updated();
      return orthopedicBone(existing.id)!;
    }

    final id = 'ob-$newId';
    database.transaction(() {
      database.execute(
        'INSERT INTO orthopedic_bones(id, patient_id, bone_id, bone_name, region, condition_type, classification, rom_degrees, healing_stage, notes, status, created_by, created_at, updated_at) '
        'VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        [id, patientId, boneId, boneName, region, conditionType, classification, romDegrees, healingStage, notes, status, currentUserId, timestamp, timestamp],
      );

      audit(
        'orthopedic.bone_created',
        id,
        details: 'تسجيل كشف عظمة جديدة $boneName ($boneId): $conditionType',
      );

      enqueueOperation(
        entity: 'orthopedic_bone',
        entityId: id,
        action: 'insert',
        payload: {
          'id': id,
          'patient_id': patientId,
          'bone_id': boneId,
          'bone_name': boneName,
          'region': region,
          'condition_type': conditionType,
          'classification': classification,
          'rom_degrees': romDegrees,
          'healing_stage': healingStage,
          'notes': notes,
          'status': status,
          'created_by': currentUserId,
          'created_at': timestamp,
          'updated_at': timestamp,
        },
      );
    });

    updated();
    return orthopedicBone(id)!;
  }

  /// Deletes a bone record.
  void deleteOrthopedicBone(String id) {
    require('orthopedics', 'delete');
    final existing = orthopedicBone(id);
    if (existing == null) return;

    database.transaction(() {
      database.execute('DELETE FROM orthopedic_bones WHERE id=?', [id]);
      audit(
        'orthopedic.bone_deleted',
        id,
        details: 'حذف سجل العظمة ${existing.boneName} (${existing.boneId})',
      );
      enqueueOperation(
        entity: 'orthopedic_bone',
        entityId: id,
        action: 'delete',
        payload: {'id': id, 'deleted': true},
      );
    });

    updated();
  }

  /// Fetches procedures performed on bones for a patient.
  List<OrthopedicProcedure> orthopedicProcedures({
    required String patientId,
    String? boneId,
  }) {
    require('orthopedics', 'view');
    var sql = 'SELECT * FROM orthopedic_procedures WHERE patient_id=?';
    final params = <Object?>[patientId];
    if (boneId != null && boneId.isNotEmpty) {
      sql += ' AND bone_id=?';
      params.add(boneId);
    }
    sql += ' ORDER BY performed_at DESC, created_at DESC';
    return database.query(sql, params).map(OrthopedicProcedure.fromRow).toList();
  }

  /// Records an orthopedic surgery, reduction, cast, or intervention.
  /// Also links to billing when [createInvoice] is true.
  OrthopedicProcedure addOrthopedicProcedure({
    required String patientId,
    required String boneId,
    required String procedureType,
    required String title,
    String implantType = '',
    int costMinor = 0,
    int addonPriceMinor = 0,
    String addonName = '',
    String notes = '',
    DateTime? performedAt,
    bool shouldInvoice = true,
  }) {
    require('orthopedics', 'create');
    final id = 'op-$newId';
    final timestamp = now;
    final performedIso = (performedAt ?? DateTime.now()).toUtc().toIso8601String();
    var invoiceId = '';

    final totalMinor = costMinor + addonPriceMinor;
    if (shouldInvoice && totalMinor > 0) {
      final inv = createInvoice(
        patientId: patientId,
        lines: [
          InvoiceLineInput(
            description: '$title ($boneId)${addonName.isNotEmpty ? ' + $addonName' : ''}',
            quantity: 1,
            unitMinor: totalMinor,
          ),
        ],
        notes: 'فاتورة إجراء عظمية: $title ($boneId)',
        doctorId: currentUserId,
      );
      invoiceId = inv.id;
    }

    database.transaction(() {
      database.execute(
        'INSERT INTO orthopedic_procedures(id, patient_id, bone_id, procedure_type, title, implant_type, cost_minor, addon_price_minor, addon_name, invoice_id, notes, performed_by, performed_at, created_at) '
        'VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        [
          id,
          patientId,
          boneId,
          procedureType,
          title,
          implantType,
          costMinor,
          addonPriceMinor,
          addonName,
          invoiceId,
          notes,
          currentUserId,
          performedIso,
          timestamp,
        ],
      );

      audit(
        'orthopedic.procedure_added',
        id,
        details: 'تنفيذ إجراء عظمي $title على العظمة $boneId بتكلفة $totalMinor',
      );

      enqueueOperation(
        entity: 'orthopedic_procedure',
        entityId: id,
        action: 'insert',
        payload: {
          'id': id,
          'patient_id': patientId,
          'bone_id': boneId,
          'procedure_type': procedureType,
          'title': title,
          'implant_type': implantType,
          'cost_minor': costMinor,
          'addon_price_minor': addonPriceMinor,
          'addon_name': addonName,
          'invoice_id': invoiceId,
          'notes': notes,
          'performed_by': currentUserId,
          'performed_at': performedIso,
          'created_at': timestamp,
        },
      );
    });

    updated();
    final rows = database.query('SELECT * FROM orthopedic_procedures WHERE id=?', [id]);
    return OrthopedicProcedure.fromRow(rows.first);
  }

  /// Deletes an orthopedic procedure.
  void deleteOrthopedicProcedure(String id) {
    require('orthopedics', 'delete');
    final rows = database.query('SELECT * FROM orthopedic_procedures WHERE id=?', [id]);
    if (rows.isEmpty) return;
    final proc = OrthopedicProcedure.fromRow(rows.first);

    database.transaction(() {
      database.execute('DELETE FROM orthopedic_procedures WHERE id=?', [id]);
      if (proc.invoiceId.isNotEmpty) {
        database.execute('DELETE FROM invoice_lines WHERE invoice_id=?', [proc.invoiceId]);
        database.execute('DELETE FROM invoices WHERE id=?', [proc.invoiceId]);
      }
      audit(
        'orthopedic.procedure_deleted',
        id,
        details: 'حذف إجراء عظمي ${proc.title} (${proc.boneId})',
      );
      enqueueOperation(
        entity: 'orthopedic_procedure',
        entityId: id,
        action: 'delete',
        payload: {'id': id, 'deleted': true},
      );
    });

    updated();
  }

  /// Fetches consumables / implants used for a bone.
  List<OrthopedicConsumable> orthopedicConsumables({
    required String patientId,
    String? boneId,
    String? procedureId,
  }) {
    require('orthopedics', 'view');
    var sql = 'SELECT * FROM orthopedic_consumables WHERE patient_id=?';
    final params = <Object?>[patientId];
    if (boneId != null && boneId.isNotEmpty) {
      sql += ' AND bone_id=?';
      params.add(boneId);
    }
    if (procedureId != null && procedureId.isNotEmpty) {
      sql += ' AND procedure_id=?';
      params.add(procedureId);
    }
    sql += ' ORDER BY created_at DESC';
    return database.query(sql, params).map(OrthopedicConsumable.fromRow).toList();
  }

  /// Adds a consumable / implant deduction for a bone.
  OrthopedicConsumable addOrthopedicConsumable({
    required String patientId,
    String procedureId = '',
    required String boneId,
    required String materialName,
    double qty = 1.0,
    String unit = 'قطعة',
    int unitCostMinor = 0,
  }) {
    require('orthopedics', 'create');
    final id = 'oc-$newId';
    final timestamp = now;
    final totalCostMinor = (qty * unitCostMinor).round();

    database.transaction(() {
      database.execute(
        'INSERT INTO orthopedic_consumables(id, patient_id, procedure_id, bone_id, material_name, qty, unit, unit_cost_minor, total_cost_minor, created_by, created_at) '
        'VALUES(?,?,?,?,?,?,?,?,?,?,?)',
        [id, patientId, procedureId, boneId, materialName, qty, unit, unitCostMinor, totalCostMinor, currentUserId, timestamp],
      );

      audit(
        'orthopedic.consumable_added',
        id,
        details: 'إخراج مادة/زرعة عظمية $materialName x$qty على $boneId بتكلفة $totalCostMinor',
      );

      enqueueOperation(
        entity: 'orthopedic_consumable',
        entityId: id,
        action: 'insert',
        payload: {
          'id': id,
          'patient_id': patientId,
          'procedure_id': procedureId,
          'bone_id': boneId,
          'material_name': materialName,
          'qty': qty,
          'unit': unit,
          'unit_cost_minor': unitCostMinor,
          'total_cost_minor': totalCostMinor,
          'created_by': currentUserId,
          'created_at': timestamp,
        },
      );
    });

    updated();
    final rows = database.query('SELECT * FROM orthopedic_consumables WHERE id=?', [id]);
    return OrthopedicConsumable.fromRow(rows.first);
  }

  /// Deletes a logged consumable deduction.
  void deleteOrthopedicConsumable(String id) {
    require('orthopedics', 'delete');
    final rows = database.query('SELECT * FROM orthopedic_consumables WHERE id=?', [id]);
    if (rows.isEmpty) return;

    database.transaction(() {
      database.execute('DELETE FROM orthopedic_consumables WHERE id=?', [id]);
      audit(
        'orthopedic.consumable_deleted',
        id,
        details: 'إلغاء إخراج مادة عظمية $id',
      );
      enqueueOperation(
        entity: 'orthopedic_consumable',
        entityId: id,
        action: 'delete',
        payload: {'id': id, 'deleted': true},
      );
    });

    updated();
  }

  /// Computes bone-level profitability breakdown:
  /// (Revenue, Consumables Cost, Net Profit).
  ({int revenueMinor, int consumablesCostMinor, int netProfitMinor}) calculateBoneProfitability({
    required String patientId,
    required String boneId,
  }) {
    require('orthopedics', 'view');

    final procRows = database.query(
      'SELECT SUM(cost_minor + addon_price_minor) as rev FROM orthopedic_procedures WHERE patient_id=? AND bone_id=?',
      [patientId, boneId],
    );
    final revenueMinor = (procRows.first['rev'] as int?) ?? 0;

    final consumableRows = database.query(
      'SELECT SUM(total_cost_minor) as cost FROM orthopedic_consumables WHERE patient_id=? AND bone_id=?',
      [patientId, boneId],
    );
    final consumablesCostMinor = (consumableRows.first['cost'] as int?) ?? 0;

    final netProfitMinor = revenueMinor - consumablesCostMinor;
    return (
      revenueMinor: revenueMinor,
      consumablesCostMinor: consumablesCostMinor,
      netProfitMinor: netProfitMinor,
    );
  }
}
