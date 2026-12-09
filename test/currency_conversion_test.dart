import 'package:clinit/storage/clinic_store.dart';
import 'package:clinit/domain/rules.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  late TestEnv env;

  setUp(() async {
    env = await TestEnv.create();
    await env.configure();
    await env.store.login('owner', TestEnv.password);
  });

  tearDown(() async => env.dispose());

  test('seeded service prices prevent silent relabeling of the ledger', () {
    expect(env.store.database.query(
      'SELECT 1 FROM service_catalog WHERE default_price_minor<>0 LIMIT 1',
    ), isNotEmpty);
    expect(() => env.store.updateClinicInfo(currency: 'SYP'), throwsStateError);
    expect(env.store.currency, 'USD');
  });

  test('historical invoice, payment and expense never change denomination', () {
    final patient = env.store.addPatient(name: 'مريض مالي وهمي', sex: 'male');
    final invoice = env.store.createInvoice(
      patientId: patient.id,
      lines: const [InvoiceLineInput(description: 'إجراء تجريبي', quantity: 1, unitMinor: 15000)],
    );
    final payment = env.store.collectPayment(
      invoiceId: invoice.id,
      amountMinor: 6000,
      method: 'cash',
      idempotencyKey: 'currency-invariant-payment',
    );
    final expense = env.store.addExpense(
      category: 'مواد', description: 'مصروف تجريبي', amountMinor: 4200,
    );

    expect(() => env.store.updateClinicInfo(
      currency: 'SYP', conversionFactor: 15000,
      exchangeRateExplanation: 'سعر تجريبي',
    ), throwsStateError);

    expect(env.store.currency, 'USD');
    expect(env.store.invoiceById(invoice.id)!.totalMinor, 15000);
    expect(env.store.invoiceById(invoice.id)!.paidMinor, 6000);
    expect(env.store.database.query('SELECT amount_minor FROM payments WHERE id=?', [payment.id]).single['amount_minor'], 6000);
    expect(env.store.database.query('SELECT amount_minor FROM expenses WHERE id=?', [expense.id]).single['amount_minor'], 4200);
    expect(env.store.database.query('PRAGMA foreign_key_check'), isEmpty);
  });

  test('reporting currency converts for display without changing stored invoice', () {
    final patient = env.store.addPatient(name: 'مريض تقرير وهمي', sex: 'male');
    final invoice = env.store.createInvoice(
      patientId: patient.id,
      lines: const [InvoiceLineInput(description: 'إجراء وهمي', quantity: 1, unitMinor: 12345)],
    );
    env.store.setReportingCurrency(currencyCode: 'SYP', rate: '15000');

    expect(env.store.reportingCurrency, 'SYP');
    expect(env.store.reportMinor(12345), 185175000);
    expect(env.store.invoiceById(invoice.id)!.totalMinor, 12345);
    expect(env.store.currency, 'USD');
    expect(env.store.auditEvents().any((event) => event.event == 'currency.reporting'), isTrue);
  });

  test('decimal reporting rates round minor units deterministically', () {
    expect(MoneyRules.convertForDisplay(101, '1.005'), 102);
    expect(MoneyRules.convertForDisplay(-101, '1.005'), -102);
    expect(() => MoneyRules.convertForDisplay(100, '0'), throwsFormatException);
    expect(() => MoneyRules.convertForDisplay(100, '1.1234567'), throwsFormatException);
  });
}
