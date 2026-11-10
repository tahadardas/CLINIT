import 'package:flutter/material.dart';

import '../app.dart';
import '../clinical/anatomical_odontogram.dart';
import '../domain/models.dart';
import '../domain/rules.dart';
import '../storage/clinic_store.dart';
import '../ui/widgets.dart';

class DentalPage extends StatefulWidget {
  const DentalPage({super.key});

  @override
  State<DentalPage> createState() => _DentalPageState();
}

class _DentalPageState extends State<DentalPage> {
  final _search = TextEditingController();
  Patient? _patient;
  int? _selectedTooth;
  final Map<int, Set<String>> _sessionTreatments = {};
  final List<DentalTreatmentRecord> _sessionRecords = [];

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;

    if (_patient == null) {
      final patients = store.patients(search: _search.text, limit: 20);
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Row(
            children: [
              const Icon(Icons.medical_services_outlined, color: Color(0xFF164E63), size: 28),
              const SizedBox(width: 12),
              Text('عيادة ومخطط الأسنان', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: 380,
            child: SmartTextField(
              controller: _search,
              label: 'بحث عن مريض لفتح المخطط',
              hint: 'ابحث بالاسم أو رقم الهاتف أو الرقم الطبي...',
              onChanged: (_) => setState(() {}),
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            title: 'اختر مريضاً',
            subtitle: 'حدد المريض لعرض سجله السني، مخطط المعالجات، والفواتير المستحقة',
            child: patients.isEmpty
                ? const EmptyState(message: 'لا مرضى مطابقون', icon: Icons.person_search_outlined)
                : Column(
                    children: patients
                        .map((p) => ListTile(
                              leading: CircleAvatar(
                                backgroundColor: const Color(0xFF0F766E).withValues(alpha: 0.12),
                                child: Text(p.name.characters.firstOrNull ?? 'م', style: const TextStyle(color: Color(0xFF0F766E), fontWeight: FontWeight.bold)),
                              ),
                              title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                              subtitle: Text('${p.phone.isEmpty ? 'بلا هاتف' : p.phone} · ${p.sex == 'male' ? 'ذكر' : 'أنثى'}'),
                              trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                              onTap: () => setState(() => _patient = p),
                            ))
                        .toList(),
                  ),
          ),
          const SizedBox(height: 24),
          SectionCard(
            title: 'المخطط السني التفاعلي (عرض تشريحي مباشر)',
            subtitle: 'يمكنك تجربة المخطط والأدوات التفاعلية وسجل المعالجات مباشرة (اختر مريضاً لحفظ الفواتير والتحصيل)',
            child: AnatomicalOdontogramView(
              treatments: _sessionTreatments,
              selectedTooth: _selectedTooth,
              onToothSelect: (tooth) => setState(() => _selectedTooth = tooth),
              onToothAction: (tooth, tool) => _handleDemoAction(tooth, tool),
              onReset: () => setState(() {
                _sessionTreatments.clear();
                _sessionRecords.clear();
              }),
            ),
          ),
          const SizedBox(height: 16),
          DentalTreatmentLogCard(
            records: _sessionRecords,
            onReset: () => setState(() {
              _sessionTreatments.clear();
              _sessionRecords.clear();
            }),
            onRecordTap: (rec) => setState(() => _selectedTooth = rec.tooth),
          ),
        ],
      );
    }

    final chart = store.chartFor(_patient!.id);
    final procedures = store.procedures(_patient!.id);
    final summary = store.planSummary(_patient!.id);
    final treatments = _buildPatientTreatments(store, _patient!.id, chart);
    final treatmentRecords = _buildTreatmentRecords(store, _patient!.id, procedures);

    final invoices = store.invoices(patientId: _patient!.id);
    final totalInvoiced = invoices.fold<int>(0, (s, i) => s + i.totalMinor);
    final totalPaid = invoices.fold<int>(0, (s, i) => s + i.paidMinor);
    final totalRemaining = invoices.fold<int>(0, (s, i) => s + i.remainingMinor);

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        // 1. Patient Profile Header
        Row(
          children: [
            IconButton(
              icon: const Icon(Icons.arrow_forward),
              tooltip: 'العودة لقائمة المرضى',
              onPressed: () => setState(() {
                _patient = null;
                _selectedTooth = null;
              }),
            ),
            const SizedBox(width: 8),
            CircleAvatar(
              radius: 20,
              backgroundColor: const Color(0xFF164E63),
              child: Text(
                _patient!.name.characters.firstOrNull ?? 'م',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('مخطط الأسنان — ${_patient!.name}', style: Theme.of(context).textTheme.titleLarge),
                  Text(
                    '${_patient!.phone.isEmpty ? 'بلا هاتف' : _patient!.phone} · ${_patient!.sex == 'male' ? 'ذكر' : 'أنثى'} · الرقم الطبي: ${_patient!.mrn.isEmpty ? 'قيد التوليد' : _patient!.mrn}',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                  ),
                ],
              ),
            ),
            if (store.can('billing', 'create'))
              FilledButton.tonalIcon(
                onPressed: () => _collectPayment(context, store),
                icon: const Icon(Icons.point_of_sale, size: 18),
                label: const Text('قبض دفعة 💳'),
              ),
            const SizedBox(width: 8),
            if (store.can('dental', 'edit'))
              FilledButton.icon(
                onPressed: () => _addProcedure(context, store),
                icon: const Icon(Icons.add),
                label: const Text('إجراء جديد'),
              ),
          ],
        ),
        const SizedBox(height: 16),

