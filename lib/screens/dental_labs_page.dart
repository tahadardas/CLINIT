import 'package:flutter/material.dart';

import '../app.dart';
import '../domain/models.dart';
import '../domain/rules.dart';
import '../storage/clinic_store.dart';
import '../ui/widgets.dart';
import '../ui/adaptive.dart';

class DentalLabsPage extends StatefulWidget {
  const DentalLabsPage({super.key});

  @override
  State<DentalLabsPage> createState() => _DentalLabsPageState();
}

class _DentalLabsPageState extends State<DentalLabsPage> {
  final _search = TextEditingController();
  String _statusFilter = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final orders = store.dentalLabOrders(
      status: _statusFilter,
      labName: _search.text,
    );

    final sentCount = orders.where((o) => o.status == 'sent' || o.status == 'in_progress').length;
    final receivedCount = orders.where((o) => o.status == 'received').length;
    final fittedCount = orders.where((o) => o.status == 'fitted').length;
    final totalCost = orders.where((o) => o.status != 'cancelled').fold<int>(0, (s, o) => s + o.costMinor);

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        // Header
        Row(
          children: [
            const Icon(Icons.biotech_outlined, color: Color(0xFF164E63), size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('معاملات وطلبات مخابر الأسنان', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                  const Text('متابعة الطبعات والقياسات المرسلة، تكاليف المخابر، وحالة التصنيع والاستلام والتركيب', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Summary Cards
        Row(
          children: [
            Expanded(
              child: _LabMetricCard(
                label: 'بالمخبر (قيد التصنيع)',
                value: '$sentCount طلب',
                icon: Icons.hourglass_top_outlined,
                color: const Color(0xFFD97706),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _LabMetricCard(
                label: 'مستلمة (جاهزة للتركيب)',
                value: '$receivedCount طلب',
                icon: Icons.inventory_2_outlined,
                color: const Color(0xFF0F766E),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _LabMetricCard(
                label: 'تم التركيب للمريض',
                value: '$fittedCount حالة',
                icon: Icons.check_circle_outline,
                color: const Color(0xFF059669),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _LabMetricCard(
                label: 'إجمالي أجور المخابر',
                value: MoneyRules.format(totalCost, currency: store.currency),
                icon: Icons.payments_outlined,
                color: const Color(0xFF164E63),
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
                label: 'بحث باسم المخبر أو العمل',
                hint: 'ابحث باسم المخبر...',
                onChanged: (_) => setState(() {}),
              ),
            ),
            
            SizedBox(
              width: fieldWidth(context, 200),
              child: SmartSelect<String>(
                label: 'الحالة',
                value: _statusFilter.isEmpty ? null : _statusFilter,
                items: const [
                  DropdownMenuItem(value: '', child: Text('كافة الحالات')),
                  DropdownMenuItem(value: 'sent', child: Text('أُرسل للمخبر')),
                  DropdownMenuItem(value: 'in_progress', child: Text('قيد التصنيع')),
                  DropdownMenuItem(value: 'received', child: Text('تم الاستلام من المخبر')),
                  DropdownMenuItem(value: 'fitted', child: Text('تم التركيب للمريض')),
                  DropdownMenuItem(value: 'cancelled', child: Text('ملغي')),
                ],
                onChanged: (v) => setState(() => _statusFilter = v ?? ''),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Orders DataGrid
        SectionCard(
          title: 'سجل معاملات المخابر السنية',
          subtitle: '${orders.length} طلب مسجل',
          child: orders.isEmpty
              ? const EmptyState(message: 'لا توجد معاملات مخبرية مطابقة', icon: Icons.biotech_outlined)
              : DataGrid<DentalLabOrder>(
                  rows: orders,
                  pageSize: 15,
                  columns: [
                    GridColumn(label: 'السن', flex: 1, cell: (_, o) => LtrText('${o.tooth}')),
                    GridColumn(label: 'المريض', flex: 3, cell: (_, o) => Text(o.patientName, style: const TextStyle(fontWeight: FontWeight.w600))),
                    GridColumn(label: 'اسم المخبر', flex: 3, cell: (_, o) => Text(o.labName)),
                    GridColumn(label: 'نوع العمل / التعويض', flex: 3, cell: (_, o) => Text('${o.workType} ${o.shade.isEmpty ? '' : '(${o.shade})'}')),
                    GridColumn(label: 'أجرة المخبر', flex: 2, cell: (_, o) => MoneyText(o.costMinor, currency: store.currency)),
                    GridColumn(label: 'تاريخ الإرسال', flex: 2, cell: (_, o) => LtrText(DateFmt.date(o.sentAt))),
                    GridColumn(
                      label: 'الحالة',
                      flex: 2,
                      cell: (_, o) => StatusChip(
                        o.statusLabel,
                        tone: o.status == 'fitted'
                            ? StatusTone.success
                            : o.status == 'received'
                                ? StatusTone.info
                                : o.status == 'cancelled'
                                    ? StatusTone.neutral
                                    : StatusTone.pending,
                        compact: true,
                      ),
                    ),
                    GridColumn(
                      label: '',
                      flex: 3,
                      cell: (ctx, o) => Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (o.status == 'sent' || o.status == 'in_progress')
                            TextButton.icon(
                              onPressed: () {
                                store.updateDentalLabOrderStatus(o.id, 'received', receivedAt: DateTime.now());
                                setState(() {});
                                showSnack(ctx, 'تم تأكيد استلام عمل السن ${o.tooth} من ${o.labName}');
                              },
                              icon: const Icon(Icons.inventory_2_outlined, size: 16),
                              label: const Text('استلام', style: TextStyle(fontSize: 12)),
                            ),
                          if (o.status == 'received')
                            TextButton.icon(
                              onPressed: () {
                                store.updateDentalLabOrderStatus(o.id, 'fitted');
                                setState(() {});
                                showSnack(ctx, 'تم تأكيد تركيب عمل السن ${o.tooth} للمريض');
                              },
                              icon: const Icon(Icons.check_circle_outline, size: 16, color: Colors.green),
                              label: const Text('تم التركيب', style: TextStyle(fontSize: 12, color: Colors.green)),
                            ),
                          if (store.can('dental', 'edit') && o.status != 'fitted' && o.status != 'cancelled')
                            IconButton(
                              icon: const Icon(Icons.cancel_outlined, size: 18, color: Colors.red),
                              tooltip: 'إلغاء المعاملة',
                              onPressed: () {
                                store.deleteDentalLabOrder(o.id);
                                setState(() {});
                                showSnack(ctx, 'تم إلغاء طلب المخبر');
                              },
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
}

class _LabMetricCard extends StatelessWidget {
  const _LabMetricCard({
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
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
