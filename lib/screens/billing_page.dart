import 'package:flutter/material.dart';

import '../app.dart';
import '../domain/models.dart';
import '../domain/rules.dart';
import '../storage/clinic_store.dart';
import '../ui/widgets.dart';
import '../ui/adaptive.dart';
import '../ui/printable_documents.dart';

class BillingPage extends StatefulWidget {
  const BillingPage({super.key});

  @override
  State<BillingPage> createState() => _BillingPageState();
}

class _BillingPageState extends State<BillingPage> {
  final _search = TextEditingController();
  String _filter = '';
  String _statusFilter = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final rows = store.invoices(search: _filter, status: _statusFilter, limit: 100);

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Row(
          children: [
            Expanded(child: Text('الفواتير والتحصيل', style: Theme.of(context).textTheme.titleLarge)),
            if (store.can('billing', 'create'))
              isCompact(context)
                  ? IconButton.filled(onPressed: () => _createInvoice(context), icon: const Icon(Icons.add), tooltip: 'فاتورة جديدة')
                  : FilledButton.icon(
                      onPressed: () => _createInvoice(context),
                      icon: const Icon(Icons.add),
                      label: const Text('فاتورة جديدة'),
                    ),
          ],
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 16,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: fieldWidth(context, 280),
              child: SmartTextField(
                controller: _search,
                label: 'بحث برقم الفاتورة أو اسم المريض',
                onChanged: (v) => setState(() => _filter = v.trim()),
              ),
            ),
            
            SizedBox(
              width: fieldWidth(context, 160),
              child: SmartSelect<String>(
                label: 'الحالة',
                value: _statusFilter.isEmpty ? null : _statusFilter,
                items: const [
                  DropdownMenuItem(value: '', child: Text('الكل')),
                  DropdownMenuItem(value: 'open', child: Text('مفتوحة')),
                  DropdownMenuItem(value: 'paid', child: Text('مدفوعة')),
                  DropdownMenuItem(value: 'void', child: Text('ملغاة')),
                ],
                onChanged: (v) => setState(() => _statusFilter = v ?? ''),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: 'سجل الفواتير',
          subtitle: '${rows.length} فاتورة',
          child: rows.isEmpty
              ? const EmptyState(message: 'لا فواتير مطابقة', icon: Icons.receipt_long_outlined)
              : DataGrid<Invoice>(
                  rows: rows,
                  pageSize: 15,
                  columns: [
                    GridColumn(label: 'الرقم', flex: 2, cell: (_, i) => LtrText(i.no)),
                    GridColumn(label: 'المريض', flex: 3, cell: (_, i) => Text(i.patientName, overflow: TextOverflow.ellipsis)),
                    GridColumn(label: 'التاريخ', flex: 2, sortValue: (i) => i.issuedAt.millisecondsSinceEpoch, cell: (_, i) => LtrText(DateFmt.date(i.issuedAt))),
                    GridColumn(label: 'الإجمالي', flex: 2, cell: (_, i) => MoneyText(i.totalMinor, currency: store.currency)),
                    GridColumn(label: 'المتبقي', flex: 2, cell: (_, i) => MoneyText(i.remainingMinor, currency: store.currency)),
                    GridColumn(
                      label: 'الحالة',
                      flex: 2,
                      cell: (_, i) => FittedBox(
                        fit: BoxFit.scaleDown,
                        child: StatusChip(
                          i.statusLabel,
                          tone: i.isPaid ? StatusTone.success : i.isVoid ? StatusTone.neutral : StatusTone.pending,
                          compact: true,
                        ),
                      ),
                    ),
                    GridColumn(
                      label: '',
                      flex: 2,
                      cell: (ctx, i) => Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.print_outlined, size: 18),
                            tooltip: 'طباعة السند والفاتورة',
                            onPressed: () {
                              final lines = store.invoiceLines(i.id);
                              final payments = store.payments(invoiceId: i.id);
                              showPrintableInvoiceReceiptDialog(ctx, store: store, invoice: i, lines: lines, payments: payments);
                            },
                          ),
                          IconButton(
                            icon: const Icon(Icons.open_in_new, size: 18),
                            tooltip: 'فتح التفاصيل',
                            onPressed: () => _openInvoice(ctx, store, i),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Future<void> _createInvoice(BuildContext context) async {
    final activePatient = AppScope.of(context).activePatient;
    final created = await showDialog<bool>(
      context: context,
      builder: (_) => InvoiceFormDialog(initialPatient: activePatient),
    );
    if (created == true && mounted) setState(() {});
  }

  Future<void> _openInvoice(BuildContext context, ClinicStore store, Invoice inv) async {
    await showDialog<void>(
      context: context,
      builder: (_) => InvoiceDetailDialog(invoiceId: inv.id),
    );
    if (mounted) setState(() {});
  }
}

class InvoiceFormDialog extends StatefulWidget {
  const InvoiceFormDialog({super.key, this.initialPatient});

  final Patient? initialPatient;

  @override
  State<InvoiceFormDialog> createState() => _InvoiceFormDialogState();
}

class _InvoiceFormDialogState extends State<InvoiceFormDialog> {
  final _patientSearch = TextEditingController();
  final _notes = TextEditingController();
  Patient? _patient;
  String? _error;
  final _lines = <_LineEntry>[_LineEntry()];

  @override
  void initState() {
    super.initState();
    _patient = widget.initialPatient;
    if (_patient != null) {
      _patientSearch.text = _patient!.name;
    }
  }

  @override
  void dispose() {
    _patientSearch.dispose();
    _notes.dispose();
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final patients = store.patients(search: _patientSearch.text, limit: 10);
    final services = store.serviceCatalog();

    return AlertDialog(
      title: const Text('فاتورة جديدة'),
      content: SizedBox(
        width: dialogWidth(context, max: 640),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_patient != null)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.person),
                  title: Text(_patient!.name),
                  trailing: IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => _patient = null)),
                )
              else ...[
                SmartTextField(controller: _patientSearch, label: 'بحث عن مريض', onChanged: (_) => setState(() {})),
                if (_patientSearch.text.isNotEmpty)
                  ...patients.map((p) => ListTile(
                        dense: true,
                        title: Text(p.name),
                        subtitle: Text(p.phone),
                        onTap: () => setState(() { _patient = p; _patientSearch.clear(); }),
                      )),
              ],
              const SizedBox(height: 12),
              Text('سطور الفاتورة', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              ..._lines.asMap().entries.map((e) => _lineRow(e.key, e.value, services, store)),
              TextButton.icon(
                onPressed: () => setState(() => _lines.add(_LineEntry())),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('إضافة سطر'),
              ),
              const SizedBox(height: 8),
              SmartTextField(controller: _notes, label: 'ملاحظات', maxLines: 2),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
        FilledButton(
          onPressed: _patient == null
              ? null
              : () {
                  try {
                    final inputs = _lines
                        .where((l) => l.description.text.trim().isNotEmpty)
                        .map((l) => InvoiceLineInput(
                              description: l.description.text.trim(),
                              quantity: int.tryParse(l.qty.text) ?? 1,
                              unitMinor: MoneyRules.tryParseMinor(l.price.text) ?? 0,
                              serviceId: l.serviceId ?? '',
                            ))
                        .toList();
                    if (inputs.isEmpty) throw ArgumentError('أضف سطراً واحداً على الأقل');
                    store.createInvoice(patientId: _patient!.id, lines: inputs, notes: _notes.text.trim());
                    Navigator.pop(context, true);
                  } catch (e) {
                    setState(() => _error = describeError(e));
                  }
                },
          child: const Text('إنشاء الفاتورة'),
        ),
      ],
    );
  }