        // 2. Anatomical Odontogram Card
        SectionCard(
          title: 'المخطط السني',
          subtitle: 'مخطط تشريحي تفاعلي للأقواس العلوية والسفلية — انقر على أي سن لفتح ملفه المفصل، تنفيذ المعالجات، وتحديد التكلفة والحذف',
          actions: [
            if (_selectedTooth != null)
              OutlinedButton.icon(
                onPressed: () => _toothDialog(context, store, _selectedTooth!),
                icon: const Icon(Icons.badge_outlined, size: 18),
                label: const Text('فتح ملف السن المحدد 🦷'),
              ),
          ],
          child: AnatomicalOdontogramView(
            treatments: treatments,
            selectedTooth: _selectedTooth,
            onToothSelect: (tooth) {
              setState(() => _selectedTooth = tooth);
            },
            onToothAction: (tooth, tool) => _handleToothAction(store, tooth, tool),
            onReset: () => _resetTreatments(store),
            canEdit: store.can('dental', 'edit'),
          ),
        ),
        const SizedBox(height: 16),

        // 3. Treatment Plan Card with Financial Summary
        SectionCard(
          title: 'خطة العلاج',
          subtitle: '${summary.planned} مخطط (${summary.plannedMinor ~/ 100}) · ${summary.completed} مكتمل (${summary.completedMinor ~/ 100})',
          actions: [
            if (store.can('billing', 'create'))
              TextButton.icon(
                onPressed: () => _collectPayment(context, store),
                icon: const Icon(Icons.point_of_sale, size: 18),
                label: const Text('قبض دفعة 💳'),
              ),
            if (store.can('dental', 'edit'))
              TextButton.icon(
                onPressed: () => _addProcedure(context, store),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('إضافة'),
              ),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Financial Summary Metrics
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: _FinanceMetric(
                        label: 'إجمالي الخطة',
                        value: MoneyRules.format(summary.plannedMinor + summary.completedMinor, currency: store.currency),
                        color: const Color(0xFF164E63),
                        icon: Icons.assignment_outlined,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _FinanceMetric(
                        label: 'المفوتر',
                        value: MoneyRules.format(totalInvoiced, currency: store.currency),
                        color: const Color(0xFF0F766E),
                        icon: Icons.receipt_long_outlined,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _FinanceMetric(
                        label: 'المقبوض',
                        value: MoneyRules.format(totalPaid, currency: store.currency),
                        color: const Color(0xFF059669),
                        icon: Icons.check_circle_outline,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _FinanceMetric(
                        label: 'المتبقي',
                        value: MoneyRules.format(totalRemaining, currency: store.currency),
                        color: totalRemaining > 0 ? const Color(0xFFE11D48) : const Color(0xFF64748B),
                        icon: Icons.pending_actions_outlined,
                      ),
                    ),
                  ],
                ),
              ),

              // DataGrid
              procedures.isEmpty
                  ? const EmptyState(message: 'لا إجراءات مسجلة', icon: Icons.medical_services_outlined)
                  : DataGrid<DentalProcedure>(
                      rows: procedures,
                      pageSize: 10,
                      columns: [
                        GridColumn(label: 'السن', flex: 1, cell: (_, p) => LtrText('${p.tooth}')),
                        GridColumn(label: 'الإجراء', flex: 3, cell: (_, p) => Text(p.procedureName)),
                        GridColumn(label: 'السطح', flex: 1, cell: (_, p) => Text(DentalRules.surfaceLabel(p.surface))),
                        GridColumn(
                          label: 'الحالة',
                          flex: 2,
                          cell: (_, p) => StatusChip(
                            p.statusLabel,
                            tone: p.status == 'completed'
                                ? StatusTone.success
                                : p.status == 'cancelled'
                                    ? StatusTone.neutral
                                    : StatusTone.pending,
                            compact: true,
                          ),
                        ),
                        GridColumn(label: 'التكلفة', flex: 2, cell: (_, p) => MoneyText(p.priceMinor, currency: store.currency)),
                        GridColumn(
                          label: '',
                          flex: 3,
                          cell: (ctx, p) => Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (store.can('billing', 'create') && p.priceMinor > 0)
                                IconButton(
                                  icon: const Icon(Icons.receipt_long, size: 18, color: Color(0xFF0F766E)),
                                  tooltip: 'فوترة وتحصيل',
                                  onPressed: () => _billProcedure(context, store, p),
                                ),
                              if (store.can('dental', 'edit') && p.status != 'completed' && p.status != 'cancelled')
                                PopupMenuButton<String>(
                                  icon: const Icon(Icons.more_vert, size: 18),
                                  onSelected: (action) {
                                    try {
                                      if (action == 'delete') {
                                        store.deleteProcedure(p.id);
                                        showSnack(ctx, 'تم حذف الإجراء بنجاح');
                                      } else {
                                        store.updateProcedureStatus(p.id, action);
                                      }
                                      setState(() {});
                                    } catch (e) {
                                      showSnack(ctx, describeError(e), error: true);
                                    }
                                  },
                                  itemBuilder: (_) => [
                                    if (p.status == 'planned') const PopupMenuItem(value: 'in_progress', child: Text('بدء التنفيذ')),
                                    if (p.status == 'in_progress') const PopupMenuItem(value: 'completed', child: Text('إكمال')),
                                    const PopupMenuItem(value: 'cancelled', child: Text('إلغاء')),
                                    const PopupMenuDivider(),
                                    const PopupMenuItem(
                                      value: 'delete',
                                      child: Text('حذف الإجراء نهائياً', style: TextStyle(color: Colors.red)),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 4. Treatment History Log Card
        DentalTreatmentLogCard(
          records: treatmentRecords,
          onReset: () => _resetTreatments(store),
          onRecordTap: (rec) {
            setState(() => _selectedTooth = rec.tooth);
            _toothDialog(context, store, rec.tooth);
          },
        ),
      ],
    );
  }

  Future<void> _toothDialog(BuildContext context, ClinicStore store, int tooth) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _ToothDialog(patientId: _patient!.id, tooth: tooth),
    );
    if (mounted) setState(() {});
  }

  Future<void> _addProcedure(BuildContext context, ClinicStore store) async {
    final created = await showDialog<bool>(
      context: context,
      builder: (_) => _ProcedureFormDialog(patientId: _patient!.id),
    );
    if (created == true && mounted) setState(() {});
  }

  Future<void> _collectPayment(BuildContext context, ClinicStore store) async {
    final paid = await showDialog<bool>(
      context: context,
      builder: (_) => _CollectDentalPaymentDialog(patientId: _patient!.id, patientName: _patient!.name),
    );
    if (paid == true && mounted) setState(() {});
  }

  void _billProcedure(BuildContext context, ClinicStore store, DentalProcedure p) {
    try {
      store.billDentalProcedure(
        patientId: _patient!.id,
        tooth: p.tooth,
        procedureName: p.procedureName,
        priceMinor: p.priceMinor,
      );
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تم إصدار فاتورة للإجراء ${p.procedureName} بقيمة ${p.priceMinor ~/ 100} ${store.currency}'),
          action: SnackBarAction(
            label: 'قبض الدفعة 💳',
            textColor: Colors.amber,
            onPressed: () => _collectPayment(context, store),
          ),
        ),
      );
    } catch (e) {
      showSnack(context, describeError(e), error: true);
    }
  }

