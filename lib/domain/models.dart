import 'dart:convert';

import 'rules.dart';

DateTime? _dt(Object? v) {
  if (v == null || v == '') return null;
  return DateTime.tryParse(v.toString())?.toLocal();
}

DateTime _dtReq(Object? v) => _dt(v) ?? DateTime.fromMillisecondsSinceEpoch(0);

int _int(Object? v) => (v as num?)?.toInt() ?? 0;
String _str(Object? v) => v?.toString() ?? '';

class User {
  const User({
    required this.id,
    required this.name,
    required this.role,
    required this.active,
    required this.failedAttempts,
    required this.lockedUntil,
    required this.specialty,
    required this.createdAt,
    required this.lastLoginAt,
  });

  final String id;
  final String name;
  final String role;
  final bool active;
  final int failedAttempts;
  final DateTime? lockedUntil;
  final String specialty;
  final DateTime createdAt;
  final DateTime? lastLoginAt;

  bool get isLocked => lockedUntil != null && lockedUntil!.isAfter(DateTime.now());
  String get roleLabel => roleLabels[role] ?? role;

  factory User.fromRow(Map<String, Object?> r) => User(
        id: _str(r['id']),
        name: _str(r['name']),
        role: _str(r['role']),
        active: _int(r['active']) == 1,
        failedAttempts: _int(r['failed_attempts']),
        lockedUntil: _dt(r['locked_until']),
        specialty: _str(r['specialty']),
        createdAt: _dtReq(r['created_at']),
        lastLoginAt: _dt(r['last_login_at']),
      );
}

class Patient {
  const Patient({
    required this.id,
    required this.mrn,
    required this.name,
    this.latinName = '',
    this.alias = '',
    required this.sex,
    required this.birth,
    required this.phone,
    required this.email,
    required this.address,
    required this.nationalId,
    required this.occupation,
    required this.emergencyName,
    required this.emergencyPhone,
    required this.bloodType,
    required this.allergies,
    required this.history,
    required this.notes,
    required this.active,
    required this.createdAt,
    required this.updatedAt,
    required this.version,
    this.registrationState = 'committed',
  });

  final String id;
  final String mrn;
  final String name;
  final String latinName;
  final String alias;
  final String sex;
  final String birth;
  final String phone;
  final String email;
  final String address;
  final String nationalId;
  final String occupation;
  final String emergencyName;
  final String emergencyPhone;
  final String bloodType;
  final String allergies;
  final String history;
  final String notes;
  final bool active;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int version;
  final String registrationState;

  int? get age => PatientRules.ageFrom(birth);
  String get ageGroup => PatientRules.ageGroup(age);
  String get sexLabel => PatientRules.sexLabel(sex);
  String get initial => name.trim().isEmpty ? '?' : name.trim().substring(0, 1);

  factory Patient.fromRow(Map<String, Object?> r) => Patient(
        id: _str(r['id']),
        mrn: _str(r['mrn']),
        name: _str(r['name']),
        latinName: _str(r['latin_name']),
        alias: _str(r['alias']),
        sex: _str(r['sex']),
        birth: _str(r['birth']),
        phone: _str(r['phone']),
        email: _str(r['email']),
        address: _str(r['address']),
        nationalId: _str(r['national_id']),
        occupation: _str(r['occupation']),
        emergencyName: _str(r['emergency_name']),
        emergencyPhone: _str(r['emergency_phone']),
        bloodType: _str(r['blood_type']),
        allergies: _str(r['allergies']),
        history: _str(r['history']),
        notes: _str(r['notes']),
        active: _int(r['active']) == 1,
        createdAt: _dtReq(r['created_at']),
        updatedAt: _dtReq(r['updated_at']),
        version: _int(r['version']),
        registrationState: _str(r['registration_state']).isEmpty ? 'committed' : _str(r['registration_state']),
      );
}

class Appointment {
  const Appointment({
    required this.id,
    required this.patientId,
    required this.patientName,
    required this.patientPhone,
    required this.doctorId,
    required this.doctorName,
    required this.chair,
    required this.start,
    required this.end,
    required this.status,
    required this.commitState,
    required this.reason,
    required this.notes,
    required this.version,
  });

  final String id;
  final String patientId;
  final String patientName;
  final String patientPhone;
  final String doctorId;
  final String doctorName;
  final String chair;
  final DateTime start;
  final DateTime end;
  final String status;
  final String commitState;
  final String reason;
  final String notes;
  final int version;

