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
        LayoutBuilder(
          builder: (context, constraints) {
            final title = Row(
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
            );
            final createButton = FilledButton.icon(
              onPressed: () => _createLabOrder(context, store),
              icon: const Icon(Icons.add),
              label: const Text('طلب مخبر جديد'),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
            );
            if (constraints.maxWidth < 600) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  title,
                  if (store.can('dental', 'create')) ...[
                    const SizedBox(height: 12),
                    createButton,
                  ],
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: title),
                if (store.can('dental', 'create')) createButton,
              ],
            );
          },
        ),
        const SizedBox(height: 16),

        // Summary Cards
        LayoutBuilder(
          builder: (context, constraints) {
            final isCompact = constraints.maxWidth < 640;
            if (isCompact) {
              return Column(
                children: [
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
                      const SizedBox(width: 8),
                      Expanded(
                        child: _LabMetricCard(
                          label: 'مستلمة (جاهزة للتركيب)',
                          value: '$receivedCount طلب',
                          icon: Icons.inventory_2_outlined,
                          color: const Color(0xFF0F766E),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _LabMetricCard(
                          label: 'تم التركيب للمريض',
                          value: '$fittedCount حالة',
                          icon: Icons.check_circle_outline,
                          color: const Color(0xFF059669),
                        ),
                      ),
                      const SizedBox(width: 8),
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
                ],
              );
            }
            return Row(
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
            );
          },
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
                    GridColumn(label: 'تاريخ الإرسال', flex: 2, cell: (_, o) => Text(DateFmt.smart(o.sentAt))),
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

  Future<void> _createLabOrder(BuildContext context, ClinicStore store) async {
    final created = await showDialog<bool>(
      context: context,
      builder: (_) => const _CreateDentalLabOrderDialog(),
    );
    if (created == true && mounted) {
      setState(() {});
      showSnack(this.context, 'تم تسجيل وإرسال طلب المخبر بنجاح');
    }
  }
}

class _CreateDentalLabOrderDialog extends StatefulWidget {
  const _CreateDentalLabOrderDialog();

  @override
  State<_CreateDentalLabOrderDialog> createState() => _CreateDentalLabOrderDialogState();
}

class _CreateDentalLabOrderDialogState extends State<_CreateDentalLabOrderDialog> {
  final _patientSearch = TextEditingController();
  final _labName = TextEditingController();
  final _workType = TextEditingController(text: 'تاج زركون');
  final _shade = TextEditingController(text: 'A2');
  final _cost = TextEditingController();
  final _notes = TextEditingController();
  Patient? _patient;
  int _tooth = 11;
  String? _error;

  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      final active = AppScope.of(context).activePatient;
      if (active != null) {
        _patient = active;
        _patientSearch.text = active.name;
      }
    }
  }

  @override
  void dispose() {
    _patientSearch.dispose();
    _labName.dispose();
    _workType.dispose();
    _shade.dispose();
    _cost.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _submit(ClinicStore store) async {
    if (_patient == null) {
      setState(() => _error = 'يرجى اختيار المريض أولاً');
      return;
    }
    if (_labName.text.trim().isEmpty) {
      setState(() => _error = 'يرجى إدخال اسم المخبر');
      return;
    }
    if (_workType.text.trim().isEmpty) {
      setState(() => _error = 'يرجى تحديد نوع العمل (تاج، فينير، جسر...)');
      return;
    }

    final costMinor = ((double.tryParse(_cost.text.trim()) ?? 0.0) * 100).round();

    try {
      store.addDentalLabOrder(
        patientId: _patient!.id,
        tooth: _tooth,
        labName: _labName.text.trim(),
        workType: _workType.text.trim(),
        shade: _shade.text.trim(),
        costMinor: costMinor,
        notes: _notes.text.trim(),
        expectedAt: DateTime.now().add(const Duration(days: 4)),
      );
      Navigator.pop(context, true);
    } catch (e) {
      setState(() => _error = describeError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final patients = store.patients(search: _patientSearch.text, limit: 10);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.biotech_outlined, color: Color(0xFF164E63)),
            SizedBox(width: 8),
            Text('طلب وتكليف مخبر أسنان جديد'),
          ],
        ),
        content: SizedBox(
          width: dialogWidth(context, max: 560),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_patient != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F766E).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFF0F766E).withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.person, color: Color(0xFF0F766E), size: 20),
                        const SizedBox(width: 8),
                        Expanded(child: Text('المريض: ${_patient!.name} (${_patient!.mrn})', style: const TextStyle(fontWeight: FontWeight.bold))),
                        IconButton(
                          icon: const Icon(Icons.close, size: 18),
                          tooltip: 'تغيير المريض',
                          onPressed: () => setState(() => _patient = null),
                        ),
                      ],
                    ),
                  )
                else ...[
                  SmartTextField(
                    controller: _patientSearch,
                    label: 'ابحث عن المريض',
                    onChanged: (_) => setState(() {}),
                  ),
                  if (_patientSearch.text.isNotEmpty)
                    ...patients.map((p) => ListTile(
                          dense: true,
                          title: Text(p.name),
                          subtitle: Text(p.mrn.isNotEmpty ? 'MRN: ${p.mrn}' : p.phone),
                          onTap: () => setState(() {
                            _patient = p;
                            _patientSearch.clear();
                          }),
                        )),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: SmartTextField(controller: _labName, label: 'اسم المخبر', required: true),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 1,
                      child: SmartSelect<int>(
                        label: 'رقم السن',
                        value: _tooth,
                        items: [
                          const DropdownMenuItem(value: 0, child: Text('طقم كامل / عام')),
                          ...DentalRules.permanent.map((t) => DropdownMenuItem(value: t, child: Text('$t'))),
                        ],
                        onChanged: (v) => setState(() => _tooth = v ?? 11),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SmartTextField(controller: _workType, label: 'نوع العمل التعويضي', required: true),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: ['تاج زركون', 'فينير إيماكس', 'جسر خزف', 'طقم جزئي', 'طقم كامل', 'دعامة زرعة'].map((preset) {
                    return ActionChip(
                      label: Text(preset, style: const TextStyle(fontSize: 11)),
                      onPressed: () => setState(() => _workType.text = preset),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: SmartTextField(controller: _shade, label: 'اللون / الدرجة (Shade)'),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SmartTextField(controller: _cost, label: 'أجرة المخبر (${store.currency})'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: ['A1', 'A2', 'A3', 'A3.5', 'B1', 'BL1'].map((sh) {
                    return ActionChip(
                      label: Text(sh, style: const TextStyle(fontSize: 11)),
                      onPressed: () => setState(() => _shade.text = sh),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                SmartTextField(controller: _notes, label: 'ملاحظات وتعليمات للمخبري', maxLines: 2),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12)),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
          FilledButton.icon(
            onPressed: () => _submit(store),
            icon: const Icon(Icons.send_outlined),
            label: const Text('إرسال للمخبر وحفظ'),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
          ),
        ],
      ),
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
                Text(
                  label,
                  style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    value,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: color),
                    textDirection: TextDirection.ltr,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
