import 'dart:io';
import 'dart:typed_data';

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

  test('Dental lab orders log automatic expenses and update status', () async {
    final patient = env.store.addPatient(
      name: 'أحمد السعيد',
      phone: '0933111222',
      sex: 'male',
    );

    // 1. Add dental lab order
    final order = env.store.addDentalLabOrder(
      patientId: patient.id,
      tooth: 16,
      labName: 'مخبر النخبة للتعويضات',
      workType: 'تاج زيركونيا',
      shade: 'A2',
      costMinor: 500000, // 5,000
      expectedAt: DateTime.now().add(const Duration(days: 4)),
      notes: 'حواف دقيقة',
    );

    expect(order.tooth, 16);
    expect(order.labName, 'مخبر النخبة للتعويضات');
    expect(order.status, 'sent');
    expect(order.isActive, isTrue);

    // Verify order is retrievable
    final orders = env.store.dentalLabOrders(patientId: patient.id, tooth: 16);
    expect(orders.length, 1);
    expect(orders.first.id, order.id);

    // Verify expense entry was logged automatically
    final labExpenses = env.store.expenses(category: 'lab_fees');
    expect(labExpenses.length, 1);
    expect(labExpenses.first.amountMinor, 500000);
    expect(labExpenses.first.vendor, 'مخبر النخبة للتعويضات');
    expect(labExpenses.first.invoiceNo, contains(order.id));

    // Update status to received
    env.store.updateDentalLabOrderStatus(
      order.id,
      'received',
      receivedAt: DateTime.now(),
    );

    final updated = env.store.dentalLabOrders(patientId: patient.id, tooth: 16).first;
    expect(updated.status, 'received');
    expect(updated.receivedAt, isNotNull);
    expect(updated.isActive, isTrue);

    // Update status to fitted
    env.store.updateDentalLabOrderStatus(order.id, 'fitted');
    final fitted = env.store.dentalLabOrders(patientId: patient.id, tooth: 16).first;
    expect(fitted.status, 'fitted');
    expect(fitted.isActive, isFalse);
  });

  test('Procedure consumables and tooth profitability calculation', () async {
    final patient = env.store.addPatient(
      name: 'سمير خوري',
      phone: '0944555666',
      sex: 'male',
    );

    // 1. Add procedure with add-on
    env.store.addProcedure(
      patientId: patient.id,
      tooth: 24,
      surface: 'whole',
      procedureName: 'تاج خزفي',
      priceMinor: 1700000, // 17,000 total
      addonName: 'وتد فايبر وتثبيت خاص',
      addonPriceMinor: 200000, // 2,000 addon
      notes: 'معالجة سنية شاملة',
    );

    // 2. Add lab order for tooth 24
    env.store.addDentalLabOrder(
      patientId: patient.id,
      tooth: 24,
      labName: 'مخبر الأندلس',
      workType: 'تاج إيماكس',
      costMinor: 500000, // 5,000 lab fee
    );

    // 3. Add consumables for tooth 24
    env.store.addProcedureConsumable(
      patientId: patient.id,
      tooth: 24,
      materialName: 'كاربولة بنج ليدوكائين 2%',
      qty: 2.0,
      unit: 'كاربولة',
      costMinor: 60000, // 600
    );

    env.store.addProcedureConsumable(
      patientId: patient.id,
      tooth: 24,
      materialName: 'سمنت لاصق زجاجي',
      qty: 1.0,
      unit: 'غرام',
      costMinor: 40000, // 400
    );

    final consumables = env.store.procedureConsumables(patientId: patient.id, tooth: 24);
    expect(consumables.length, 2);

    // 4. Calculate tooth profitability
    final profit = env.store.calculateToothProfitability(patientId: patient.id, tooth: 24);
    expect(profit.revenueMinor, 1700000);
    expect(profit.labCostMinor, 500000);
    expect(profit.consumablesCostMinor, 100000);
    // Net profit = 17,000 - 5,000 - 1,000 = 11,000 (1,100,000 minor)
    expect(profit.netProfitMinor, 1100000);
  });

  test('Clinic expenses breakdown: medical purchases, hospitality, and net profit', () async {
    // 1. Add medical purchases
    env.store.addExpense(
      category: 'medical_purchases',
      amountMinor: 800000,
      description: 'شراء كراتين كفوف وشاش ومواد تعقيم',
      vendor: 'مؤسسة التجهيزات الطبية الحديثة',
      invoiceNo: 'MED-2026-101',
    );

    // 2. Add hospitality expense
    env.store.addExpense(
      category: 'hospitality',
      amountMinor: 150000,
      description: 'ضيافة العيادة: بن قهوة وشاي وسكر ومياه معدنية',
      vendor: 'سوبرماركت المدينة',
      invoiceNo: 'HOSP-44',
    );

    // 3. Query profit breakdown
    final breakdown = env.store.clinicProfitBreakdown();
    expect(breakdown.medicalPurchases, 800000);
    expect(breakdown.hospitality, 150000);
    expect(breakdown.totalExpenses, greaterThanOrEqualTo(950000));
  });

  test('Service pricing catalog and custom service addition', () async {
    // Default catalog includes DEN-CROWN, DEN-RCT, etc.
    final catalog = env.store.serviceCatalog();
    expect(catalog.any((s) => s.code == 'DEN-CROWN'), isTrue);

    // Add new service item
    final item = env.store.addServiceItem(
      code: 'DEN-VENEER-E',
      name: 'فينير إيماكس تجميلي',
      specialty: 'dental',
      defaultPriceMinor: 2500000,
    );

    expect(item.code, 'DEN-VENEER-E');
    expect(item.defaultPriceMinor, 2500000);

    // Update service price
    env.store.setServicePrice(
      serviceId: item.id,
      newPriceMinor: 2800000,
      reason: 'تحديث سعر المواد الخام التجميلية',
    );

    final updated = env.store.serviceById(item.id);
    expect(updated?.defaultPriceMinor, 2800000);
  });

  test('Attachment support for local images (PNG/JPG) with encryption & deletion', () async {
    final patient = env.store.addPatient(
      name: 'رانيا منصور',
      phone: '0988777666',
      sex: 'female',
    );

    // Create a dummy image file
    final tmpDir = await Directory.systemTemp.createTemp('clinit_img_');
    final imgFile = File('${tmpDir.path}${Platform.pathSeparator}xray_sample.jpg');
    final dummyBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4, 5, 0xFF, 0xD9]);
    await imgFile.writeAsBytes(dummyBytes);

    // Add attachment
    final att = await env.store.addAttachment(
      patientId: patient.id,
      filePath: imgFile.path,
    );

    expect(att['filename'], 'xray_sample.jpg');

    final list = env.store.attachmentsFor(patient.id);
    expect(list.length, 1);
    expect(list.first['mime'], 'image/jpeg');

    // Read back and verify decrypted bytes
    final readBytes = await env.store.readAttachment(att['id'] as String);
    expect(readBytes, dummyBytes);

    // Delete attachment
    env.store.deleteAttachment(att['id'] as String);
    expect(env.store.attachmentsFor(patient.id), isEmpty);

    if (tmpDir.existsSync()) {
      tmpDir.deleteSync(recursive: true);
    }
  });
}
