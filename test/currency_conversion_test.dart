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
}
