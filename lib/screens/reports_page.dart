import 'package:flutter/material.dart';

import '../app.dart';
import '../domain/rules.dart';
import '../storage/clinic_store.dart';
import '../ui/widgets.dart';
import '../ui/adaptive.dart';

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key});

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  DateTime _day = DateTime.now();

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final report = store.dailyReport(_day);
    final series = store.collectionSeries(days: 14);
    final production = store.productionByDoctor(from: _day, to: _day);

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Row(
          children: [
            Expanded(child: Text('التقارير', style: Theme.of(context).textTheme.titleLarge)),
            IconButton(
              icon: const Icon(Icons.chevron_right),
              onPressed: () => setState(() => _day = _day.subtract(const Duration(days: 1))),
            ),
            TextButton(
              onPressed: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _day,
                  firstDate: DateTime(2020),
                  lastDate: DateTime.now(),
                );
                if (picked != null) setState(() => _day = picked);
              },
              child: LtrText(DateFmt.date(_day)),
            ),
            IconButton(
              icon: const Icon(Icons.chevron_left),
              onPressed: () => setState(() => _day = _day.add(const Duration(days: 1))),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (store.reportingCurrency != store.currency)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text('القيم المعروضة تقريبية بعملة ${store.reportingCurrency}، بسعر ${store.reportingRate} لكل 1 ${store.currency}. السجلات الأصلية محفوظة بعملة ${store.currency}.'),
          ),
        _dailyCards(context, store, report),
        const SizedBox(height: 16),
        SectionCard(
          title: 'التحصيل — آخر ١٤ يوماً',
          child: SizedBox(
            height: 120,
            child: series.isEmpty
                ? const Center(child: Text('لا بيانات'))
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: series.map((s) {
                      final maxVal = series.fold<int>(1, (m, e) => e.value > m ? e.value : m);
                      final h = (s.value / maxVal * 100).clamp(2.0, 100.0);
                      return Expanded(
                        child: Tooltip(
                          message: '${s.label}: ${MoneyRules.format(store.reportMinor(s.value), currency: store.reportingCurrency)}',
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                Container(
                                  height: h,
                                  decoration: BoxDecoration(
                                    color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.7),
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
          ),
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: 'الإنتاج حسب الطبيب',
          child: production.isEmpty
              ? const EmptyState(message: 'لا إجراءات في هذا اليوم', icon: Icons.medical_services_outlined)
              : Column(
                  children: production
                      .map((p) => ListTile(
                            dense: true,
                            title: Text(p.doctorName),
                            subtitle: Text('${p.procedures} إجراء'),
                            trailing: MoneyText(store.reportMinor(p.productionMinor), currency: store.reportingCurrency),
                          ))
                      .toList(),
                ),
        ),
        if (store.can('profits', 'view')) ...[
          const SizedBox(height: 16),
          _profitSection(context, store),
        ],
      ],
    );
  }

  Widget _dailyCards(BuildContext context, ClinicStore store, Map<String, Object?> r) {
    final cards = <(String, String, IconData)>[
      ('فواتير اليوم', '${r['invoices'] ?? 0}', Icons.receipt_long_outlined),
      ('التحصيل', MoneyRules.format(store.reportMinor(r['collected'] as int? ?? 0), currency: store.reportingCurrency), Icons.payments_outlined),
      ('مرضى جدد', '${r['new_patients'] ?? 0}', Icons.person_add_outlined),
      ('مواعيد', '${r['appointments'] ?? 0}', Icons.calendar_month_outlined),
    ];
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: cards
          .map((c) => SizedBox(
                width: fieldWidth(context, 200),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(c.$3, size: 20, color: Theme.of(context).colorScheme.primary),
                        const SizedBox(height: 8),
                        Text(c.$2, style: Theme.of(context).textTheme.titleMedium),
                        Text(c.$1, style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ),
                  ),
                ),
              ))
          .toList(),
    );
  }

  Widget _profitSection(BuildContext context, ClinicStore store) {
    final p = store.profitReport(from: _day, to: _day);
    return SectionCard(
      title: 'الربحية',
      subtitle: 'صافي = تحصيل − ردود − مصاريف',
      child: Wrap(
        spacing: 24,
        runSpacing: 8,
        children: [
          _profitItem(context, 'مفوتر', p.billed, store),
          _profitItem(context, 'محصّل', p.collected, store),
          _profitItem(context, 'ردود', p.refunded, store),
          _profitItem(context, 'مصاريف', p.expenses, store),
          _profitItem(context, 'صافي', p.net, store),
          _profitItem(context, 'مستحق', p.outstanding, store),
        ],
      ),
    );
  }

  Widget _profitItem(BuildContext context, String label, int minor, ClinicStore store) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        MoneyText(store.reportMinor(minor), currency: store.reportingCurrency, emphasize: true),
      ],
    );
  }
}
