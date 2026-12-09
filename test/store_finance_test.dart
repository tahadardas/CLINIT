import 'package:flutter_test/flutter_test.dart';
import 'package:clinit/domain/models.dart';
import 'package:clinit/domain/rules.dart';
import 'package:clinit/storage/clinic_store.dart';
import 'helpers.dart';

void main() {
  late TestEnv env;
  late ClinicStore store;
  late String patientId;

  setUp(() async {
    env = await TestEnv.create();
    store = env.store;
    await env.configure();
    patientId = store.addPatient(name: 'مريض تجريبي', sex: 'male', phone: '0500000000').id;
  });

  tearDown(() async => env.dispose());

  Invoice makeInvoice({int discountBp = 0, String approvedBy = 'owner'}) => store.createInvoice(
        patientId: patientId,
        discountBp: discountBp,
        discountReason: 'خصم معتمد',
        approvedBy: approvedBy,
        lines: const [
          InvoiceLineInput(description: 'حشوة كومبوزيت', quantity: 2, unitMinor: 25050, discountMinor: 2000, taxBp: 1500),
          InvoiceLineInput(description: 'صورة أشعة', quantity: 1, unitMinor: 10000),
        ],
      );

  test('multi-line totals are exact and reproducible from stored lines', () {
    final invoice = makeInvoice(discountBp: 1000, approvedBy: 'owner');
    expect(invoice.subtotalMinor, 60100);
    expect(invoice.discountMinor, 7810);
    expect(invoice.taxMinor, 6494);
    expect(invoice.totalMinor, 58784);
    expect(invoice.no, 'INV-000001');

    final lines = store.invoiceLines(invoice.id);
    expect(lines.length, 2);
    final lineSum = lines.fold<int>(0, (s, l) => s + l.lineTotalMinor);
    expect(lineSum + invoice.taxMinor, invoice.totalMinor);
    expect(invoice.subtotalMinor - invoice.discountMinor + invoice.taxMinor, invoice.totalMinor);
    for (final l in lines) {
      expect(l.lineTotalMinor, MoneyRules.lineTotal(unitMinor: l.unitMinor, quantity: l.quantity, discountMinor: l.discountMinor));
    }
    expect(store.discountApprovals(invoice.id).single['approved_minor'], 7810);
  });

  test('expense cancellation keeps the historical amount and excludes it from profit', () {
    final expense = store.addExpense(category: 'اختبار', amountMinor: 2500);
    expect(store.profitReport().expenses, 2500);
    expect(() => store.deleteExpense(expense.id, reason: ' '), throwsArgumentError);
    store.deleteExpense(expense.id, reason: 'إدخال مكرر');
    expect(store.expenses(), isEmpty);
    final visibleHistory = store.expenses(includeVoided: true).single;
    expect(visibleHistory.amountMinor, 2500);
    expect(visibleHistory.voidedAt, isNotNull);
    expect(visibleHistory.voidReason, 'إدخال مكرر');
    expect(store.profitReport().expenses, 0);
    final saved = store.database.query(
      'SELECT amount_minor,voided_at,void_reason FROM expenses WHERE id=?', [expense.id],
    ).single;
    expect(saved['amount_minor'], 2500);
    expect(saved['voided_at'], isNotNull);
    expect(saved['void_reason'], 'إدخال مكرر');
    expect(() => store.deleteExpense(expense.id, reason: 'ثانية'), throwsStateError);
  });

  test('a line-level discount is also recorded as an approval', () {
    final invoice = makeInvoice();
    expect(invoice.discountMinor, 2000);
    expect(invoice.totalMinor, 58100 + MoneyRules.tax(48100, 1500));
    expect(store.discountApprovals(invoice.id).single['approved_minor'], 2000);
  });

  test('an invoice with no discount at all needs no approval', () {
    final invoice = store.createInvoice(patientId: patientId, lines: const [
      InvoiceLineInput(description: 'فحص', quantity: 1, unitMinor: 1500),
    ]);
    expect(invoice.totalMinor, 1500);
    expect(store.discountApprovals(invoice.id), isEmpty);
  });

  test('discount is refused without an authorized approver', () async {
    final reception = await store.createUser(name: 'موظف استقبال', role: 'receptionist', password: TestEnv.password);
    await store.login(reception.id, TestEnv.password);
    expect(() => makeInvoice(discountBp: 1000, approvedBy: ''), throwsStateError);
    final ok = makeInvoice(discountBp: 1000, approvedBy: 'owner');
    expect(ok.totalMinor, lessThan(60100));
  });

  test('payment idempotency prevents double collection', () {
    final invoice = makeInvoice();
    final a = store.collectPayment(invoiceId: invoice.id, amountMinor: 10000, method: 'cash', idempotencyKey: 'key-1');
    final b = store.collectPayment(invoiceId: invoice.id, amountMinor: 10000, method: 'cash', idempotencyKey: 'key-1');
    expect(a.id, b.id);
    expect(a.receiptNo, 'RCP-000001');
    expect(store.invoiceById(invoice.id)!.paidMinor, 10000);
    expect(store.payments(invoiceId: invoice.id).length, 1);
    expect(
      () => store.collectPayment(invoiceId: invoice.id, amountMinor: 500, method: 'cash', idempotencyKey: 'key-1'),
      throwsStateError,
    );
  });

  test('collection permission matches UI and storage for each role', () async {
    final invoice = makeInvoice();
    final doctor = await store.createUser(name: 'طبيب قبض وهمي', role: 'doctor', password: TestEnv.password);
    final receptionist = await store.createUser(name: 'استقبال قبض وهمي', role: 'receptionist', password: TestEnv.password);
    final accountant = await store.createUser(name: 'محاسب قبض وهمي', role: 'accountant', password: TestEnv.password);
    expect(store.can('billing', 'collect'), isTrue);
    expect(store.can('billing', 'collect', userId: doctor.id), isTrue);
    expect(store.can('billing', 'collect', userId: receptionist.id), isFalse);
    expect(store.can('billing', 'collect', userId: accountant.id), isFalse);
    store.logout();
    await store.login(receptionist.id, TestEnv.password);
    expect(() => store.collectPayment(
      invoiceId: invoice.id, amountMinor: 100, method: 'cash', idempotencyKey: 'denied-reception',
    ), throwsStateError);
    store.logout();
    await store.login(store.loginCandidates.firstWhere((u) => u.role == 'owner').id, TestEnv.password);
    store.overridePermission(receptionist.id, 'billing', 'collect', true);
    store.logout();
    await store.login(receptionist.id, TestEnv.password);
    expect(store.can('billing', 'collect'), isTrue);
    expect(store.collectPayment(
      invoiceId: invoice.id, amountMinor: 100, method: 'cash', idempotencyKey: 'granted-reception',
    ).amountMinor, 100);
  });

  test('partial then full payment settles the invoice', () {
    final invoice = makeInvoice();
    store.collectPayment(invoiceId: invoice.id, amountMinor: 20000, method: 'card', idempotencyKey: 'p1');
    expect(store.invoiceById(invoice.id)!.status, 'partially_paid');
    store.collectPayment(invoiceId: invoice.id, amountMinor: invoice.totalMinor - 20000, method: 'cash', idempotencyKey: 'p2');
    final settled = store.invoiceById(invoice.id)!;
    expect(settled.status, 'paid');
    expect(settled.remainingMinor, 0);
  });

  test('overpayment and voided invoices are rejected', () {
    final invoice = makeInvoice();
    expect(
      () => store.collectPayment(invoiceId: invoice.id, amountMinor: invoice.totalMinor + 1, method: 'cash', idempotencyKey: 'x'),
      throwsStateError,
    );
    store.voidInvoice(invoice.id, 'فاتورة مكررة');
    expect(store.invoiceById(invoice.id)!.isVoid, true);
    expect(
      () => store.collectPayment(invoiceId: invoice.id, amountMinor: 100, method: 'cash', idempotencyKey: 'y'),
      throwsStateError,
    );
  });

  test('void keeps the original row and restores the balance', () {
    final invoice = makeInvoice();
    final payment = store.collectPayment(invoiceId: invoice.id, amountMinor: 15000, method: 'cash', idempotencyKey: 'v1');
    store.voidPayment(payment.id, 'تحصيل خاطئ');
    expect(store.invoiceById(invoice.id)!.paidMinor, 0);
    expect(store.invoiceById(invoice.id)!.status, 'unpaid');
    final all = store.payments(invoiceId: invoice.id, includeVoid: true);
    expect(all.length, 1);
    expect(all.single.isVoid, true);
    expect(all.single.voidReason, 'تحصيل خاطئ');
  });

  test('refund reduces net paid and cannot exceed it', () {
    final invoice = makeInvoice();
    final payment = store.collectPayment(invoiceId: invoice.id, amountMinor: 30000, method: 'cash', idempotencyKey: 'r1');
    final refund = store.issueRefund(
      invoiceId: invoice.id, paymentId: payment.id, amountMinor: 12000, reason: 'رد جزئي', idempotencyKey: 'rf1',
    );
    expect(refund.amountMinor, 12000);
    expect(store.invoiceById(invoice.id)!.paidMinor, 18000);
    expect(
      () => store.issueRefund(invoiceId: invoice.id, amountMinor: 20000, reason: 'رد زائد', idempotencyKey: 'rf2'),
      throwsStateError,
    );
    final replay = store.issueRefund(invoiceId: invoice.id, amountMinor: 12000, reason: 'رد جزئي', idempotencyKey: 'rf1');
    expect(replay.id, refund.id);
    expect(() => store.voidPayment(payment.id, 'إلغاء بعد الرد'), throwsStateError);
  });

  test('owner-granted receptionist collects but cannot read profitability', () async {
    final invoice = makeInvoice();
    final reception = await store.createUser(name: 'موظف استقبال', role: 'receptionist', password: TestEnv.password);
    store.overridePermission(reception.id, 'billing', 'collect', true);
    await store.login(reception.id, TestEnv.password);
    store.collectPayment(invoiceId: invoice.id, amountMinor: 1000, method: 'cash', idempotencyKey: 'rec-1');
    expect(store.can('billing', 'create'), true);
    expect(store.can('profits', 'view'), false);
    expect(() => store.profitReport(), throwsStateError);
    expect(() => store.expenses(), throwsStateError);
    expect(() => store.addExpense(category: 'مستهلكات', amountMinor: 500), throwsStateError);
  });

  test('cash shift reconciles collections and records variance', () {
    final invoice = makeInvoice();
    final shift = store.openShift(openingMinor: 5000);
    store.collectPayment(invoiceId: invoice.id, amountMinor: 20000, method: 'cash', idempotencyKey: 's1', shiftId: shift.id);
    store.collectPayment(invoiceId: invoice.id, amountMinor: 1000, method: 'card', idempotencyKey: 's2', shiftId: shift.id);
    expect(() => store.openShift(), throwsStateError);
    final closed = store.closeShift(countedMinor: 24000);
    expect(closed.expectedMinor, 25000);
    expect(closed.varianceMinor, -1000);
    expect(closed.isOpen, false);
  });

  test('dashboard and profit reports separate billing from profitability', () {
    final invoice = makeInvoice();
    store.collectPayment(invoiceId: invoice.id, amountMinor: 10000, method: 'cash', idempotencyKey: 'd1');
    store.addExpense(category: 'مستهلكات', amountMinor: 2500);
    final stats = store.dashboardStats();
    expect(stats.patients, 1);
    expect(stats.collectedTodayMinor, 10000);
    expect(stats.outstandingMinor, invoice.totalMinor - 10000);
    final profit = store.profitReport();
    expect(profit.collected, 10000);
    expect(profit.expenses, 2500);
    expect(profit.net, 10000);
    expect(store.patientBalanceMinor(patientId), invoice.totalMinor - 10000);
    expect(store.dailyReport(DateTime.now())['collected_minor'], 10000);
    expect(store.collectionSeries(days: 3).last.value, 10000);
  });

  test('audit chain stays intact across financial operations', () {
    final invoice = makeInvoice(discountBp: 500, approvedBy: 'owner');
    final payment = store.collectPayment(invoiceId: invoice.id, amountMinor: 5000, method: 'cash', idempotencyKey: 'a1');
    store.issueRefund(invoiceId: invoice.id, amountMinor: 1000, reason: 'رد تجريبي', idempotencyKey: 'a2');
    store.voidPayment(payment.id, 'إلغاء تجريبي');
    store.addExpense(category: 'إيجار', amountMinor: 1000);
    expect(store.verifyAuditChain(), isNull);
    expect(store.auditEvents(limit: 500).any((e) => e.event == 'payment.refund'), true);
  });
}
