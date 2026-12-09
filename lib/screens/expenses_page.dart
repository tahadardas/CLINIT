import 'package:flutter/material.dart';

import '../app.dart';
import '../domain/models.dart';
import '../domain/rules.dart';
import '../storage/clinic_store.dart';
import '../ui/widgets.dart';
import '../ui/adaptive.dart';

class ExpensesPage extends StatefulWidget {
  const ExpensesPage({super.key});

  @override
  State<ExpensesPage> createState() => _ExpensesPageState();
}

class _ExpensesPageState extends State<ExpensesPage> {
  final _search = TextEditingController();
  String _categoryFilter = '';
  bool _showVoided = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final rows = store.expenses(
      category: _categoryFilter,
      search: _search.text,
      limit: 200,
      includeVoided: _showVoided,
    );

    final breakdown = store.clinicProfitBreakdown();

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        // Header
        Row(
          children: [
            const Icon(Icons.shopping_cart_outlined, color: Color(0xFF164E63), size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('المصاريف والمشتريات الطبية', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                  const Text('توثيق فواتير المشتريات الطبية ومصاريف الضيافة والتشغيل لحساب صافي أرباح العيادة بدقة', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                ],
              ),
            ),
            if (store.can('profits', 'create'))
              isCompact(context)
                  ? IconButton.filled(
                      onPressed: () => _addExpenseDialog(context, store),
                      icon: const Icon(Icons.add),
                      tooltip: 'تسجيل فاتورة شراء / مصروف',
                      style: IconButton.styleFrom(backgroundColor: const Color(0xFF164E63)),
                    )
                  : FilledButton.icon(
                      onPressed: () => _addExpenseDialog(context, store),
                      icon: const Icon(Icons.add),
                      label: Text(MediaQuery.sizeOf(context).width < 900 ? 'تسجيل مصروف' : 'تسجيل فاتورة شراء / مصروف'),
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFF164E63)),
                    ),
          ],
        ),
        const SizedBox(height: 16),

        // Summary Cards
        Row(
          children: [
            Expanded(
              child: _MetricCard(
                label: 'المشتريات الطبية',
                value: MoneyRules.format(breakdown.medicalPurchases, currency: store.currency),
                icon: Icons.medical_services_outlined,
                color: const Color(0xFF164E63),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _MetricCard(
                label: 'ضيافة ونثريات (قهوة وشاي)',
                value: MoneyRules.format(breakdown.hospitality, currency: store.currency),
                icon: Icons.coffee_outlined,
                color: const Color(0xFFD97706),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _MetricCard(
                label: 'أجور مخابر الأسنان',
                value: MoneyRules.format(breakdown.labFees, currency: store.currency),
                icon: Icons.biotech_outlined,
                color: const Color(0xFF0F766E),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _MetricCard(
                label: 'إجمالي المصاريف والمشتريات',
                value: MoneyRules.format(breakdown.totalExpenses, currency: store.currency),
                icon: Icons.account_balance_wallet_outlined,
                color: const Color(0xFFE11D48),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Filters
        Wrap(
          spacing: 16,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: fieldWidth(context, 320),
              child: SmartTextField(
                controller: _search,
                label: 'بحث في المصاريف والمشتريات',
                hint: 'ابحث بالبيان أو المورد أو رقم الفاتورة...',
                onChanged: (_) => setState(() {}),
              ),
            ),
            
            SizedBox(
              width: fieldWidth(context, 220),
              child: SmartSelect<String>(
                label: 'التصنيف',
                value: _categoryFilter.isEmpty ? null : _categoryFilter,
                items: const [
                  DropdownMenuItem(value: '', child: Text('كافة التصنيفات')),
                  DropdownMenuItem(value: 'medical_purchases', child: Text('مشتريات طبية')),
                  DropdownMenuItem(value: 'hospitality', child: Text('ضيافة ونثريات (قهوة وشاي)')),
                  DropdownMenuItem(value: 'consumables', child: Text('مستهلكات عيادة')),
                  DropdownMenuItem(value: 'lab_fees', child: Text('أجور مخابر أسنان')),
                  DropdownMenuItem(value: 'utilities', child: Text('فواتير وخدمات')),
                  DropdownMenuItem(value: 'rent', child: Text('إيجار العيادة')),
                  DropdownMenuItem(value: 'maintenance', child: Text('صيانة وتجهيزات')),
                  DropdownMenuItem(value: 'other', child: Text('أخرى')),
                ],
                onChanged: (v) => setState(() => _categoryFilter = v ?? ''),
              ),
            ),
            FilterChip(
              label: const Text('عرض المصاريف الملغاة'),
              selected: _showVoided,
              onSelected: (value) => setState(() => _showVoided = value),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Records DataGrid
        SectionCard(
          title: 'سجل الفواتير والمصاريف',
          subtitle: '${rows.length} قيد مسجل',
          child: rows.isEmpty
              ? const EmptyState(message: 'لا توجد مصاريف أو فواتير مطابقة للبحث', icon: Icons.receipt_long_outlined)
              : DataGrid<Expense>(
                  rows: rows,
                  pageSize: 15,
                  columns: [
                    GridColumn(label: 'التاريخ', flex: 2, cell: (_, e) => LtrText(DateFmt.date(e.incurredAt))),
                    GridColumn(
                      label: 'التصنيف',
                      flex: 2,
                      cell: (_, e) => StatusChip(
                        e.categoryLabel,
                        tone: e.category == 'medical_purchases'
                            ? StatusTone.info
                            : e.category == 'hospitality'
                                ? StatusTone.pending
                                : StatusTone.neutral,
                        compact: true,
                      ),
                    ),
                    GridColumn(label: 'البيان / الوصف', flex: 4, cell: (_, e) => Text(e.description, style: const TextStyle(fontWeight: FontWeight.w500))),
                    GridColumn(label: 'المورد / المتجر', flex: 3, cell: (_, e) => Text(e.vendor.isEmpty ? '—' : e.vendor)),
                    GridColumn(label: 'رقم الفاتورة', flex: 2, cell: (_, e) => LtrText(e.invoiceNo.isEmpty ? '—' : e.invoiceNo)),
                    GridColumn(label: 'المبلغ', flex: 2, cell: (_, e) => MoneyText(e.amountMinor, currency: store.currency)),
                    GridColumn(
                      label: 'الحالة',
                      flex: 2,
                      cell: (_, e) => Tooltip(
                        message: e.voidedAt == null ? 'مصروف فعّال' : 'سبب الإلغاء: ${e.voidReason}',
                        child: StatusChip(
                          e.voidedAt == null ? 'فعّال' : 'ملغى',
                          tone: e.voidedAt == null ? StatusTone.success : StatusTone.error,
                          compact: true,
                        ),
                      ),
                    ),
                    GridColumn(
                      label: '',
                      flex: 1,
                      cell: (_, e) => e.voidedAt == null && store.can('profits', 'edit')
                          ? IconButton(
                              icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                              tooltip: 'إلغاء المصروف',
                              onPressed: () async {
                                final reason = await _expenseVoidReason(context);
                                if (!context.mounted || reason == null) return;
                                try {
                                  store.deleteExpense(e.id, reason: reason);
                                  setState(() {});
                                  showSnack(context, 'تم إلغاء المصروف مع حفظ سجله');
                                } catch (err) {
                                  showSnack(context, describeError(err), error: true);
                                }
                              },
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Future<String?> _expenseVoidReason(BuildContext context) async {
    var reason = '';
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('إلغاء المصروف'),
        content: TextField(
          autofocus: true,
          maxLines: 2,
          onChanged: (value) => reason = value,
          decoration: const InputDecoration(labelText: 'سبب الإلغاء', hintText: 'سبب تصحيح السجل المالي'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('رجوع')),
          FilledButton(
            onPressed: () {
              if (reason.trim().isNotEmpty) Navigator.pop(dialogContext, reason.trim());
            },
            child: const Text('تأكيد الإلغاء'),
          ),
        ],
      ),
    );
  }

  Future<void> _addExpenseDialog(BuildContext context, ClinicStore store) async {
    String category = 'medical_purchases';
    final desc = TextEditingController();
    final amount = TextEditingController();
    final vendor = TextEditingController();
    final invoiceNo = TextEditingController();
    String? error;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('تسجيل مصروف أو فاتورة شراء جديدة'),
          content: SizedBox(
            width: dialogWidth(context, max: 480),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SmartSelect<String>(
                    label: 'نوع وتصنيف المصروف',
                    value: category,
                    items: const [
                      DropdownMenuItem(value: 'medical_purchases', child: Text('مشتريات طبية (أجهزة / مواد / أدوية)')),
                      DropdownMenuItem(value: 'hospitality', child: Text('ضيافة ونثريات (قهوة، شاي، مياه، ضيافة عيادة)')),
                      DropdownMenuItem(value: 'consumables', child: Text('مستهلكات عيادة دورية')),
                      DropdownMenuItem(value: 'lab_fees', child: Text('أجور وفواتير مخابر أسنان')),
                      DropdownMenuItem(value: 'utilities', child: Text('فواتير وخدمات (كهرباء / ماء / إنترنت)')),
                      DropdownMenuItem(value: 'rent', child: Text('إيجار العيادة')),
                      DropdownMenuItem(value: 'maintenance', child: Text('صيانة وتجهيزات')),
                      DropdownMenuItem(value: 'other', child: Text('مصاريف عامة أخرى')),
                    ],
                    onChanged: (v) => setDialogState(() => category = v ?? 'medical_purchases'),
                  ),
                  const SizedBox(height: 12),
                  SmartTextField(
                    controller: desc,
                    label: 'البيان / الوصف',
                    hint: 'مثال: شراء بن قهوة وهيل للعيادة، أو كبسولات كومبوزيت...',
                    required: true,
                  ),
                  const SizedBox(height: 12),
                  SmartTextField(
                    controller: amount,
                    label: 'المبلغ (${store.currency})',
                    required: true,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: SmartTextField(
                          controller: vendor,
                          label: 'المورد / المتجر / المخبر',
                          hint: 'اسم البائع أو المورد',
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: SmartTextField(
                          controller: invoiceNo,
                          label: 'رقم الفاتورة / الإيصال',
                          hint: 'رقم السند الورقي',
                        ),
                      ),
                    ],
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(error!, style: TextStyle(color: Theme.of(ctx).colorScheme.error, fontSize: 13)),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton.icon(
              onPressed: () {
                final minor = MoneyRules.tryParseMinor(amount.text) ?? 0;
                if (desc.text.trim().isEmpty) {
                  setDialogState(() => error = 'البيان مطلوب');
                  return;
                }
                if (minor <= 0) {
                  setDialogState(() => error = 'المبلغ يجب أن يكون أكبر من الصفر');
                  return;
                }
                try {
                  store.addExpense(
                    category: category,
                    amountMinor: minor,
                    description: desc.text.trim(),
                    vendor: vendor.text.trim(),
                    invoiceNo: invoiceNo.text.trim(),
                  );
                  Navigator.pop(ctx);
                  setState(() {});
                  showSnack(context, 'تم تسجيل ${desc.text.trim()} بقيمة ${MoneyRules.format(minor)} ${store.currency} بنجاح');
                } catch (e) {
                  setDialogState(() => error = describeError(e));
                }
              },
              icon: const Icon(Icons.check, size: 18),
              label: const Text('حفظ المصروف 💾'),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF164E63)),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.02), blurRadius: 6, offset: const Offset(0, 2)),
        ],
      ),
      child: Row(
        children: [
          if (!isCompact(context)) ...[
            CircleAvatar(
              radius: 18,
              backgroundColor: color.withValues(alpha: 0.12),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)), overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: color),
                  textDirection: TextDirection.ltr,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
