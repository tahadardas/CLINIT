import 'package:clinit/clinical/specialty/specialty_module.dart';
import 'package:clinit/storage/clinic_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  late TestEnv env;

  setUp(() async {
    env = await TestEnv.create();
    await env.configure();
  });

  tearDown(() async {
    await env.dispose();
  });

  test('Specialty SDK registers dental and orthopedics modules (REQ-MOD-002, REQ-MOD-005)', () {
    final registry = SpecialtyRegistry.instance;
    expect(registry.hasModule('dental'), isTrue);
    expect(registry.hasModule('orthopedics'), isTrue);

    final ortho = registry.get('orthopedics')!;
    expect(ortho.moduleId, 'orthopedics');
    expect(ortho.declaredPermissions, contains('orthopedics:view'));
    expect(ortho.declaredPermissions, contains('orthopedics:create'));
    expect(ortho.clinicalResources, contains('orthopedic_bones'));
    expect(ortho.formDefinitions, contains('ORTHO-EXAM'));
    expect(ortho.localizedLabels['name_ar'], 'طب وجراحة العظام والمفاصل');
  });

  test('Orthopedic bone diagnosis, ROM, and healing stage management', () {
    final patient = env.store.addPatient(
      name: 'سامر الحلبي',
      phone: '0944111333',
      sex: 'male',
    );

    // 1. Record an acute femur fracture
    final bone = env.store.saveOrthopedicBone(
      patientId: patient.id,
      boneId: 'femur_r',
      boneName: 'عظم الفخذ الأيمن',
      region: 'lower_limb',
      conditionType: 'fracture',
      classification: 'كسر متبدل في الثلث الأوسط مع إزاحة Gustilo I',
      romDegrees: 'عطف 45° - بسط 0° مع ألم شديد',
      healingStage: 'acute',
      notes: 'التروية الدموية سليمة، نبض الشريان الظنبوبي محسوس.',
      status: 'active',
    );

    expect(bone.boneId, 'femur_r');
    expect(bone.conditionType, 'fracture');
    expect(bone.healingStage, 'acute');
    expect(bone.conditionLabel, 'كسر عظمي');
    expect(bone.status, 'active');

    // 2. Retrieve bone by code
    final fetched = env.store.orthopedicBoneByCode(patientId: patient.id, boneId: 'femur_r');
    expect(fetched, isNotNull);
    expect(fetched!.classification, contains('Gustilo I'));

    // 3. Update healing progress to soft callus
    final updated = env.store.saveOrthopedicBone(
      patientId: patient.id,
      boneId: 'femur_r',
      boneName: 'عظم الفخذ الأيمن',
      region: 'lower_limb',
      conditionType: 'fracture',
      classification: 'كسر في طور الالتئام',
      romDegrees: 'عطف 90° - بسط 0°',
      healingStage: 'soft_callus',
      notes: 'بدء تشكل دشبذ لين على صورة الأشعة بعد 3 أسابيع.',
      status: 'healing',
    );

    expect(updated.id, bone.id); // Same bone record updated
    expect(updated.healingStage, 'soft_callus');
    expect(updated.healingStageLabel, contains('دشبذ لين'));
  });

  test('Orthopedic surgery with automatic billing and add-on pricing', () {
    final patient = env.store.addPatient(
      name: 'خالد المنصور',
      phone: '0955222444',
      sex: 'male',
    );

    // Record an ORIF surgery with add-on titanium plate charge
    final proc = env.store.addOrthopedicProcedure(
      patientId: patient.id,
      boneId: 'femur_r',
      procedureType: 'orif',
      title: 'رد مفتوح وتثبيت داخلي بشريحة تشريحية وبراغي',
      implantType: 'plate_screws',
      costMinor: 65000, // $650.00
      addonPriceMinor: 15000, // $150.00 add-on
      addonName: 'صفائح تيتانيوم تشريحية خاصة LCP',
      notes: 'تم التثبيت بـ 8 براغي قشرية مع رد تشريحي كامل.',
      shouldInvoice: true,
    );

    expect(proc.boneId, 'femur_r');
    expect(proc.costMinor, 65000);
    expect(proc.addonPriceMinor, 15000);
    expect(proc.totalChargedMinor, 80000);
    expect(proc.invoiceId, isNotEmpty);

    // Verify invoice was generated and linked
    final invoices = env.store.invoices(patientId: patient.id);
    expect(invoices.length, 1);
    expect(invoices.first.totalMinor, 80000);
    expect(invoices.first.id, proc.invoiceId);
  });

  test('Bone consumables deduction and net profitability calculation', () {
    final patient = env.store.addPatient(
      name: 'عمر القاسم',
      phone: '0966333555',
      sex: 'male',
    );

    // 1. Record surgery with revenue = $1000.00 (100000 minor)
    env.store.addOrthopedicProcedure(
      patientId: patient.id,
      boneId: 'tibia_r',
      procedureType: 'im_nail',
      title: 'تثبيت بمسمار نخاعي مقفل IM Nail',
      implantType: 'im_nail',
      costMinor: 85000,
      addonPriceMinor: 15000,
      shouldInvoice: true,
    );

    // 2. Add consumed implants:
    // - IM Nail: $300.00 (30000 minor)
    env.store.addOrthopedicConsumable(
      patientId: patient.id,
      boneId: 'tibia_r',
      materialName: 'مسمار نخاعي تيتانيوم مقفل',
      qty: 1.0,
      unit: 'قطعة',
      unitCostMinor: 30000,
    );

    // - Locking Screws: 4 screws x $20.00 = $80.00 (8000 minor)
    env.store.addOrthopedicConsumable(
      patientId: patient.id,
      boneId: 'tibia_r',
      materialName: 'براغي إقفال Locking Screws',
      qty: 4.0,
      unit: 'برغي',
      unitCostMinor: 2000,
    );

    // 3. Verify consumables logged
    final consumables = env.store.orthopedicConsumables(patientId: patient.id, boneId: 'tibia_r');
    expect(consumables.length, 2);

    // 4. Calculate bone profitability
    final profit = env.store.calculateBoneProfitability(patientId: patient.id, boneId: 'tibia_r');
    expect(profit.revenueMinor, 100000); // $1000.00
    expect(profit.consumablesCostMinor, 38000); // $380.00 (30000 + 8000)
    expect(profit.netProfitMinor, 62000); // $620.00 net profit
  });

  test('Deleting orthopedic procedure reverses invoice and restores financial integrity', () {
    final patient = env.store.addPatient(
      name: 'ياسين النجار',
      phone: '0977444666',
      sex: 'male',
    );

    final proc = env.store.addOrthopedicProcedure(
      patientId: patient.id,
      boneId: 'radius_r',
      procedureType: 'casting',
      title: 'جبيرة ساعد Fiberglass',
      costMinor: 6000,
      shouldInvoice: true,
    );

    expect(env.store.invoices(patientId: patient.id).length, 1);

    // Delete procedure (e.g. error correction by physician)
    env.store.deleteOrthopedicProcedure(proc.id);

    expect(env.store.orthopedicProcedures(patientId: patient.id).length, 0);
    expect(env.store.invoices(patientId: patient.id).length, 0);
  });
}