  Map<int, Set<String>> _buildPatientTreatments(
    ClinicStore store,
    String patientId,
    Map<int, Map<String, String>> chart,
  ) {
    final map = <int, Set<String>>{};
    for (final entry in chart.entries) {
      for (final cond in entry.value.values) {
        if (cond != 'healthy') {
          map.putIfAbsent(entry.key, () => <String>{}).add(cond);
        }
      }
    }
    for (final entry in _sessionTreatments.entries) {
      map.putIfAbsent(entry.key, () => <String>{}).addAll(entry.value);
    }
    return map;
  }

  List<DentalTreatmentRecord> _buildTreatmentRecords(
    ClinicStore store,
    String patientId,
    List<DentalProcedure> procedures,
  ) {
    final list = <DentalTreatmentRecord>[];
    for (final rec in _sessionRecords) {
      list.add(rec);
    }
    for (final p in procedures) {
      if (p.status != 'cancelled') {
        final tool = _procedureToTool(p.procedureName);
        list.add(DentalTreatmentRecord(
          id: p.id,
          date: p.plannedAt.toIso8601String().substring(0, 10),
          tool: tool,
          tooth: p.tooth,
        ));
      }
    }
    return list;
  }

  DentalChartTool _procedureToTool(String name) {
    final lower = name.toLowerCase();
    if (lower.contains('حشوة') || lower.contains('filling') || lower.contains('composite')) return DentalChartTool.filling;
    if (lower.contains('تاج') || lower.contains('crown')) return DentalChartTool.crown;
    if (lower.contains('عصب') || lower.contains('لب') || lower.contains('endo')) return DentalChartTool.endo;
    if (lower.contains('زرع') || lower.contains('implant')) return DentalChartTool.implant;
    if (lower.contains('فينير') || lower.contains('veneer')) return DentalChartTool.veneer;
    if (lower.contains('قلع') || lower.contains('extract')) return DentalChartTool.extraction;
    return DentalChartTool.filling;
  }

