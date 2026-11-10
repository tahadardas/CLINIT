import 'package:clinit/storage/clinic_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  late TestEnv env;

  setUp(() async {
    env = await TestEnv.create();
    await env.configure();
    await env.store.login('owner', TestEnv.password);
  });

  tearDown(() async {
    await env.dispose();
  });

  test('تغيير العملة دون إدخال سعر صرف صالح يرمي استثناء ويمنع التغيير الصامت', () async {
    expect(env.store.currency, 'USD');

    // Attempting to change currency without conversionFactor must throw ArgumentError
    expect(
      () => env.store.updateClinicInfo(currency: 'SYP'),
      throwsA(isA<ArgumentError>().having(
        (e) => e.message,
        'message',
        contains('تغيير عملة العيادة يتطلب إدخال سعر صرف صالح'),
      )),
    );

    // Negative or zero conversion factor must also fail
    expect(
      () => env.store.updateClinicInfo(currency: 'SYP', conversionFactor: 0),
      throwsA(isA<ArgumentError>()),
    );

    expect(
      () => env.store.updateClinicInfo(currency: 'SYP', conversionFactor: -1500),
      throwsA(isA<ArgumentError>()),
    );

    // Currency remains USD
    expect(env.store.currency, 'USD');
  });

  test('تحويل العملة من SYP إلى USD ومن USD إلى SYP يحدّث المصاريف والفواتير والمدفوعات بدقة', () async {
    // 1. Change initial currency to SYP using 1:1 since database is fresh
    env.store.updateClinicInfo(
      currency: 'SYP',
      conversionFactor: 1.0,
      exchangeRateExplanation: 'ضبط أولي',
    );
    expect(env.store.currency, 'SYP');

    // 2. Record an expense of 500,000 SYP (50,000,000 minor)
    final expense = env.store.addExpense(
      category: 'ضيافة ومستهلكات',
      description: 'قهوة وشاي ومستلزمات عيادة',
      amountMinor: 50000000, // 500,000 SYP
    );
    expect(expense.amountMinor, 50000000);

    // 3. Register patient and issue invoice of 1,500,000 SYP (150,000,000 minor)
    final patient = env.store.addPatient(name: 'مريض الفحص المالي', sex: 'male', phone: '0911223344');
    final invoice = env.store.createInvoice(
      patientId: patient.id,
      lines: [
        InvoiceLineInput(description: 'معالجة سنية شاملة', quantity: 1, unitMinor: 150000000),
      ],
    );
    expect(invoice.totalMinor, 150000000);

    // 4. Collect a payment of 600,000 SYP (60,000,000 minor)
    final payment = env.store.collectPayment(
      invoiceId: invoice.id,
      amountMinor: 60000000,
      method: 'cash',
      idempotencyKey: 'pay-test-1',
    );
    expect(payment.amountMinor, 60000000);

    // Verify initial values
    expect(env.store.expenses().first.amountMinor, 50000000);
    expect(env.store.invoices().first.totalMinor, 150000000);
    expect(env.store.invoices().first.paidMinor, 60000000);

    // 5. Convert currency to USD with exchange rate: 1 USD = 15,000 SYP (factor = 1.0 / 15000)
    final toUsdFactor = 1.0 / 15000.0;
    env.store.updateClinicInfo(
      currency: 'USD',
      conversionFactor: toUsdFactor,
      exchangeRateExplanation: '1 USD = 15,000 SYP',
    );

    expect(env.store.currency, 'USD');

    // 6. Verify converted amounts in USD:
    // Expense: 500,000 SYP / 15,000 = 33.33 USD (3,333 minor)
    final convertedExpenses = env.store.expenses();
    expect(convertedExpenses.first.amountMinor, 3333);

    // Invoice: 1,500,000 SYP / 15,000 = 100.00 USD (10,000 minor)
    final convertedInvoices = env.store.invoices();
    expect(convertedInvoices.first.totalMinor, 10000);

    // Payment: 600,000 SYP / 15,000 = 40.00 USD (4,000 minor)
    expect(convertedInvoices.first.paidMinor, 4000);
    expect(convertedInvoices.first.remainingMinor, 6000);

    // 7. Verify audit event
    final audit = env.store.auditEvents();
    final convAudit = audit.where((a) => a.event == 'currency.converted').toList();
    expect(convAudit, isNotEmpty);
    expect(convAudit.first.details, contains('من SYP إلى USD'));
    expect(convAudit.first.details, contains('1 USD = 15,000 SYP'));

    // 8. Convert back from USD to SYP with exchange rate: 1 USD = 15,000 SYP (factor = 15000)
    env.store.updateClinicInfo(
      currency: 'SYP',
      conversionFactor: 15000.0,
      exchangeRateExplanation: '1 USD = 15,000 SYP',
    );

    expect(env.store.currency, 'SYP');
    // 33.33 USD * 15,000 = 499,950 SYP (~500,000)
    expect(env.store.expenses().first.amountMinor, (3333 * 15000));
    // 100 USD * 15,000 = 1,500,000 SYP
    expect(env.store.invoices().first.totalMinor, 150000000);
    // 40 USD * 15,000 = 600,000 SYP
    expect(env.store.invoices().first.paidMinor, 60000000);
  });
}