  Widget _lineRow(int index, _LineEntry line, List<ServiceItem> services, ClinicStore store) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: SmartSelect<String>(
              label: 'الخدمة',
              value: line.serviceId,
              items: [
                const DropdownMenuItem(value: null, child: Text('يدوي')),
                ...services.map((s) => DropdownMenuItem(value: s.id, child: Text('${s.name} (${s.defaultPriceMinor ~/ 100})'))),
              ],
              onChanged: (v) => setState(() {
                line.serviceId = v;
                if (v != null) {
                  final s = store.serviceById(v);
                  if (s != null) {
                    line.description.text = s.name;
                    line.price.text = '${s.defaultPriceMinor / 100}';
                  }
                }
              }),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(flex: 3, child: SmartTextField(controller: line.description, label: 'الوصف', required: true)),
          const SizedBox(width: 8),
          SizedBox(width: fieldWidth(context, 60), child: SmartTextField(controller: line.qty, label: 'العدد')),
          const SizedBox(width: 8),
          SizedBox(width: fieldWidth(context, 90), child: SmartTextField(controller: line.price, label: 'السعر (${store.currency})')),
          if (_lines.length > 1)
            IconButton(
              icon: const Icon(Icons.remove_circle_outline, size: 20),
              onPressed: () => setState(() => _lines.removeAt(index).dispose()),
            ),
        ],
      ),
    );
  }
}

class _LineEntry {
  String? serviceId;
  final description = TextEditingController();
  final qty = TextEditingController(text: '1');
  final price = TextEditingController();

  void dispose() {
    description.dispose();
    qty.dispose();
    price.dispose();
  }
}

class InvoiceDetailDialog extends StatefulWidget {
  const InvoiceDetailDialog({super.key, required this.invoiceId});

  final String invoiceId;

  @override
  State<InvoiceDetailDialog> createState() => _InvoiceDetailDialogState();
}

class _InvoiceDetailDialogState extends State<InvoiceDetailDialog> {
  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final inv = store.invoiceById(widget.invoiceId);
    if (inv == null) return const SizedBox.shrink();
    final lines = store.invoiceLines(inv.id);
    final payments = store.payments(invoiceId: inv.id);