  void _handleDemoAction(int tooth, DentalChartTool tool) {
    if (tool == DentalChartTool.inspect) {
      showSnack(context, 'السن $tooth — ${DentalRules.description(tooth)} (اختر مريضاً لتسجيل المعالجة والفاتورة)');
      return;
    }
    final now = DateTime.now().toIso8601String().substring(0, 10);
    if (tool == DentalChartTool.erase) {
      _sessionTreatments.remove(tooth);
      _sessionRecords.insert(
        0,
        DentalTreatmentRecord(
          id: 'demo_${DateTime.now().millisecondsSinceEpoch}',
          date: now,
          tool: tool,
          tooth: tooth,
          isRemoval: true,
        ),
      );
    } else {
      _sessionTreatments.putIfAbsent(tooth, () => <String>{}).add(tool.conditionCode);
      _sessionRecords.insert(
        0,
        DentalTreatmentRecord(
          id: 'demo_${DateTime.now().millisecondsSinceEpoch}',
          date: now,
          tool: tool,
          tooth: tooth,
        ),
      );
    }
    setState(() {});
  }

  void _handleToothAction(ClinicStore store, int tooth, DentalChartTool tool) {
    if (_patient == null) return;
    if (tool == DentalChartTool.inspect) {
      _toothDialog(context, store, tooth);
      return;
    }

    final now = DateTime.now().toIso8601String().substring(0, 10);
    if (tool == DentalChartTool.erase) {
      try {
        store.clearToothFindings(patientId: _patient!.id, tooth: tooth);
        store.clearToothProcedures(patientId: _patient!.id, tooth: tooth);
        _sessionTreatments.remove(tooth);
        _sessionRecords.insert(
          0,
          DentalTreatmentRecord(
            id: 'rec_${DateTime.now().millisecondsSinceEpoch}',
            date: now,
            tool: tool,
            tooth: tooth,
            isRemoval: true,
          ),
        );
        setState(() {});
        showSnack(context, 'تمت إزالة المعالجات من السن $tooth والتراجع عنها');
      } catch (e) {
        showSnack(context, describeError(e), error: true);
      }
      return;
    }

    try {
      store.addFinding(
        patientId: _patient!.id,
        tooth: tooth,
        surface: 'whole',
        condition: tool.conditionCode,
      );
      final priceMinor = _defaultPriceForTool(tool);
      store.addProcedure(
        patientId: _patient!.id,
        tooth: tooth,
        surface: 'whole',
        procedureName: tool.label,
        priceMinor: priceMinor,
      );
      if (store.can('billing', 'create') && priceMinor > 0) {
        try {
          store.billDentalProcedure(
            patientId: _patient!.id,
            tooth: tooth,
            procedureName: tool.label,
            priceMinor: priceMinor,
          );
        } catch (_) {}
      }
      _sessionTreatments.putIfAbsent(tooth, () => <String>{}).add(tool.conditionCode);
      _sessionRecords.insert(
        0,
        DentalTreatmentRecord(
          id: 'rec_${DateTime.now().millisecondsSinceEpoch}',
          date: now,
          tool: tool,
          tooth: tooth,
        ),
      );
      setState(() {});
      showSnack(context, 'تم تطبيق ${tool.label} على السن $tooth وترحيل التكلفة (${priceMinor ~/ 100} ${store.currency}) بنجاح');
    } catch (e) {
      showSnack(context, describeError(e), error: true);
    }
  }

  int _defaultPriceForTool(DentalChartTool tool) {
    switch (tool) {
      case DentalChartTool.filling:
        return 5000;
      case DentalChartTool.crown:
        return 15000;
      case DentalChartTool.endo:
        return 12000;
      case DentalChartTool.implant:
        return 45000;
      case DentalChartTool.veneer:
        return 20000;
      case DentalChartTool.extraction:
        return 4000;
      default:
        return 5000;
    }
  }

  void _resetTreatments(ClinicStore store) {
    if (_patient != null) {
      for (final tooth in DentalRules.permanent) {
        try {
          store.clearToothFindings(patientId: _patient!.id, tooth: tooth);
        } catch (_) {}
      }
    }
    setState(() {
      _sessionTreatments.clear();
      _sessionRecords.clear();
      _selectedTooth = null;
    });
    showSnack(context, 'تمت إعادة تعيين المخطط السني بنجاح');
  }
}

class _FinanceMetric extends StatelessWidget {
  const _FinanceMetric({
    required this.label,
    required this.value,
    required this.color,
    required this.icon,
  });

  final String label;
  final String value;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.18)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 14,
            backgroundColor: color.withValues(alpha: 0.12),
            child: Icon(icon, size: 16, color: color),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label, style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)), overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: color),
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

/// Comprehensive Tooth Dossier Dialog (ملف السن السريري المنفصل).
class _ToothDialog extends StatefulWidget {
  const _ToothDialog({required this.patientId, required this.tooth});

  final String patientId;
  final int tooth;

  @override
  State<_ToothDialog> createState() => _ToothDialogState();
}