  String get statusLabel => AppointmentRules.statuses[status] ?? status;
  bool get isPendingCommit => commitState != 'committed';
  bool get isActive => AppointmentRules.blocksSlot(status);
  Duration get duration => end.difference(start);

  factory Appointment.fromRow(Map<String, Object?> r) => Appointment(
        id: _str(r['id']),
        patientId: _str(r['patient_id']),
        patientName: _str(r['patient_name']),
        patientPhone: _str(r['patient_phone']),
        doctorId: _str(r['doctor_id']),
        doctorName: _str(r['doctor_name']),
        chair: _str(r['chair']),
        start: _dtReq(r['start_at']),
        end: _dtReq(r['end_at']),
        status: _str(r['status']),
        commitState: _str(r['commit_state']).isEmpty ? 'committed' : _str(r['commit_state']),
        reason: _str(r['reason']),
        notes: _str(r['notes']),
        version: _int(r['version']),
      );
}

class Encounter {
  const Encounter({
    required this.id,
    required this.patientId,
    required this.patientName,
    required this.doctorId,
    required this.doctorName,
    required this.visitAt,
    required this.complaint,
    required this.notes,
    required this.examination,
    required this.diagnosis,
    required this.plan,
    required this.isSigned,
    required this.signedAt,
    required this.version,
  });

  final String id;
  final String patientId;
  final String patientName;
  final String doctorId;
  final String doctorName;
  final DateTime visitAt;
  final String complaint;
  final String notes;
  final String examination;
  final String diagnosis;
  final String plan;
  final bool isSigned;
  final DateTime? signedAt;
  final int version;

  factory Encounter.fromRow(Map<String, Object?> r) => Encounter(
        id: _str(r['id']),
        patientId: _str(r['patient_id']),
        patientName: _str(r['patient_name']),
        doctorId: _str(r['doctor_id']),
        doctorName: _str(r['doctor_name']),
        visitAt: _dtReq(r['visit_at']),
        complaint: _str(r['complaint']),
        notes: _str(r['notes']),
        examination: _str(r['examination']),
        diagnosis: _str(r['diagnosis']),
        plan: _str(r['plan']),
        isSigned: _int(r['is_signed']) == 1,
        signedAt: _dt(r['signed_at']),
        version: _int(r['version']),
      );
}

class DentalFinding implements DentalFindingLike {
  const DentalFinding({
    required this.id,
    required this.patientId,
    required this.tooth,
    required this.surface,
    required this.condition,
    required this.severity,
    required this.notes,
    required this.doctorId,
    required this.createdAt,
    required this.status,
  });

  final String id;
  final String patientId;
  @override
  final int tooth;
  @override
  final String surface;
  @override
  final String condition;
  final String severity;
  final String notes;
  final String doctorId;
  @override
  final DateTime createdAt;
  final String status;

  String get conditionLabel => DentalRules.conditionLabel(condition);
  String get surfaceLabel => DentalRules.surfaceLabel(surface);

  factory DentalFinding.fromRow(Map<String, Object?> r) => DentalFinding(
        id: _str(r['id']),
        patientId: _str(r['patient_id']),
        tooth: _int(r['tooth']),
        surface: _str(r['surface']),
        condition: _str(r['condition']),
        severity: _str(r['severity']),
        notes: _str(r['notes']),
        doctorId: _str(r['doctor_id']),
        createdAt: _dtReq(r['created_at']),
        status: _str(r['status']).isEmpty ? 'active' : _str(r['status']),
      );
}

class DentalProcedure {
  const DentalProcedure({
    required this.id,
    required this.patientId,
    required this.tooth,
    required this.surface,
    required this.procedureName,
    required this.status,
    required this.priceMinor,
    required this.doctorId,
    required this.plannedAt,
    required this.completedAt,
    required this.notes,
    this.encounterId = '',
    this.attachmentId = '',
    this.addonName = '',
    this.addonPriceMinor = 0,
    this.labOrderId = '',
  });

  final String id;
  final String patientId;
  final int tooth;
  final String surface;
  final String procedureName;
  final String status;
  final int priceMinor;
  final String doctorId;
  final DateTime plannedAt;
  final DateTime? completedAt;
  final String notes;
  final String encounterId;
  final String attachmentId;
  final String addonName;
  final int addonPriceMinor;
  final String labOrderId;

  String get statusLabel => switch (status) {
        'planned' => 'مخطط',
        'in_progress' => 'قيد التنفيذ',
        'completed' => 'مكتمل',
        'cancelled' => 'ملغي',
        _ => status,
      };

