import 'package:flutter/material.dart';

import '../app.dart';
import '../domain/models.dart';
import '../domain/rules.dart';
import '../storage/clinic_store.dart';
import '../ui/widgets.dart';
import '../ui/adaptive.dart';

class PricingPage extends StatefulWidget {
  const PricingPage({super.key});

  @override
  State<PricingPage> createState() => _PricingPageState();
}

class _PricingPageState extends State<PricingPage> {
  final _search = TextEditingController();
  String _specialty = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final items = store.serviceCatalog(search: _search.text);
    final filtered = _specialty.isEmpty ? items : items.where((s) => s.specialty == _specialty).toList();

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Row(
          children: [
            const Icon(Icons.price_change_outlined, color: Color(0xFF164E63), size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('لائحة تسعير خدمات العيادة', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                  const Text('تحديد وتعديل الأسعار الأساسية لكافة معالجات وخدمات الأسنان مع توثيق سجل الأسعار', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                ],
              ),
            ),
            if (store.can('billing', 'edit'))
              isCompact(context)
                  ? IconButton.filled(
                      onPressed: () => _addServiceDialog(context, store),
                      icon: const Icon(Icons.add),
                      tooltip: 'إضافة خدمة جديدة',
                      style: IconButton.styleFrom(backgroundColor: const Color(0xFF164E63)),
                    )
                  : FilledButton.icon(
                      onPressed: () => _addServiceDialog(context, store),
                      icon: const Icon(Icons.add),
                      label: const Text('إضافة خدمة جديدة'),
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFF164E63)),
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
              width: fieldWidth(context, 320),
              child: SmartTextField(
                controller: _search,
                label: 'بحث في الخدمات والتسعير',
                hint: 'ابحث باسم الخدمة أو الرمز...',
                onChanged: (_) => setState(() {}),
              ),
            ),
            