class _ToothDialogState extends State<_ToothDialog> {
  DentalChartTool _activeTool = DentalChartTool.crown;
  String _surface = 'whole';
  final _price = TextEditingController(text: '15000');
  final _notes = TextEditingController();
  bool _syncBilling = true;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _updateDefaultPrice(_activeTool);
  }

  @override
  void dispose() {
    _price.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _updateDefaultPrice(DentalChartTool tool) {
    switch (tool) {
      case DentalChartTool.filling:
        _price.text = '5000';
        break;
      case DentalChartTool.crown:
        _price.text = '15000';
        break;
      case DentalChartTool.endo:
        _price.text = '12000';
        break;
      case DentalChartTool.implant:
        _price.text = '45000';
        break;
      case DentalChartTool.veneer:
        _price.text = '20000';
        break;
      case DentalChartTool.extraction:
        _price.text = '4000';
        break;
      default:
        _price.text = '5000';
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final tooth = widget.tooth;
    final surfaces = ['whole', ...DentalRules.surfaces(tooth)];
    final findings = store.findings(widget.patientId).where((f) => f.tooth == tooth).toList();
    final procedures = store.procedures(widget.patientId).where((p) => p.tooth == tooth && p.status != 'cancelled').toList();

    return AlertDialog(
      title: Text('السن $tooth — ${DentalRules.description(tooth)}'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'الأسطح: ${surfaces.map(DentalRules.surfaceLabel).join('، ')}',
                style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 12),

              // Section 1: Execute Treatment on this tooth with cost & save
              if (store.can('dental', 'edit')) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.healing_outlined, color: Color(0xFF0F766E), size: 18),
                          SizedBox(width: 8),
                          Text('تنفيذ معالجة وتحديد التكلفة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          DentalChartTool.crown,
                          DentalChartTool.filling,
                          DentalChartTool.endo,
                          DentalChartTool.implant,
                          DentalChartTool.veneer,
                          DentalChartTool.extraction,
                        ].map((t) {
                          final isSelected = _activeTool == t;
                          return ChoiceChip(
                            label: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(color: t.color, shape: BoxShape.circle),
                                ),
                                const SizedBox(width: 4),
                                Text(t.label),
                              ],
                            ),
                            selected: isSelected,
                            onSelected: (val) {
                              if (val) {
                                setState(() {
                                  _activeTool = t;
                                  _updateDefaultPrice(t);
                                });
                              }
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 10),
                      SmartSelect<String>(
                        label: 'السطح',
                        value: surfaces.contains(_surface) ? _surface : 'whole',
                        items: surfaces.map((s) => DropdownMenuItem(value: s, child: Text(DentalRules.surfaceLabel(s)))).toList(),
                        onChanged: (v) => setState(() => _surface = v!),
                      ),
                      const SizedBox(height: 8),
                      SmartTextField(
                        controller: _price,
                        label: 'التكلفة (${store.currency})',
                        required: true,
                      ),
                      const SizedBox(height: 8),
                      SmartTextField(controller: _notes, label: 'ملاحظات المعالجة (اختياري)', maxLines: 1),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Checkbox(
                            value: _syncBilling,
                            activeColor: const Color(0xFF0F766E),
                            onChanged: (v) => setState(() => _syncBilling = v ?? true),
                          ),
                          const Expanded(
                            child: Text(
                              'ترحيل التكلفة تلقائياً للفواتير والتحصيل المالي وقبض الدفعات',
                              style: TextStyle(fontSize: 11, color: Color(0xFF1E293B)),
                            ),
                          ),
                        ],
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 4),
                        Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12)),
                      ],
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton.icon(
                          onPressed: _saving ? null : () => _applyTreatment(store),
                          icon: const Icon(Icons.check, size: 16),
                          label: Text(_saving ? 'جاري الحفظ...' : 'حفظ معالجة السن 💾'),
                          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],

              // Section 2: Active Findings and Procedures for this Tooth
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  const Text('سجل المعالجات والكشوف الحالية:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  if ((findings.isNotEmpty || procedures.isNotEmpty) && store.can('dental', 'edit'))
                    TextButton.icon(
                      onPressed: () => _clearAllToothRecords(store),
                      icon: const Icon(Icons.restart_alt, size: 14, color: Colors.red),
                      label: const Text('إعادة السن لسليم (مسح شامل)', style: TextStyle(color: Colors.red, fontSize: 11)),
                    ),
                ],
              ),
              const SizedBox(height: 6),

              if (findings.isEmpty && procedures.isEmpty)
                Container(
                  padding: const EdgeInsets.all(12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.green.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.green.withValues(alpha: 0.2)),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.check_circle_outline, color: Colors.green, size: 18),
                      SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'السن بحالة طبيعية وسليمة — لا معالجات أو كشوف مسجلة',
                          style: TextStyle(color: Colors.green, fontWeight: FontWeight.w600, fontSize: 12),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                )
              else ...[
                if (findings.isNotEmpty) ...[
                  ...findings.map((f) => Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.visibility_outlined, size: 14, color: Color(0xFF164E63)),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '${f.conditionLabel} — ${f.surfaceLabel} ${f.notes.isEmpty ? '' : '(${f.notes})'}',
                                style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 12),
                              ),
                            ),
                            Text(DateFmt.date(f.createdAt), style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)), textDirection: TextDirection.ltr),
                            if (store.can('dental', 'edit'))
                              IconButton(
                                icon: const Icon(Icons.delete_outline, size: 16, color: Colors.red),
                                tooltip: 'حذف هذا الكشف (تراجع إذا أخطأ الطبيب)',
                                onPressed: () => _deleteFinding(store, f.id),
                              ),
                          ],
                        ),
                      )),
                ],

                if (procedures.isNotEmpty) ...[
                  ...procedures.map((p) => Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.medical_services_outlined, size: 14, color: Color(0xFF0F766E)),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '${p.procedureName} — ${DentalRules.surfaceLabel(p.surface)} (${MoneyRules.format(p.priceMinor, currency: store.currency)})',
                                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                              ),
                            ),
                            if (store.can('dental', 'edit'))
                              IconButton(
                                icon: const Icon(Icons.delete_forever_outlined, size: 16, color: Colors.red),
                                tooltip: 'إلغاء وحذف هذا الإجراء (تراجع إذا أخطأ الطبيب)',
                                onPressed: () => _deleteProcedure(store, p.id),
                              ),
                          ],
                        ),
                      )),
                ],
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إغلاق')),
        if (store.can('dental', 'edit'))
          FilledButton(
            onPressed: () async {
              final added = await showDialog<bool>(
                context: context,
                builder: (_) => _FindingFormDialog(patientId: widget.patientId, tooth: widget.tooth),
              );
              if (added == true && mounted) {
                setState(() {});
              }
            },
            child: const Text('تسجيل كشف'),
          ),
      ],
    );
  }

  void _applyTreatment(ClinicStore store) {
    final price = double.tryParse(_price.text) ?? 0;
    final priceMinor = (price * 100).round();

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      store.addFinding(
        patientId: widget.patientId,
        tooth: widget.tooth,
        surface: _surface,
        condition: _activeTool.conditionCode,
        notes: _notes.text.trim(),
      );

      store.addProcedure(
        patientId: widget.patientId,
        tooth: widget.tooth,
        surface: _surface,
        procedureName: _activeTool.label,
        priceMinor: priceMinor,
        notes: _notes.text.trim(),
      );

      if (_syncBilling && priceMinor > 0 && store.can('billing', 'create')) {
        try {
          store.billDentalProcedure(
            patientId: widget.patientId,
            tooth: widget.tooth,
            procedureName: _activeTool.label,
            priceMinor: priceMinor,
            notes: _notes.text.trim(),
          );
        } catch (_) {}
      }

      setState(() {
        _saving = false;
        _notes.clear();
      });
      showSnack(context, 'تم حفظ معالجة ${_activeTool.label} وتوثيق التكلفة بنجاح');
    } catch (e) {
      setState(() {
        _saving = false;
        _error = describeError(e);
      });
    }
  }

  void _deleteFinding(ClinicStore store, String id) {
    try {
      store.deleteFinding(id);
      setState(() {});
      showSnack(context, 'تم حذف الكشف والتراجع بنجاح');
    } catch (e) {
      showSnack(context, describeError(e), error: true);
    }
  }

  void _deleteProcedure(ClinicStore store, String id) {
    try {
      store.deleteProcedure(id);
      setState(() {});
      showSnack(context, 'تم حذف الإجراء والتراجع بنجاح');
    } catch (e) {
      showSnack(context, describeError(e), error: true);
    }
  }

  void _clearAllToothRecords(ClinicStore store) {
    try {
      store.clearToothFindings(patientId: widget.patientId, tooth: widget.tooth);
      store.clearToothProcedures(patientId: widget.patientId, tooth: widget.tooth);
      setState(() {});
      showSnack(context, 'تمت استعادة السن ${widget.tooth} للحالة السليمة ومسح كافة المعالجات السابقة');
    } catch (e) {
      showSnack(context, describeError(e), error: true);
    }
  }
}