  factory DentalProcedure.fromRow(Map<String, Object?> r) => DentalProcedure(
        id: _str(r['id']),
        patientId: _str(r['patient_id']),
        tooth: _int(r['tooth']),
        surface: _str(r['surface']),
        procedureName: _str(r['procedure_name']),
        status: _str(r['status']),
        priceMinor: _int(r['price_minor']),
        doctorId: _str(r['doctor_id']),
        plannedAt: _dtReq(r['planned_at'] ?? r['created_at']),
        completedAt: _dt(r['completed_at']),
        notes: _str(r['notes']),
        encounterId: _str(r['encounter_id']),
        attachmentId: _str(r['attachment_id']),
        addonName: _str(r['addon_name']),
        addonPriceMinor: (r['addon_price_minor'] as int?) ?? 0,
        labOrderId: _str(r['lab_order_id']),
      );
}

class DentalLabOrder {
  const DentalLabOrder({
    required this.id,
    required this.patientId,
    required this.tooth,
    this.procedureId = '',
    required this.labName,
    required this.workType,
    this.shade = '',
    this.notes = '',
    this.costMinor = 0,
    required this.sentAt,
    this.expectedAt,
    this.receivedAt,
    this.status = 'sent',
    required this.createdBy,
    required this.createdAt,
    this.patientName = '',
  });

  final String id;
  final String patientId;
  final int tooth;
  final String procedureId;
  final String labName;
  final String workType;
  final String shade;
  final String notes;
  final int costMinor;
  final DateTime sentAt;
  final DateTime? expectedAt;
  final DateTime? receivedAt;
  final String status;
  final String createdBy;
  final DateTime createdAt;
  final String patientName;

  String get statusLabel => switch (status) {
        'sent' => 'أُرسل للمخبر',
        'in_progress' => 'قيد التصنيع',
        'received' => 'تم الاستلام',
        'fitted' => 'تم التركيب',
        'cancelled' => 'ملغي',
        _ => status,
      };

  bool get isActive => status == 'sent' || status == 'in_progress' || status == 'received';

  factory DentalLabOrder.fromRow(Map<String, Object?> r) => DentalLabOrder(
        id: _str(r['id']),
        patientId: _str(r['patient_id']),
        tooth: (r['tooth'] as int?) ?? 0,
        procedureId: _str(r['procedure_id']),
        labName: _str(r['lab_name']),
        workType: _str(r['work_type']),
        shade: _str(r['shade']),
        notes: _str(r['notes']),
        costMinor: (r['cost_minor'] as int?) ?? 0,
        sentAt: _dtReq(r['sent_at']),
        expectedAt: r['expected_at'] == null ? null : _dt(r['expected_at']),
        receivedAt: r['received_at'] == null ? null : _dt(r['received_at']),
        status: _str(r['status']),
        createdBy: _str(r['created_by']),
        createdAt: _dtReq(r['created_at']),
        patientName: _str(r['patient_name']),
      );
}

class ProcedureConsumable {
  const ProcedureConsumable({
    required this.id,
    required this.procedureId,
    required this.patientId,
    required this.tooth,
    required this.materialName,
    this.qty = 1.0,
    this.unit = 'قطعة',
    this.costMinor = 0,
    required this.createdAt,
    required this.createdBy,
  });

  final String id;
  final String procedureId;
  final String patientId;
  final int tooth;
  final String materialName;
  final double qty;
  final String unit;
  final int costMinor;
  final DateTime createdAt;
  final String createdBy;

  factory ProcedureConsumable.fromRow(Map<String, Object?> r) => ProcedureConsumable(
        id: _str(r['id']),
        procedureId: _str(r['procedure_id']),
        patientId: _str(r['patient_id']),
        tooth: (r['tooth'] as int?) ?? 0,
        materialName: _str(r['material_name']),
        qty: (r['qty'] as num?)?.toDouble() ?? 1.0,
        unit: _str(r['unit']),
        costMinor: (r['cost_minor'] as int?) ?? 0,
        createdAt: _dtReq(r['created_at']),
        createdBy: _str(r['created_by']),
      );
}