            SizedBox(
              width: fieldWidth(context, 180),
              child: SmartSelect<String>(
                label: 'التخصص',
                value: _specialty.isEmpty ? null : _specialty,
                items: const [
                  DropdownMenuItem(value: '', child: Text('كافة التخصصات')),
                  DropdownMenuItem(value: 'dental', child: Text('طب الأسنان 🦷')),
                  DropdownMenuItem(value: 'orthopedics', child: Text('جراحة العظام 🦴')),
                  DropdownMenuItem(value: 'general', child: Text('عام')),
                ],
                onChanged: (v) => setState(() => _specialty = v ?? ''),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: 'جدول أسعار الخدمات السنية والطبية',
          subtitle: '${filtered.length} خدمة مسجلة معتمدة في المخطط والفوترة',
          child: filtered.isEmpty
              ? const EmptyState(message: 'لا توجد خدمات مطابقة للبحث', icon: Icons.price_change_outlined)
              : DataGrid<ServiceItem>(
                  rows: filtered,
                  pageSize: 15,
                  columns: [
                    GridColumn(label: 'الرمز', flex: 2, cell: (_, s) => LtrText(s.code)),
                    GridColumn(label: 'اسم الخدمة / المعالجة', flex: 4, cell: (_, s) => Text(s.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                    GridColumn(
                      label: 'التخصص',
                      flex: 2,
                      cell: (_, s) => Text(s.specialty == 'dental'
                          ? 'طب أسنان 🦷'
                          : (s.specialty == 'orthopedics' ? 'عظام ومفاصل 🦴' : s.specialty)),
                    ),
                    GridColumn(
                      label: 'السعر الأساسي المعتمد',
                      flex: 3,
                      cell: (_, s) => MoneyText(s.defaultPriceMinor, currency: store.currency),
                    ),
                    GridColumn(
                      label: '',
                      flex: 2,
                      cell: (ctx, s) => store.can('billing', 'edit')
                          ? OutlinedButton.icon(
                              onPressed: () => _editPriceDialog(ctx, store, s),
                              icon: const Icon(Icons.edit_outlined, size: 16),
                              label: const Text('تعديل السعر', style: TextStyle(fontSize: 12)),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Future<void> _editPriceDialog(BuildContext context, ClinicStore store, ServiceItem item) async {
    final priceController = TextEditingController(text: '${item.defaultPriceMinor / 100}');
    final reasonController = TextEditingController();
    String? error;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('تعديل سعر: ${item.name}'),
          content: SizedBox(
            width: dialogWidth(context, max: 400),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SmartTextField(
                  controller: priceController,
                  label: 'السعر الجديد (${store.currency})',
                  required: true,
                ),
                const SizedBox(height: 12),
                SmartTextField(
                  controller: reasonController,
                  label: 'سبب تعديل التسعير',
                  hint: 'مثال: تحديث أجور المواد ومستهلكات العيادة...',
                  maxLines: 2,
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(error!, style: TextStyle(color: Theme.of(ctx).colorScheme.error, fontSize: 13)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                final priceMinor = MoneyRules.tryParseMinor(priceController.text) ?? 0;
                if (priceMinor < 0) {
                  setDialogState(() => error = 'السعر لا يمكن أن يكون سالباً');
                  return;
                }
                try {
                  store.setServicePrice(
                    serviceId: item.id,
                    newPriceMinor: priceMinor,
                    reason: reasonController.text.trim(),
                  );
                  Navigator.pop(ctx);
                  setState(() {});
                  showSnack(context, 'تم تحديث سعر ${item.name} بنجاح إلى ${MoneyRules.format(priceMinor)} ${store.currency}');
                } catch (e) {
                  setDialogState(() => error = describeError(e));
                }
              },
              child: const Text('حفظ السعر الجديد'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _addServiceDialog(BuildContext context, ClinicStore store) async {
    final code = TextEditingController();
    final name = TextEditingController();
    final price = TextEditingController();
    String specialty = 'dental';
    String? error;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('إضافة خدمة / معالجة جديدة للائحة'),
          content: SizedBox(
            width: dialogWidth(context, max: 420),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SmartTextField(controller: code, label: 'رمز الخدمة (الكود)', hint: 'مثال: DEN-VENEER-E', required: true),
                  const SizedBox(height: 12),
                  SmartTextField(controller: name, label: 'اسم الخدمة / المعالجة', hint: 'مثال: فينير إيماكس تجميلي', required: true),
                  const SizedBox(height: 12),
                  SmartTextField(controller: price, label: 'السعر الافتراضي (${store.currency})', required: true),
                  const SizedBox(height: 12),
                  SmartSelect<String>(
                    label: 'التخصص',
                    value: specialty,
                    items: const [
                      DropdownMenuItem(value: 'dental', child: Text('طب أسنان 🦷')),
                      DropdownMenuItem(value: 'orthopedics', child: Text('جراحة عظام ومفاصل 🦴')),
                      DropdownMenuItem(value: 'general', child: Text('عام')),
                    ],
                    onChanged: (v) => setDialogState(() => specialty = v ?? 'dental'),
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
            FilledButton(
              onPressed: () {
                final minor = MoneyRules.tryParseMinor(price.text) ?? 0;
                if (code.text.trim().isEmpty || name.text.trim().isEmpty) {
                  setDialogState(() => error = 'رمز واسم الخدمة مطلوبان');
                  return;
                }
                try {
                  store.addServiceItem(
                    code: code.text.trim(),
                    name: name.text.trim(),
                    defaultPriceMinor: minor,
                    specialty: specialty,
                  );
                  Navigator.pop(ctx);
                  setState(() {});
                  showSnack(context, 'تمت إضافة خدمة ${name.text.trim()} إلى لائحة التسعير');
                } catch (e) {
                  setDialogState(() => error = describeError(e));
                }
              },
              child: const Text('إضافة الخدمة'),
            ),
          ],
        ),
      ),
    );
  }
}