class _FindingFormDialog extends StatefulWidget {
  const _FindingFormDialog({required this.patientId, required this.tooth});

  final String patientId;
  final int tooth;

  @override
  State<_FindingFormDialog> createState() => _FindingFormDialogState();
}

class _FindingFormDialogState extends State<_FindingFormDialog> {
  String _surface = 'whole';
  String _condition = 'caries';
  final _notes = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final surfaces = ['whole', ...DentalRules.surfaces(widget.tooth)];

    return AlertDialog(
      title: Text('كشف جديد — السن ${widget.tooth}'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SmartSelect<String>(
              label: 'السطح',
              value: _surface,
              items: surfaces.map((s) => DropdownMenuItem(value: s, child: Text(DentalRules.surfaceLabel(s)))).toList(),
              onChanged: (v) => setState(() => _surface = v!),
            ),
            const SizedBox(height: 12),
            SmartSelect<String>(
              label: 'الحالة',
              value: _condition,
              items: DentalRules.conditions.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(),
              onChanged: (v) => setState(() => _condition = v!),
            ),
            const SizedBox(height: 12),
            SmartTextField(controller: _notes, label: 'ملاحظات', maxLines: 2),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
        FilledButton(
          onPressed: () {
            try {
              store.addFinding(
                patientId: widget.patientId,
                tooth: widget.tooth,
                surface: _surface,
                condition: _condition,
                notes: _notes.text.trim(),
              );
              Navigator.pop(context, true);
            } catch (e) {
              setState(() => _error = describeError(e));
            }
          },
          child: const Text('حفظ الكشف'),
        ),
      ],
    );
  }
}