class OrthopedicBoneRecord {
  const OrthopedicBoneRecord({
    required this.id,
    required this.patientId,
    required this.boneId,
    required this.boneName,
    required this.region,
    required this.conditionType,
    this.classification = '',
    this.romDegrees = '',
    this.healingStage = 'acute',
    this.notes = '',
    this.status = 'active',
    required this.createdBy,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String patientId;
  final String boneId;
  final String boneName;
  final String region;
  final String conditionType;
  final String classification;
  final String romDegrees;
  final String healingStage;
  final String notes;
  final String status;
  final String createdBy;
  final DateTime createdAt;
  final DateTime updatedAt;

  String get conditionLabel => OrthopedicRules.conditionLabel(conditionType);
  String get healingStageLabel => OrthopedicRules.healingStageLabel(healingStage);
  String get statusLabel => OrthopedicRules.statusLabel(status);

  factory OrthopedicBoneRecord.fromRow(Map<String, Object?> r) => OrthopedicBoneRecord(
        id: _str(r['id']),
        patientId: _str(r['patient_id']),
        boneId: _str(r['bone_id']),
        boneName: _str(r['bone_name']),
        region: _str(r['region']),
        conditionType: _str(r['condition_type']),
        classification: _str(r['classification']),
        romDegrees: _str(r['rom_degrees']),
        healingStage: _str(r['healing_stage']).isEmpty ? 'acute' : _str(r['healing_stage']),
        notes: _str(r['notes']),
        status: _str(r['status']).isEmpty ? 'active' : _str(r['status']),
        createdBy: _str(r['created_by']),
        createdAt: _dtReq(r['created_at']),
        updatedAt: _dtReq(r['updated_at']),
      );
}

class OrthopedicProcedure {
  const OrthopedicProcedure({
    required this.id,
    required this.patientId,
    required this.boneId,
    required this.procedureType,
    required this.title,
    this.implantType = '',
    this.costMinor = 0,
    this.addonPriceMinor = 0,
    this.addonName = '',
    this.invoiceId = '',
    this.notes = '',
    required this.performedBy,
    required this.performedAt,
    required this.createdAt,
  });

  final String id;
  final String patientId;
  final String boneId;
  final String procedureType;
  final String title;
  final String implantType;
  final int costMinor;
  final int addonPriceMinor;
  final String addonName;
  final String invoiceId;
  final String notes;
  final String performedBy;
  final DateTime performedAt;
  final DateTime createdAt;

  int get totalChargedMinor => costMinor + addonPriceMinor;
  String get procedureTypeLabel => OrthopedicRules.procedureTypeLabel(procedureType);
  String get implantTypeLabel => OrthopedicRules.implantTypeLabel(implantType);

  factory OrthopedicProcedure.fromRow(Map<String, Object?> r) => OrthopedicProcedure(
        id: _str(r['id']),
        patientId: _str(r['patient_id']),
        boneId: _str(r['bone_id']),
        procedureType: _str(r['procedure_type']),
        title: _str(r['title']),
        implantType: _str(r['implant_type']),
        costMinor: (r['cost_minor'] as int?) ?? 0,
        addonPriceMinor: (r['addon_price_minor'] as int?) ?? 0,
        addonName: _str(r['addon_name']),
        invoiceId: _str(r['invoice_id']),
        notes: _str(r['notes']),
        performedBy: _str(r['performed_by']),
        performedAt: _dtReq(r['performed_at']),
        createdAt: _dtReq(r['created_at']),
      );
}

class OrthopedicConsumable {
  const OrthopedicConsumable({
    required this.id,
    required this.patientId,
    this.procedureId = '',
    required this.boneId,
    required this.materialName,
    this.qty = 1.0,
    this.unit = 'قطعة',
    this.unitCostMinor = 0,
    this.totalCostMinor = 0,
    required this.createdBy,
    required this.createdAt,
  });

  final String id;
  final String patientId;
  final String procedureId;
  final String boneId;
  final String materialName;
  final double qty;
  final String unit;
  final int unitCostMinor;
  final int totalCostMinor;
  final String createdBy;
  final DateTime createdAt;

  factory OrthopedicConsumable.fromRow(Map<String, Object?> r) => OrthopedicConsumable(
        id: _str(r['id']),
        patientId: _str(r['patient_id']),
        procedureId: _str(r['procedure_id']),
        boneId: _str(r['bone_id']),
        materialName: _str(r['material_name']),
        qty: (r['qty'] as num?)?.toDouble() ?? 1.0,
        unit: _str(r['unit']),
        unitCostMinor: (r['unit_cost_minor'] as int?) ?? 0,
        totalCostMinor: (r['total_cost_minor'] as int?) ?? 0,
        createdBy: _str(r['created_by']),
        createdAt: _dtReq(r['created_at']),
      );
}

class ClinicalReferral {
  const ClinicalReferral({
    required this.id,
    required this.patientId,
    this.patientName = '',
    this.encounterId = '',
    required this.doctorId,
    this.doctorName = '',
    required this.specialty,
    required this.destination,
    required this.reason,
    this.notes = '',
    required this.status,
    this.signedAt,
    required this.createdAt,
    this.version = 1,
  });

  final String id;
  final String patientId;
  final String patientName;
  final String encounterId;
  final String doctorId;
  final String doctorName;
  final String specialty;
  final String destination;
  final String reason;
  final String notes;
  final String status;
  final DateTime? signedAt;
  final DateTime createdAt;
  final int version;

  bool get isSigned => status == 'signed';

  String get statusLabel => switch (status) {
        'draft' => 'مسودة',
        'signed' => 'معتمد وموقع',
        'cancelled' => 'ملغي',
        _ => status,
      };

  factory ClinicalReferral.fromRow(Map<String, Object?> r) => ClinicalReferral(
        id: _str(r['id']),
        patientId: _str(r['patient_id']),
        patientName: _str(r['patient_name']),
        encounterId: _str(r['encounter_id']),
        doctorId: _str(r['doctor_id']),
        doctorName: _str(r['doctor_name']),
        specialty: _str(r['specialty']),
        destination: _str(r['destination']),
        reason: _str(r['reason']),
        notes: _str(r['notes']),
        status: _str(r['status']),
        signedAt: _dt(r['signed_at']),
        createdAt: _dtReq(r['created_at']),
        version: _int(r['version']),
      );
}

// ── Clinical Form Definition ── REQ-INP-005 / REQ-MOD-004 ─────────────────────
class ClinicalFormDefinition {
  const ClinicalFormDefinition({
    required this.id,
    required this.specialty,
    required this.code,
    required this.title,
    required this.description,
    required this.version,
    required this.schemaJson,
    required this.isActive,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String specialty;
  final String code;
  final String title;
  final String description;
  final int version;
  final String schemaJson;
  final bool isActive;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory ClinicalFormDefinition.fromRow(Map<String, Object?> r) =>
      ClinicalFormDefinition(
        id: _str(r['id']),
        specialty: _str(r['specialty']),
        code: _str(r['code']),
        title: _str(r['title']),
        description: _str(r['description']),
        version: _int(r['version']),
        schemaJson: _str(r['schema_json']),
        isActive: _int(r['is_active']) == 1,
        createdAt: _dtReq(r['created_at']),
        updatedAt: _dtReq(r['updated_at']),
      );
}

// ── Clinical Form Response ── REQ-INP-005 / REQ-MOD-004 ───────────────────────
class ClinicalFormResponse {
  const ClinicalFormResponse({
    required this.id,
    required this.formId,
    required this.formCode,
    required this.formTitle,
    required this.formVersion,
    required this.patientId,
    required this.patientName,
    required this.encounterId,
    required this.answersJson,
    required this.status,
    required this.doctorId,
    required this.doctorName,
    required this.signedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String formId;
  final String formCode;
  final String formTitle;
  final int formVersion;
  final String patientId;
  final String patientName;
  final String encounterId;
  final String answersJson;
  final String status;
  final String doctorId;
  final String doctorName;
  final DateTime? signedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isSigned => status == 'completed' || signedAt != null;

  Map<String, dynamic> get answers {
    try {
      final decoded = jsonDecode(answersJson);
      if (decoded is Map<String, dynamic>) return decoded;
      return {};
    } catch (_) {
      return {};
    }
  }

  factory ClinicalFormResponse.fromRow(Map<String, Object?> r) =>
      ClinicalFormResponse(
        id: _str(r['id']),
        formId: _str(r['form_id']),
        formCode: _str(r['form_code']),
        formTitle: _str(r['form_title']),
        formVersion: _int(r['form_version']),
        patientId: _str(r['patient_id']),
        patientName: _str(r['patient_name']),
        encounterId: _str(r['encounter_id']),
        answersJson: _str(r['answers_json']),
        status: _str(r['status']),
        doctorId: _str(r['doctor_id']),
        doctorName: _str(r['doctor_name']),
        signedAt: _dt(r['signed_at']),
        createdAt: _dtReq(r['created_at']),
        updatedAt: _dtReq(r['updated_at']),
      );
}

class Invoice {
  const Invoice({
    required this.id,
    required this.no,
    required this.patientId,
    required this.patientName,
    required this.issuedAt,
    required this.subtotalMinor,
    required this.discountMinor,
    required this.taxMinor,
    required this.totalMinor,
    required this.paidMinor,
    required this.status,
    required this.notes,
    required this.version,
    required this.commitState,
  });

  final String id;
  final String no;
  final String patientId;
  final String patientName;
  final DateTime issuedAt;
  final int subtotalMinor;
  final int discountMinor;
  final int taxMinor;
  final int totalMinor;
  final int paidMinor;
  final String status;
  final String notes;
  final int version;
  final String commitState;

  int get remainingMinor => (totalMinor - paidMinor).clamp(0, totalMinor).toInt();
  bool get isPaid => remainingMinor == 0;
  bool get isVoid => status == 'void';
  bool get isPendingCommit => commitState != 'committed';
  String get statusLabel => switch (status) {
        'unpaid' => 'غير مدفوعة',
        'partially_paid' => 'مدفوعة جزئياً',
        'paid' => 'مدفوعة',
        'void' => 'ملغاة',
        _ => status,
      };

  factory Invoice.fromRow(Map<String, Object?> r) => Invoice(
        id: _str(r['id']),
        no: _str(r['no']),
        patientId: _str(r['patient_id']),
        patientName: _str(r['patient_name']),
        issuedAt: _dtReq(r['issued_at']),
        subtotalMinor: _int(r['subtotal_minor']),
        discountMinor: _int(r['discount_minor']),
        taxMinor: _int(r['tax_minor']),
        totalMinor: _int(r['total_minor']),
        paidMinor: _int(r['paid_minor']),
        status: _str(r['status']),
        notes: _str(r['notes']),
        version: _int(r['version']),
        commitState: _str(r['commit_state']).isEmpty ? 'committed' : _str(r['commit_state']),
      );
}

class InvoiceLine {
  const InvoiceLine({
    required this.id,
    required this.invoiceId,
    required this.serviceId,
    required this.description,
    required this.quantity,
    required this.unitMinor,
    required this.discountMinor,
    required this.taxBp,
    required this.lineTotalMinor,
  });

  final String id;
  final String invoiceId;
  final String serviceId;
  final String description;
  final int quantity;
  final int unitMinor;
  final int discountMinor;
  final int taxBp;
  final int lineTotalMinor;

  factory InvoiceLine.fromRow(Map<String, Object?> r) => InvoiceLine(
        id: _str(r['id']),
        invoiceId: _str(r['invoice_id']),
        serviceId: _str(r['service_id']),
        description: _str(r['description']),
        quantity: _int(r['qty']),
        unitMinor: _int(r['unit_minor'] ?? r['price_minor']),
        discountMinor: _int(r['discount_minor']),
        taxBp: _int(r['tax_bp']),
        lineTotalMinor: _int(r['line_total_minor']),
      );
}

class Payment {
  const Payment({
    required this.id,
    required this.invoiceId,
    required this.invoiceNo,
    required this.patientName,
    required this.amountMinor,
    required this.method,
    required this.receiptNo,
    required this.createdAt,
    required this.userName,
    required this.voidedAt,
    required this.voidReason,
    required this.commitState,
  });

  final String id;
  final String invoiceId;
  final String invoiceNo;
  final String patientName;
  final int amountMinor;
  final String method;
  final String receiptNo;
  final DateTime createdAt;
  final String userName;
  final DateTime? voidedAt;
  final String voidReason;
  final String commitState;

  bool get isVoid => voidedAt != null;
  bool get isPendingCommit => commitState != 'committed';
  String get methodLabel => switch (method) {
        'cash' => 'نقدي',
        'card' => 'بطاقة',
        'bank' => 'تحويل بنكي',
        'insurance' => 'تأمين',
        _ => method,
      };

  factory Payment.fromRow(Map<String, Object?> r) => Payment(
        id: _str(r['id']),
        invoiceId: _str(r['invoice_id']),
        invoiceNo: _str(r['invoice_no']),
        patientName: _str(r['patient_name']),
        amountMinor: _int(r['amount_minor']),
        method: _str(r['method']),
        receiptNo: _str(r['receipt_no']),
        createdAt: _dtReq(r['created_at']),
        userName: _str(r['user_name']),
        voidedAt: _dt(r['voided_at']),
        voidReason: _str(r['void_reason']),
        commitState: _str(r['commit_state']).isEmpty ? 'committed' : _str(r['commit_state']),
      );
}

class ServiceItem {
  const ServiceItem({
    required this.id,
    required this.code,
    required this.name,
    required this.specialty,
    required this.defaultPriceMinor,
    required this.active,
  });

  final String id;
  final String code;
  final String name;
  final String specialty;
  final int defaultPriceMinor;
  final bool active;

  factory ServiceItem.fromRow(Map<String, Object?> r) => ServiceItem(
        id: _str(r['id']),
        code: _str(r['code']),
        name: _str(r['name']),
        specialty: _str(r['specialty']),
        defaultPriceMinor: _int(r['default_price_minor']),
        active: _int(r['active']) == 1,
      );
}

class Device {
  const Device({
    required this.id,
    required this.name,
    required this.platform,
    required this.publicKey,
    required this.fingerprint,
    required this.status,
    required this.joinedAt,
    required this.approvedBy,
    required this.lastSeen,
    required this.role,
    required this.isSelf,
  });

  final String id;
  final String name;
  final String platform;
  final String publicKey;
  final String fingerprint;
  final String status;
  final DateTime? joinedAt;
  final String approvedBy;
  final DateTime? lastSeen;
  final String role;
  final bool isSelf;

  bool get isActive => status == 'active';
  String get statusLabel => switch (status) {
        'active' => 'موثوق',
        'pending' => 'بانتظار الموافقة',
        'revoked' => 'ملغى',
        _ => status,
      };

  factory Device.fromRow(Map<String, Object?> r, {String selfId = ''}) => Device(
        id: _str(r['id']),
        name: _str(r['name']),
        platform: _str(r['platform']),
        publicKey: _str(r['public_key']),
        fingerprint: _str(r['fingerprint']),
        status: _str(r['status']),
        joinedAt: _dt(r['joined_at']),
        approvedBy: _str(r['approved_by']),
        lastSeen: _dt(r['last_seen']),
        role: _str(r['role']),
        isSelf: _str(r['id']) == selfId,
      );
}

class AuditEvent {
  const AuditEvent({
    required this.id,
    required this.actorId,
    required this.actorName,
    required this.event,
    required this.targetId,
    required this.createdAt,
    required this.details,
    required this.prevHash,
    required this.hash,
  });

  final String id;
  final String actorId;
  final String actorName;
  final String event;
  final String targetId;
  final DateTime createdAt;
  final String details;
  final String prevHash;
  final String hash;

  factory AuditEvent.fromRow(Map<String, Object?> r) => AuditEvent(
        id: _str(r['id']),
        actorId: _str(r['actor_id']),
        actorName: _str(r['actor_name']),
        event: _str(r['event']),
        targetId: _str(r['target_id']),
        createdAt: _dtReq(r['created_at']),
        details: _str(r['details']),
        prevHash: _str(r['prev_hash']),
        hash: _str(r['hash']),
      );
}

class SyncConflict {
  const SyncConflict({
    required this.id,
    required this.entity,
    required this.entityId,
    required this.conflictType,
    required this.status,
    required this.createdAt,
    required this.detail,
  });

  final String id;
  final String entity;
  final String entityId;
  final String conflictType;
  final String status;
  final DateTime createdAt;
  final String detail;

  factory SyncConflict.fromRow(Map<String, Object?> r) => SyncConflict(
        id: _str(r['id']),
        entity: _str(r['entity']),
        entityId: _str(r['entity_id']),
        conflictType: _str(r['conflict_type']),
        status: _str(r['status']),
        createdAt: _dtReq(r['created_at']),
        detail: _str(r['detail']),
      );
}

class BackupRun {
  const BackupRun({
    required this.id,
    required this.trigger,
    required this.fileRef,
    required this.status,
    required this.sizeBytes,
    required this.verifiedAt,
    required this.createdAt,
    required this.error,
  });

  final String id;
  final String trigger;
  final String fileRef;
  final String status;
  final int sizeBytes;
  final DateTime? verifiedAt;
  final DateTime createdAt;
  final String error;

  factory BackupRun.fromRow(Map<String, Object?> r) => BackupRun(
        id: _str(r['id']),
        trigger: _str(r['trigger']),
        fileRef: _str(r['file_ref']),
        status: _str(r['status']),
        sizeBytes: _int(r['size_bytes']),
        verifiedAt: _dt(r['verified_at']),
        createdAt: _dtReq(r['created_at']),
        error: _str(r['error']),
      );
}

class DashboardStats {
  const DashboardStats({
    required this.patients,
    required this.todayAppointments,
    required this.waiting,
    required this.outstandingMinor,
    required this.collectedTodayMinor,
    required this.pendingOps,
    required this.conflicts,
    required this.dentalFindings,
  });

  final int patients;
  final int todayAppointments;
  final int waiting;
  final int outstandingMinor;
  final int collectedTodayMinor;
  final int pendingOps;
  final int conflicts;
  final int dentalFindings;
}

class Refund {
  const Refund({
    required this.id,
    required this.invoiceId,
    required this.invoiceNo,
    required this.amountMinor,
    required this.reason,
    required this.approvedBy,
    required this.approverName,
    required this.createdAt,
    required this.commitState,
  });

  final String id;
  final String invoiceId;
  final String invoiceNo;
  final int amountMinor;
  final String reason;
  final String approvedBy;
  final String approverName;
  final DateTime createdAt;
  final String commitState;

  bool get isPendingCommit => commitState != 'committed';

  factory Refund.fromRow(Map<String, Object?> r) => Refund(
        id: _str(r['id']),
        invoiceId: _str(r['invoice_id']),
        invoiceNo: _str(r['invoice_no']),
        amountMinor: _int(r['amount_minor']),
        reason: _str(r['reason']),
        approvedBy: _str(r['approved_by']),
        approverName: _str(r['approver_name']),
        createdAt: _dtReq(r['created_at']),
        commitState: _str(r['commit_state']).isEmpty ? 'committed' : _str(r['commit_state']),
      );
}

class Expense {
  const Expense({
    required this.id,
    required this.category,
    required this.description,
    required this.amountMinor,
    required this.incurredAt,
    required this.userName,
    required this.createdAt,
    this.vendor = '',
    this.invoiceNo = '',
    this.attachmentId = '',
    this.voidedAt,
    this.voidReason = '',
  });

  final String id;
  final String category;
  final String description;
  final int amountMinor;
  final DateTime incurredAt;
  final String userName;
  final DateTime createdAt;
  final String vendor;
  final String invoiceNo;
  final String attachmentId;
  final DateTime? voidedAt;
  final String voidReason;

  String get categoryLabel {
    switch (category) {
      case 'medical_purchases':
        return 'مشتريات طبية';
      case 'hospitality':
        return 'ضيافة ونثريات';
      case 'consumables':
        return 'مستهلكات عيادة';
      case 'lab_fees':
        return 'أجور مخابر أسنان';
      case 'utilities':
        return 'فواتير وخدمات';
      case 'rent':
        return 'إيجار العيادة';
      case 'maintenance':
        return 'صيانة وتجهيزات';
      default:
        return category;
    }
  }

  factory Expense.fromRow(Map<String, Object?> r) => Expense(
        id: _str(r['id']),
        category: _str(r['category']),
        description: _str(r['description']),
        amountMinor: _int(r['amount_minor']),
        incurredAt: _dtReq(r['incurred_at']),
        userName: _str(r['user_name']),
        createdAt: _dtReq(r['created_at']),
        vendor: _str(r['vendor']),
        invoiceNo: _str(r['invoice_no']),
        attachmentId: _str(r['attachment_id']),
        voidedAt: _dt(r['voided_at']),
        voidReason: _str(r['void_reason']),
      );
}

class CashShift {
  const CashShift({
    required this.id,
    required this.openedBy,
    required this.openerName,
    required this.openedAt,
    required this.closedAt,
    required this.openingMinor,
    required this.expectedMinor,
    required this.countedMinor,
    required this.note,
    required this.status,
  });

  final String id;
  final String openedBy;
  final String openerName;
  final DateTime openedAt;
  final DateTime? closedAt;
  final int openingMinor;
  final int expectedMinor;
  final int? countedMinor;
  final String note;
  final String status;

  bool get isOpen => status == 'open';
  int? get varianceMinor => countedMinor == null ? null : countedMinor! - expectedMinor;

  factory CashShift.fromRow(Map<String, Object?> r) => CashShift(
        id: _str(r['id']),
        openedBy: _str(r['opened_by']),
        openerName: _str(r['opener_name']),
        openedAt: _dtReq(r['opened_at']),
        closedAt: _dt(r['closed_at']),
        openingMinor: _int(r['opening_minor']),
        expectedMinor: _int(r['expected_minor']),
        countedMinor: r['counted_minor'] == null ? null : _int(r['counted_minor']),
        note: _str(r['note']),
        status: _str(r['status']),
      );
}