    return AlertDialog(
      title: Text('فاتورة ${inv.no} — ${inv.patientName}'),
      content: SizedBox(
        width: dialogWidth(context, max: 600),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 16,
                children: [
                  LtrText(DateFmt.date(inv.issuedAt)),
                  StatusChip(inv.statusLabel, tone: inv.isPaid ? StatusTone.success : StatusTone.pending, compact: true),
                  if (inv.isPendingCommit) const StatusChip('بانتظار التأكيد', tone: StatusTone.warning, compact: true),
                ],
              ),
              const Divider(height: 24),
              ...lines.map((l) => Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      children: [
                        Expanded(child: Text('${l.description} × ${l.quantity}')),
                        MoneyText(l.lineTotalMinor, currency: store.currency),
                      ],
                    ),
                  )),
              const Divider(height: 16),
              Row(children: [Expanded(child: Text('الإجمالي', style: Theme.of(context).textTheme.titleSmall)), MoneyText(inv.totalMinor, currency: store.currency, emphasize: true)]),
              Row(children: [const Expanded(child: Text('المدفوع')), MoneyText(inv.paidMinor, currency: store.currency)]),
              Row(children: [const Expanded(child: Text('المتبقي')), MoneyText(inv.remainingMinor, currency: store.currency, emphasize: true)]),
              if (payments.isNotEmpty) ...[
                const Divider(height: 24),
                Text('الدفعات', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 8),
                ...payments.map((p) => ListTile(
                      dense: true,
                      title: Text('${p.methodLabel} — ${p.receiptNo}'),
                      subtitle: Text(DateFmt.dateTime(p.createdAt)),
                      trailing: MoneyText(p.amountMinor, currency: store.currency),
                    )),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إغلاق')),
        FilledButton.icon(
          onPressed: () {
            showPrintableInvoiceReceiptDialog(context, store: store, invoice: inv, lines: lines, payments: payments);
          },
          icon: const Icon(Icons.print, size: 16),
          label: const Text('طباعة السند'),
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF164E63)),
        ),
        if (!inv.isPaid && !inv.isVoid && store.can('billing', 'collect'))
          FilledButton(
            onPressed: () => _collect(context, store, inv),
            child: const Text('تحصيل دفعة'),
          ),
        if (!inv.isVoid && inv.paidMinor == 0 && store.can('billing', 'void'))
          OutlinedButton(
            onPressed: () async {
              final reason = await askReason(context, title: 'إلغاء الفاتورة', label: 'سبب الإلغاء', confirmLabel: 'إلغاء الفاتورة');
              if (reason == null || !context.mounted) return;
              try {
                store.voidInvoice(inv.id, reason);
                showSnack(context, 'تم إلغاء الفاتورة');
                setState(() {});
              } catch (e) {
                showSnack(context, describeError(e), error: true);
              }
            },
            child: const Text('إلغاء'),
          ),
      ],
    );
  }

  Future<void> _collect(BuildContext context, ClinicStore store, Invoice inv) async {
    final amount = await showDialog<int>(
      context: context,
      builder: (_) => _CollectDialog(remaining: inv.remainingMinor, currency: store.currency),
    );
    if (amount == null || amount <= 0 || !context.mounted) return;
    try {
      store.collectPayment(
        invoiceId: inv.id,
        amountMinor: amount,
        method: 'cash',
        idempotencyKey: store.newId,
      );
      showSnack(context, 'تم التحصيل');
      setState(() {});
    } catch (e) {
      if (context.mounted) showSnack(context, describeError(e), error: true);
    }
  }
}

class _CollectDialog extends StatefulWidget {
  const _CollectDialog({required this.remaining, required this.currency});

  final int remaining;
  final String currency;

  @override
  State<_CollectDialog> createState() => _CollectDialogState();
}

class _CollectDialogState extends State<_CollectDialog> {
  late final _amount = TextEditingController(text: '${widget.remaining / 100}');
  String _method = 'cash';

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('تحصيل دفعة'),
      content: SizedBox(
        width: dialogWidth(context, max: 320),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SmartTextField(controller: _amount, label: 'المبلغ (${widget.currency})', required: true),
            const SizedBox(height: 12),
            SmartSelect<String>(
              label: 'طريقة الدفع',
              value: _method,
              items: const [
                DropdownMenuItem(value: 'cash', child: Text('نقدي')),
                DropdownMenuItem(value: 'card', child: Text('بطاقة')),
                DropdownMenuItem(value: 'bank', child: Text('تحويل بنكي')),
                DropdownMenuItem(value: 'insurance', child: Text('تأمين')),
              ],
              onChanged: (v) => setState(() => _method = v!),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: () {
            final value = MoneyRules.tryParseMinor(_amount.text) ?? 0;
            Navigator.pop(context, value);
          },
          child: const Text('تأكيد التحصيل'),
        ),
      ],
    );
  }
}