class _ProcedureFormDialog extends StatefulWidget {
  const _ProcedureFormDialog({required this.patientId});

  final String patientId;

  @override
  State<_ProcedureFormDialog> createState() => _ProcedureFormDialogState();
}

class _ProcedureFormDialogState extends State<_ProcedureFormDialog> {
  final _tooth = TextEditingController();
  final _name = TextEditingController();
  final _price = TextEditingController();
  final _notes = TextEditingController();
  String _surface = 'whole';
  String? _encounterId;
  bool _syncBilling = true;
  String? _error;

  @override
  void dispose() {
    _tooth.dispose();
    _name.dispose();
    _price.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _applyPreset(String name, int price) {
    setState(() {
      _name.text = name;
      _price.text = '$price';
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final toothNum = int.tryParse(_tooth.text.split(RegExp(r'[,،\s]+')).firstOrNull ?? '') ?? 0;
    final surfaces = toothNum > 0 ? ['whole', ...DentalRules.surfaces(toothNum)] : ['whole'];
    final encounters = store.encounters(patientId: widget.patientId);

    return AlertDialog(
      title: const Text('إجراء علاجي جديد'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('إجراءات شائعة وسريعة:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF64748B))),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ActionChip(label: const Text('حشوة كمبوزيت (50)'), onPressed: () => _applyPreset('حشوة كمبوزيت ضوئية', 50)),
                  ActionChip(label: const Text('تاج زيركون (150)'), onPressed: () => _applyPreset('تاج خزف / زيركون', 150)),
                  ActionChip(label: const Text('معالجة لبية (120)'), onPressed: () => _applyPreset('معالجة عصب وسحب لب', 120)),
                  ActionChip(label: const Text('زرعة تيتانيوم (450)'), onPressed: () => _applyPreset('زرعة سنية تيتانيوم', 450)),
                  ActionChip(label: const Text('قشرة فينير (200)'), onPressed: () => _applyPreset('قشرة خزفية فينير', 200)),
                  ActionChip(label: const Text('قلع جراحي (40)'), onPressed: () => _applyPreset('قلع سن جراحي', 40)),
                ],
              ),
              const SizedBox(height: 12),
              SmartTextField(
                controller: _tooth,
                label: 'أرقام الأسنان (FDI) — فردي أو مفصول بفواصل',
                hint: 'مثال: 11 أو 11, 12, 13',
                required: true,
                onChanged: (_) => setState(() {
                  if (!surfaces.contains(_surface)) _surface = 'whole';
                }),
              ),
              const SizedBox(height: 12),
              SmartSelect<String>(
                label: 'السطح',
                value: surfaces.contains(_surface) ? _surface : 'whole',
                items: surfaces.map((s) => DropdownMenuItem(value: s, child: Text(DentalRules.surfaceLabel(s)))).toList(),
                onChanged: (v) => setState(() => _surface = v!),
              ),
              const SizedBox(height: 12),
              SmartTextField(controller: _name, label: 'اسم الإجراء', required: true),
              const SizedBox(height: 12),
              SmartTextField(controller: _price, label: 'التكلفة لكل سن (${store.currency})'),
              if (encounters.isNotEmpty) ...[
                const SizedBox(height: 12),
                SmartSelect<String>(
                  label: 'ربط بزيارة سريرية (اختياري)',
                  value: _encounterId ?? '',
                  items: [
                    const DropdownMenuItem(value: '', child: Text('غير مرتبط بزيارة')),
                    ...encounters.map((e) => DropdownMenuItem(
                          value: e.id,
                          child: Text('${DateFmt.date(e.visitAt)} — ${e.complaint.isEmpty ? e.doctorName : e.complaint}', overflow: TextOverflow.ellipsis),
                        )),
                  ],
                  onChanged: (v) => setState(() => _encounterId = (v == null || v.isEmpty) ? null : v),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Checkbox(
                    value: _syncBilling,
                    activeColor: const Color(0xFF0F766E),
                    onChanged: (v) => setState(() => _syncBilling = v ?? true),
                  ),
                  const Expanded(
                    child: Text(
                      'ترحيل التكلفة تلقائياً إلى الفواتير والتحصيل المالي وقبض الدفعات',
                      style: TextStyle(fontSize: 12, color: Color(0xFF1E293B)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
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
          onPressed: () {
            try {
              final teeth = _tooth.text
                  .split(RegExp(r'[,،\s]+'))
                  .where((s) => s.isNotEmpty)
                  .map(int.tryParse)
                  .whereType<int>()
                  .toList();
              if (teeth.isEmpty) throw ArgumentError('أدخل رقم سن صالح (FDI)');
              final price = double.tryParse(_price.text) ?? 0;
              final priceMinor = (price * 100).round();

              store.addProcedures(
                patientId: widget.patientId,
                teeth: teeth,
                surface: _surface,
                procedureName: _name.text.trim(),
                priceMinor: priceMinor,
                notes: _notes.text.trim(),
                encounterId: _encounterId ?? '',
              );

              if (_syncBilling && priceMinor > 0 && store.can('billing', 'create')) {
                try {
                  final lines = teeth
                      .map((t) => InvoiceLineInput(
                            description: 'معالجة سن $t — ${_name.text.trim()}',
                            quantity: 1,
                            unitMinor: priceMinor,
                          ))
                      .toList();
                  store.createInvoice(
                    patientId: widget.patientId,
                    lines: lines,
                    notes: _notes.text.trim().isNotEmpty ? _notes.text.trim() : 'إجراءات أسنان مخططة',
                  );
                } catch (_) {}
              }

              Navigator.pop(context, true);
            } catch (e) {
              setState(() => _error = describeError(e));
            }
          },
          child: const Text('حفظ الإجراء'),
        ),
      ],
    );
  }
}

/// Instant Payment Collection Dialog for Patient Dental Treatments.
class _CollectDentalPaymentDialog extends StatefulWidget {
  const _CollectDentalPaymentDialog({required this.patientId, required this.patientName});

  final String patientId;
  final String patientName;

  @override
  State<_CollectDentalPaymentDialog> createState() => _CollectDentalPaymentDialogState();
}

class _CollectDentalPaymentDialogState extends State<_CollectDentalPaymentDialog> {
  final _amount = TextEditingController();
  final _notes = TextEditingController();
  String _method = 'cash';
  String? _selectedInvoiceId;
  String? _error;
  bool _submitting = false;

  @override
  void dispose() {
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final invoices = store.invoices(patientId: widget.patientId).where((i) => !i.isPaid && !i.isVoid).toList();

    if (_selectedInvoiceId == null && invoices.isNotEmpty) {
      _selectedInvoiceId = invoices.first.id;
      _amount.text = '${invoices.first.remainingMinor / 100}';
    }

    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.point_of_sale, color: Color(0xFF0F766E)),
          const SizedBox(width: 10),
          Expanded(child: Text('قبض دفعة من المريض — ${widget.patientName}')),
        ],
      ),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (invoices.isEmpty) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.amber.withValues(alpha: 0.3)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.info_outline, color: Colors.amber, size: 20),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'لا توجد فواتير مفتوحة غير مسددة للمريض حالياً. يمكنك إنشاء إجراء جديد أو فوترة خطة العلاج أولاً.',
                          style: TextStyle(fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
              ] else ...[
                SmartSelect<String>(
                  label: 'اختر الفاتورة للتحصيل',
                  value: _selectedInvoiceId,
                  items: invoices.map((inv) {
                    return DropdownMenuItem(
                      value: inv.id,
                      child: Text('فاتورة ${inv.no} (المتبقي: ${MoneyRules.format(inv.remainingMinor, currency: store.currency)})'),
                    );
                  }).toList(),
                  onChanged: (v) {
                    setState(() {
                      _selectedInvoiceId = v;
                      final inv = invoices.firstWhere((i) => i.id == v);
                      _amount.text = '${inv.remainingMinor / 100}';
                    });
                  },
                ),
                const SizedBox(height: 12),
                SmartTextField(
                  controller: _amount,
                  label: 'المبلغ المقبوض (${store.currency})',
                  required: true,
                ),
                const SizedBox(height: 12),
                SmartSelect<String>(
                  label: 'طريقة الدفع',
                  value: _method,
                  items: const [
                    DropdownMenuItem(value: 'cash', child: Text('نقداً (كاش)')),
                    DropdownMenuItem(value: 'card', child: Text('بطاقة مصرفية / دفع إلكتروني')),
                    DropdownMenuItem(value: 'bank', child: Text('حوالة / إيداع مصرفي')),
                  ],
                  onChanged: (v) => setState(() => _method = v ?? 'cash'),
                ),
                const SizedBox(height: 12),
                SmartTextField(controller: _notes, label: 'ملاحظات سند القبض', maxLines: 2),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ],
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
        if (invoices.isNotEmpty)
          FilledButton.icon(
            onPressed: _submitting
                ? null
                : () {
                    final val = double.tryParse(_amount.text) ?? 0;
                    final minor = (val * 100).round();
                    if (minor <= 0) {
                      setState(() => _error = 'أدخل مبلغ قبض صحيح أكبر من الصفر');
                      return;
                    }
                    if (_selectedInvoiceId == null) {
                      setState(() => _error = 'اختر الفاتورة المطلوب تحصيلها');
                      return;
                    }

                    setState(() {
                      _submitting = true;
                      _error = null;
                    });

                    try {
                      store.collectPayment(
                        invoiceId: _selectedInvoiceId!,
                        amountMinor: minor,
                        method: _method,
                        idempotencyKey: store.newId,
                      );
                      Navigator.pop(context, true);
                    } catch (e) {
                      setState(() {
                        _submitting = false;
                        _error = describeError(e);
                      });
                    }
                  },
            icon: const Icon(Icons.check, size: 18),
            label: Text(_submitting ? 'جاري التحصيل...' : 'تأكيد قبض الدفعة 💵'),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
          ),
      ],
    );
  }
}
