import 'package:flutter/material.dart';

import '../app.dart';
import '../clinical/anatomical_odontogram.dart';
import '../domain/models.dart';
import '../domain/rules.dart';
import '../storage/clinic_store.dart';
import '../ui/adaptive.dart';
import '../ui/patient_context.dart';
import '../ui/widgets.dart';

class DentalPage extends StatefulWidget {
  /// [patient] pins the chart to one patient (used inside the patient workspace, where
  /// the patient is already known and must never be asked for again). [embedded] hides
  /// the back-to-list control and the page-level padding.
  const DentalPage({super.key, this.patient, this.embedded = false});

  final Patient? patient;
  final bool embedded;

  @override
  State<DentalPage> createState() => _DentalPageState();
}

class _DentalPageState extends State<DentalPage> {
  final _search = TextEditingController();
  Patient? _patient;
  int? _localTooth;
  PatientContext? _ctx;

  /// Selected tooth lives in the shared PatientContext when there is one, so the
  /// dental chart, procedures and lab tabs agree on it.
  int? get _selectedTooth => _ctx != null ? _ctx!.selectedTooth : _localTooth;
  set _selectedTooth(int? value) {
    _localTooth = value;
    _ctx?.selectTooth(value);
  }
  final Map<int, Set<String>> _sessionTreatments = {};
  final List<DentalTreatmentRecord> _sessionRecords = [];

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final store = controller.store;
    _ctx = PatientContextScope.maybeOf(context);
    if (widget.patient != null) {
      _patient = widget.patient;
    } else if (_patient == null && controller.activePatient != null) {
      _patient = controller.activePatient;
    }

    if (_patient == null) {
      final patients = store.patients(search: _search.text, limit: 20);
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Row(
            children: [
              const Icon(Icons.medical_services_outlined, color: Color(0xFF164E63), size: 28),
              const SizedBox(width: 12),
              Flexible(child: Text('عيادة ومخطط الأسنان', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold))),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: fieldWidth(context, 380),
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
      padding: widget.embedded ? const EdgeInsets.fromLTRB(12, 12, 12, 24) : const EdgeInsets.all(24),
      children: [
        // 1. Patient Profile Header
        Row(
          children: [
            if (!widget.embedded) ...[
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
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.embedded ? 'مخطط الأسنان' : 'مخطط الأسنان — ${_patient!.name}',
                    style: Theme.of(context).textTheme.titleLarge,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (!widget.embedded)
                    Text(
                      '${_patient!.phone.isEmpty ? 'بلا هاتف' : _patient!.phone} · ${_patient!.sex == 'male' ? 'ذكر' : 'أنثى'} · الرقم الطبي: ${_patient!.mrn.isEmpty ? 'قيد التوليد' : _patient!.mrn}',
                      style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                    ),
                ],
              ),
            ),
            AdaptiveActions(
              actions: [
                if (store.can('dental', 'edit'))
                  AdaptiveAction(label: 'إجراء جديد', icon: Icons.add, primary: true, onPressed: () => _addProcedure(context, store)),
                if (store.can('billing', 'create'))
                  AdaptiveAction(label: 'قبض دفعة 💳', icon: Icons.point_of_sale, tonal: true, onPressed: () => _collectPayment(context, store)),
              ],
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
            labPendingTeeth: store
                .dentalLabOrders(patientId: _patient?.id ?? '')
                .where((o) => o.isActive)
                .map((o) => o.tooth)
                .toSet(),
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
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isCompact = constraints.maxWidth < 640;
                    if (isCompact) {
                      return Column(
                        children: [
                          Row(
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
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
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
                        ],
                      );
                    }
                    return Row(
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
                    );
                  },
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
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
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
                Text(
                  label,
                  style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    value,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: color),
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
  final _addonPrice = TextEditingController(text: '0');
  final _addonName = TextEditingController();
  final _notes = TextEditingController();
  bool _syncBilling = true;
  bool _showAddonFields = false;
  String? _error;
  bool _saving = false;

  // Dental Lab Tab Controllers
  final _labName = TextEditingController(text: 'مخبر النخبة للتعويضات');
  final _workType = TextEditingController(text: 'تاج زيركونيا');
  final _shade = TextEditingController(text: 'A2');
  final _labCost = TextEditingController(text: '5000');
  final _expectedDate = TextEditingController();
  final _labNotes = TextEditingController();
  bool _savingLab = false;

  // Consumables Tab Controllers
  final _materialName = TextEditingController(text: 'كاربولة بنج ليدوكائين 2%');
  final _materialQty = TextEditingController(text: '1');
  final _materialUnit = TextEditingController(text: 'كاربولة');
  final _materialCost = TextEditingController(text: '500');
  bool _savingConsumable = false;

  bool _initializedPrice = false;

  @override
  void initState() {
    super.initState();
    final nextWeek = DateTime.now().add(const Duration(days: 5)).toIso8601String().substring(0, 10);
    _expectedDate.text = nextWeek;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initializedPrice) {
      _initializedPrice = true;
      final store = AppScope.of(context).store;
      _updateDefaultPrice(_activeTool, store);
    }
  }

  @override
  void dispose() {
    _price.dispose();
    _addonPrice.dispose();
    _addonName.dispose();
    _notes.dispose();
    _labName.dispose();
    _workType.dispose();
    _shade.dispose();
    _labCost.dispose();
    _expectedDate.dispose();
    _labNotes.dispose();
    _materialName.dispose();
    _materialQty.dispose();
    _materialUnit.dispose();
    _materialCost.dispose();
    super.dispose();
  }

  void _updateDefaultPrice(DentalChartTool tool, [ClinicStore? store]) {
    final code = switch (tool) {
      DentalChartTool.filling => 'DEN-FILL-C',
      DentalChartTool.crown => 'DEN-CROWN',
      DentalChartTool.endo => 'DEN-RCT',
      DentalChartTool.implant => 'DEN-IMP',
      DentalChartTool.veneer => 'DEN-VENEER',
      DentalChartTool.extraction => 'DEN-EXT-S',
      _ => 'DEN-FILL-C',
    };

    if (store != null) {
      final catalog = store.serviceCatalog();
      final match = catalog.where((s) => s.code == code).firstOrNull;
      if (match != null) {
        _price.text = (match.defaultPriceMinor ~/ 100).toString();
        return;
      }
    }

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
    final labOrders = store.dentalLabOrders(patientId: widget.patientId, tooth: tooth);
    final consumables = store.procedureConsumables(patientId: widget.patientId, tooth: tooth);
    final profitability = store.calculateToothProfitability(patientId: widget.patientId, tooth: tooth);

    final baseMinor = MoneyRules.tryParseMinor(_price.text) ?? 0;
    final addonMinor = MoneyRules.tryParseMinor(_addonPrice.text) ?? 0;
    final basePrice = baseMinor / 100;
    final addonPrice = addonMinor / 100;
    final totalPrice = (baseMinor + addonMinor) / 100;

    return DefaultTabController(
      length: 3,
      child: AlertDialog(
        titlePadding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
        contentPadding: EdgeInsets.zero,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: const Color(0xFF0F766E).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.badge_outlined, color: Color(0xFF0F766E), size: 22),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          'السن $tooth — ${DentalRules.description(tooth)}',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: (findings.isEmpty && procedures.isEmpty) ? Colors.green.withValues(alpha: 0.12) : const Color(0xFF0F766E).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          (findings.isEmpty && procedures.isEmpty) ? 'سليم 🌿' : '${procedures.length + findings.length} سجل',
                          style: TextStyle(
                            color: (findings.isEmpty && procedures.isEmpty) ? Colors.green[800] : const Color(0xFF0F766E),
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Text('الأسطح: ${surfaces.map(DentalRules.surfaceLabel).join('، ')}', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                ],
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: dialogWidth(context, max: 560),
          height: 580,
          child: Column(
            children: [
              const Material(
                color: Color(0xFFF8FAFC),
                child: TabBar(
                  labelColor: Color(0xFF0F766E),
                  unselectedLabelColor: Color(0xFF64748B),
                  indicatorColor: Color(0xFF0F766E),
                  tabs: [
                    Tab(icon: Icon(Icons.healing_outlined, size: 16), text: 'المعالجة 🦷'),
                    Tab(icon: Icon(Icons.biotech_outlined, size: 16), text: 'المخبر 🔬'),
                    Tab(icon: Icon(Icons.science_outlined, size: 16), text: 'المستهلكات والربحية 🧪'),
                  ],
                ),
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    // TAB 1: Procedure & Pricing
                    _buildProcedureTab(store, surfaces, findings, procedures, basePrice, addonPrice, totalPrice),
                    // TAB 2: Dental Lab Orders
                    _buildLabTab(store, labOrders),
                    // TAB 3: Consumables & Profitability
                    _buildConsumablesTab(store, consumables, profitability),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('إغلاق')),
          if (store.can('dental', 'edit')) ...[
            FilledButton.icon(
              onPressed: () async {
                final added = await showDialog<bool>(
                  context: context,
                  builder: (_) => _FindingFormDialog(patientId: widget.patientId, tooth: widget.tooth),
                );
                if (added == true && mounted) setState(() {});
              },
              icon: const Icon(Icons.visibility_outlined, size: 16),
              label: const Text('تسجيل كشف'),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF164E63)),
            ),
            FilledButton.icon(
              onPressed: _saving ? null : () => _applyTreatment(store),
              icon: const Icon(Icons.check, size: 16),
              label: Text(_saving ? 'جاري الحفظ...' : 'حفظ معالجة السن 💾'),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildProcedureTab(
    ClinicStore store,
    List<String> surfaces,
    List<DentalFinding> findings,
    List<DentalProcedure> procedures,
    double basePrice,
    double addonPrice,
    double totalPrice,
  ) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Current Tooth Status Glance Banner
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: (findings.isEmpty && procedures.isEmpty)
                  ? Colors.green.withValues(alpha: 0.08)
                  : const Color(0xFF164E63).withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: (findings.isEmpty && procedures.isEmpty)
                    ? Colors.green.withValues(alpha: 0.25)
                    : const Color(0xFF164E63).withValues(alpha: 0.2),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  (findings.isEmpty && procedures.isEmpty) ? Icons.check_circle_outline : Icons.info_outline,
                  size: 16,
                  color: (findings.isEmpty && procedures.isEmpty) ? Colors.green[700] : const Color(0xFF164E63),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    (findings.isEmpty && procedures.isEmpty)
                        ? 'حالة السن: سليم وطبيعي (لا توجد معالجات أو كشوف مسجلة)'
                        : 'الحالة الحالية: ${[...procedures.map((p) => p.procedureName), ...findings.map((f) => f.conditionLabel)].join(' · ')}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: (findings.isEmpty && procedures.isEmpty) ? Colors.green[800] : const Color(0xFF164E63),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),

          if (store.can('dental', 'edit')) ...[
            Container(
              padding: const EdgeInsets.all(14),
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
                      Icon(Icons.flash_on, color: Color(0xFF0F766E), size: 18),
                      SizedBox(width: 8),
                      Text('المعالجة السريعة (اختر بنقرة واحدة)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // Quick presets with colors & icons
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      (DentalChartTool.crown, '👑 تاج / تلبيسة', const Color(0xFF9333EA)),
                      (DentalChartTool.filling, '🔹 حشوة تجميلية', const Color(0xFF64748B)),
                      (DentalChartTool.endo, '🩺 معالجة لبية', const Color(0xFF0284C7)),
                      (DentalChartTool.extraction, '🦷 قلع سن', const Color(0xFFEF4444)),
                      (DentalChartTool.veneer, '✨ فينير إيماكس', const Color(0xFF6366F1)),
                      (DentalChartTool.implant, '🔩 زرعة سنية', const Color(0xFF475569)),
                    ].map((item) {
                      final isSelected = _activeTool == item.$1;
                      return ChoiceChip(
                        avatar: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(color: item.$3, shape: BoxShape.circle),
                        ),
                        label: Text(item.$2),
                        selected: isSelected,
                        selectedColor: item.$3.withValues(alpha: 0.15),
                        labelStyle: TextStyle(
                          color: isSelected ? item.$3 : const Color(0xFF1E293B),
                          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                          fontSize: 11,
                        ),
                        side: BorderSide(
                          color: isSelected ? item.$3 : const Color(0xFFCBD5E1),
                          width: isSelected ? 1.5 : 1,
                        ),
                        onSelected: (val) {
                          if (val) {
                            setState(() {
                              _activeTool = item.$1;
                              _updateDefaultPrice(item.$1, store);
                              if (item.$1 == DentalChartTool.crown || item.$1 == DentalChartTool.extraction || item.$1 == DentalChartTool.implant) {
                                _surface = 'whole';
                              }
                            });
                          }
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),

                  // Interactive Surface Selector Chips
                  const Text('السطح المراد معالجته:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF64748B))),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: surfaces.map((s) {
                      final isSelected = _surface == s;
                      return ChoiceChip(
                        label: Text(DentalRules.surfaceLabel(s)),
                        selected: isSelected,
                        selectedColor: const Color(0xFF0F766E).withValues(alpha: 0.15),
                        labelStyle: TextStyle(
                          color: isSelected ? const Color(0xFF0F766E) : const Color(0xFF1E293B),
                          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                          fontSize: 11,
                        ),
                        side: BorderSide(
                          color: isSelected ? const Color(0xFF0F766E) : const Color(0xFFCBD5E1),
                          width: isSelected ? 1.5 : 1,
                        ),
                        onSelected: (val) {
                          if (val) setState(() => _surface = s);
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),

                  // Price and Add-ons
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: SmartTextField(
                          controller: _price,
                          label: 'التكلفة (${store.currency})',
                          hint: 'السعر المعتمد من لائحة التسعير',
                          required: true,
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      if (_showAddonFields) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: SmartTextField(
                            controller: _addonPrice,
                            label: 'إضافات فوق السعر (${store.currency})',
                            hint: '0',
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                      ],
                    ],
                  ),

                  if (!_showAddonFields) ...[
                    const SizedBox(height: 4),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: () => setState(() => _showAddonFields = true),
                        icon: const Icon(Icons.add, size: 14, color: Color(0xFF0F766E)),
                        label: const Text('إضافة تكلفة خاصة (تخدير خاص، وتد معدني...)', style: TextStyle(fontSize: 11, color: Color(0xFF0F766E))),
                      ),
                    ),
                  ] else ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: SmartTextField(
                            controller: _addonName,
                            label: 'بيان/سبب الإضافة (اختياري)',
                            hint: 'مثلاً: وتد معدني، مادة تبييض إضافية، تخدير خاص...',
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, size: 16, color: Color(0xFF64748B)),
                          tooltip: 'إخفاء الإضافات',
                          onPressed: () => setState(() {
                            _showAddonFields = false;
                            _addonPrice.text = '0';
                            _addonName.clear();
                          }),
                        ),
                      ],
                    ),
                  ],

                  const SizedBox(height: 8),
                  // Live Total Card
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F766E).withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFF0F766E).withValues(alpha: 0.25)),
                    ),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        const Text('السعر الإجمالي النهائي:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF0F766E))),
                        Text(
                          '${totalPrice.toStringAsFixed(0)} ${store.currency} (أساسي: ${basePrice.toStringAsFixed(0)} + إضافات: ${addonPrice.toStringAsFixed(0)})',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF0F766E)),
                        ),
                      ],
                    ),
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
                  const SizedBox(height: 10),

                  // Prominent Save Treatment Button
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _saving ? null : () => _applyTreatment(store),
                      icon: const Icon(Icons.check_circle_outline, size: 18),
                      label: Text(
                        _saving ? 'جاري الحفظ...' : 'حفظ المعالجة وتحديث المخطط 💾 (${totalPrice.toStringAsFixed(0)} ${store.currency})',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0F766E),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Quick Diagnostic / Finding Section
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.amber.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.amber.withValues(alpha: 0.3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.visibility_outlined, color: Color(0xFFD97706), size: 18),
                          SizedBox(width: 6),
                          Text('كشف وتشخيص سريع للسن:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFFB45309))),
                        ],
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          final added = await showDialog<bool>(
                            context: context,
                            builder: (_) => _FindingFormDialog(patientId: widget.patientId, tooth: widget.tooth),
                          );
                          if (added == true && mounted) setState(() {});
                        },
                        icon: const Icon(Icons.add_circle_outline, size: 14),
                        label: const Text('كشف مفصل', style: TextStyle(fontSize: 11)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      ('caries', '⚠️ تسوس (Caries)', 'تسوس'),
                      ('fracture', '⚡ كسر سن', 'كسر سن'),
                      ('pulpitis', '🩸 ألم/التهاب عصب', 'التهاب عصب'),
                      ('gingivitis', '📉 تراجع لثوي', 'تراجع لثوي'),
                      ('missing', '❌ سن مفقود', 'سن مفقود'),
                    ].map((f) => ActionChip(
                      avatar: const Icon(Icons.add, size: 12, color: Color(0xFFB45309)),
                      label: Text(f.$2, style: const TextStyle(fontSize: 10, color: Color(0xFF78350F))),
                      backgroundColor: Colors.white,
                      side: BorderSide(color: Colors.amber.withValues(alpha: 0.4)),
                      onPressed: () => _quickAddFinding(store, f.$1, f.$3),
                    )).toList(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Active Findings and Procedures
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text('سجل المعالجات والكشوف الحالية (${findings.length + procedures.length}):', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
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
                      Text(DateFmt.smart(f.createdAt), style: const TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                      if (store.can('dental', 'edit'))
                        IconButton(
                          icon: const Icon(Icons.delete_outline, size: 16, color: Colors.red),
                          tooltip: 'حذف هذا الكشف (تراجع إذا أخطأ الطبيب)',
                          onPressed: () => _deleteFinding(store, f.id),
                        ),
                    ],
                  ),
                )),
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
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${p.procedureName} — ${DentalRules.surfaceLabel(p.surface)} (${MoneyRules.format(p.priceMinor, currency: store.currency)})',
                              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                            ),
                            if (p.addonName.isNotEmpty)
                              Text(
                                'إضافة: ${p.addonName} (+${MoneyRules.format(p.addonPriceMinor, currency: store.currency)})',
                                style: const TextStyle(fontSize: 11, color: Color(0xFF0F766E)),
                              ),
                          ],
                        ),
                      ),
                      Text(DateFmt.smart(p.plannedAt), style: const TextStyle(fontSize: 10, color: Color(0xFF64748B))),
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
      ),
    );
  }

  Widget _buildLabTab(ClinicStore store, List<DentalLabOrder> orders) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Existing lab orders
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('أوامر مخبر الأسنان للسن ${widget.tooth} (${orders.length})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              if (orders.isNotEmpty)
                Chip(
                  label: Text(
                    orders.any((o) => o.isActive) ? 'قيد المتابعة بالمخبر 🔬' : 'مكتملة',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                  backgroundColor: orders.any((o) => o.isActive) ? const Color(0xFF7C3AED).withValues(alpha: 0.12) : Colors.green.withValues(alpha: 0.12),
                ),
            ],
          ),
          const SizedBox(height: 8),

          if (orders.isEmpty)
            Container(
              padding: const EdgeInsets.all(16),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Text('لم يتم تحويل هذا السن إلى المخبر بعد', style: TextStyle(color: Color(0xFF64748B), fontSize: 12)),
            )
          else
            ...orders.map((o) => Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: _labStatusColor(o.status).withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(o.statusLabel, style: TextStyle(color: _labStatusColor(o.status), fontWeight: FontWeight.bold, fontSize: 11)),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${o.labName} — ${o.workType}',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                              ),
                            ),
                            Text(
                              MoneyRules.format(o.costMinor, currency: store.currency),
                              style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.red),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            if (o.shade.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(left: 12),
                                child: Text('اللون (Shade): ${o.shade}', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                              ),
                            Text('الإرسال: ${DateFmt.smart(o.sentAt)}', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                            if (o.expectedAt != null) ...[
                              const SizedBox(width: 12),
                              Text('المتوقع: ${DateFmt.smart(o.expectedAt!)}', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                            ],
                          ],
                        ),
                        if (store.can('dental', 'edit') && o.status != 'cancelled' && o.status != 'fitted') ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              if (o.status == 'sent')
                                OutlinedButton.icon(
                                  onPressed: () => _updateLabStatus(store, o.id, 'received'),
                                  icon: const Icon(Icons.inventory_2_outlined, size: 14),
                                  label: const Text('استلام الطبعة/التعويض 📦', style: TextStyle(fontSize: 11)),
                                ),
                              if (o.status == 'received')
                                FilledButton.icon(
                                  onPressed: () => _updateLabStatus(store, o.id, 'fitted'),
                                  icon: const Icon(Icons.done_all, size: 14),
                                  label: const Text('تم التركيب في فم المريض ✅', style: TextStyle(fontSize: 11)),
                                  style: FilledButton.styleFrom(backgroundColor: Colors.green),
                                ),
                              TextButton.icon(
                                onPressed: () => _updateLabStatus(store, o.id, 'cancelled'),
                                icon: const Icon(Icons.cancel_outlined, size: 14, color: Colors.red),
                                label: const Text('إلغاء الطلب ❌', style: TextStyle(color: Colors.red, fontSize: 11)),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                )),

          const SizedBox(height: 16),
          // Form to send to lab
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
                      Icon(Icons.add_task_outlined, color: Color(0xFF7C3AED), size: 18),
                      SizedBox(width: 8),
                      Text('إرسال طبعة أو عمل جديد إلى مخبر الأسنان', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SmartTextField(controller: _labName, label: 'اسم مخبر الأسنان', required: true),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 4,
                    children: ['مخبر النخبة للتعويضات', 'مخبر الأندلس', 'مخبر دمشق السني'].map((s) {
                      return ActionChip(
                        label: Text(s, style: const TextStyle(fontSize: 10)),
                        onPressed: () => setState(() => _labName.text = s),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: SmartTextField(controller: _workType, label: 'نوع العمل / التعويض', required: true),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: fieldWidth(context, 120),
                        child: SmartTextField(controller: _shade, label: 'اللون (Shade)'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 4,
                    children: ['تاج زيركونيا', 'جسر خزف', 'طبعة تشخيصية', 'فينير إيماكس', 'طابع إفرادي'].map((s) {
                      return ActionChip(
                        label: Text(s, style: const TextStyle(fontSize: 10)),
                        onPressed: () => setState(() => _workType.text = s),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: SmartTextField(controller: _labCost, label: 'تكلفة المخبر (${store.currency})', required: true),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('تاريخ الاستلام المتوقع', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF64748B))),
                            const SizedBox(height: 4),
                            InkWell(
                              onTap: () => _pickExpectedDate(context),
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: const Color(0xFFCBD5E1)),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.calendar_today_outlined, size: 16, color: Color(0xFF7C3AED)),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        DateFmt.formatIso(_expectedDate.text, smartMode: false),
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                                      ),
                                    ),
                                    const Icon(Icons.arrow_drop_down, size: 18, color: Color(0xFF64748B)),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      ('بعد 3 أيام', 3),
                      ('بعد 5 أيام', 5),
                      ('بعد أسبوع', 7),
                      ('بعد 10 أيام', 10),
                      ('بعد أسبوعين', 14),
                    ].map((preset) {
                      return ActionChip(
                        label: Text(preset.$1, style: const TextStyle(fontSize: 10)),
                        onPressed: () {
                          final d = DateTime.now().add(Duration(days: preset.$2));
                          setState(() => _expectedDate.text = DateFmt.date(d));
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 8),
                  SmartTextField(controller: _labNotes, label: 'تعليمات إضافية للمخبر (اختياري)'),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.icon(
                      onPressed: _savingLab ? null : () => _submitLabOrder(store),
                      icon: const Icon(Icons.send_outlined, size: 16),
                      label: Text(_savingLab ? 'جاري الإرسال...' : 'إرسال أمر العمل للمخبر وحفظه 🔬'),
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFF7C3AED)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildConsumablesTab(ClinicStore store, List<ProcedureConsumable> consumables, ({int revenueMinor, int labCostMinor, int consumablesCostMinor, int netProfitMinor}) prof) {
    final margin = prof.revenueMinor > 0 ? ((prof.netProfitMinor / prof.revenueMinor) * 100).toStringAsFixed(1) : '0';

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Profitability Summary Card
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  const Color(0xFF0F766E).withValues(alpha: 0.1),
                  const Color(0xFF164E63).withValues(alpha: 0.05),
                ],
              ),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFF0F766E).withValues(alpha: 0.3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('بطاقة التحليل المالي وربحية السن 📊', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF164E63))),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: prof.netProfitMinor >= 0 ? Colors.green.withValues(alpha: 0.15) : Colors.red.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'هامش الربح: $margin%',
                        style: TextStyle(
                          color: prof.netProfitMinor >= 0 ? Colors.green[800] : Colors.red[800],
                          fontWeight: FontWeight.bold,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final isCompact = constraints.maxWidth < 500;
                    if (isCompact) {
                      return Column(
                        children: [
                          Row(
                            children: [
                              Expanded(child: _profitMetric('إيراد السن', MoneyRules.format(prof.revenueMinor, currency: store.currency), Colors.teal[800]!)),
                              const SizedBox(width: 8),
                              Expanded(child: _profitMetric('تكلفة المخبر', MoneyRules.format(prof.labCostMinor, currency: store.currency), Colors.purple[800]!)),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(child: _profitMetric('المستهلكات', MoneyRules.format(prof.consumablesCostMinor, currency: store.currency), Colors.orange[800]!)),
                              const SizedBox(width: 8),
                              Expanded(child: _profitMetric('صافي الربح', MoneyRules.format(prof.netProfitMinor, currency: store.currency), prof.netProfitMinor >= 0 ? Colors.green[800]! : Colors.red[800]!)),
                            ],
                          ),
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(
                          child: _profitMetric('إيراد السن', MoneyRules.format(prof.revenueMinor, currency: store.currency), Colors.teal[800]!),
                        ),
                        Expanded(
                          child: _profitMetric('تكلفة المخبر', MoneyRules.format(prof.labCostMinor, currency: store.currency), Colors.purple[800]!),
                        ),
                        Expanded(
                          child: _profitMetric('المستهلكات', MoneyRules.format(prof.consumablesCostMinor, currency: store.currency), Colors.orange[800]!),
                        ),
                        Expanded(
                          child: _profitMetric('صافي الربح', MoneyRules.format(prof.netProfitMinor, currency: store.currency), prof.netProfitMinor >= 0 ? Colors.green[800]! : Colors.red[800]!),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Logged Consumables List
          Text('المستهلكات والمواد المصروفة للسن ${widget.tooth} (${consumables.length})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          const SizedBox(height: 8),

          if (consumables.isEmpty)
            Container(
              padding: const EdgeInsets.all(12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Text('لم يتم تسجيل مواد مستهلكة لهذا السن بعد', style: TextStyle(color: Color(0xFF64748B), fontSize: 12)),
            )
          else
            ...consumables.map((c) => Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.science_outlined, size: 16, color: Color(0xFF0F766E)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${c.materialName} (${c.qty} ${c.unit})',
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                        ),
                      ),
                      Text(
                        MoneyRules.format(c.costMinor, currency: store.currency),
                        style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.orange, fontSize: 12),
                      ),
                      if (store.can('dental', 'edit')) ...[
                        const SizedBox(width: 6),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, size: 16, color: Colors.red),
                          tooltip: 'حذف استهلاك هذه المادة',
                          onPressed: () => _deleteConsumable(store, c.id),
                        ),
                      ],
                    ],
                  ),
                )),

          const SizedBox(height: 16),

          // Add Consumable Form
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
                      Icon(Icons.add_shopping_cart, color: Color(0xFF0F766E), size: 18),
                      SizedBox(width: 8),
                      Text('تسجيل إخراج مادة ومستهلكات للعملية', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SmartTextField(controller: _materialName, label: 'اسم المادة المستهلكة', required: true),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      'كاربولة بنج ليدوكائين 2%',
                      'حشوة كومبوزيت ضوئية',
                      'مبرد روتاري NiTi',
                      'مادة طبعة ألجينات',
                      'معجون طبعة سيليكون',
                      'سمنت لاصق زجاجي',
                      'أقماع كوتا بيركا',
                    ].map((s) {
                      return ActionChip(
                        label: Text(s, style: const TextStyle(fontSize: 10)),
                        onPressed: () => setState(() => _materialName.text = s),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: SmartTextField(controller: _materialQty, label: 'الكمية', required: true),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SmartTextField(controller: _materialUnit, label: 'الوحدة'),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SmartTextField(controller: _materialCost, label: 'التكلفة (${store.currency})', required: true),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.icon(
                      onPressed: _savingConsumable ? null : () => _submitConsumable(store),
                      icon: const Icon(Icons.check, size: 16),
                      label: Text(_savingConsumable ? 'جاري الحفظ...' : 'تسجيل استهلاك المادة 🧪'),
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _profitMetric(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)), maxLines: 1, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text(value, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: color)),
        ),
      ],
    );
  }

  Color _labStatusColor(String status) => switch (status) {
        'sent' => const Color(0xFF7C3AED),
        'in_progress' => Colors.blue,
        'received' => const Color(0xFF0F766E),
        'fitted' => Colors.green,
        'cancelled' => Colors.red,
        _ => Colors.grey,
      };

  void _quickAddFinding(ClinicStore store, String conditionCode, String conditionName) {
    try {
      store.addFinding(
        patientId: widget.patientId,
        tooth: widget.tooth,
        surface: _surface,
        condition: conditionCode,
        notes: '',
      );
      setState(() {});
      showSnack(context, 'تم تسجيل $conditionName للسن ${widget.tooth} (${DentalRules.surfaceLabel(_surface)}) بنجاح');
    } catch (e) {
      showSnack(context, describeError(e), error: true);
    }
  }

  Future<void> _pickExpectedDate(BuildContext context) async {
    final now = DateTime.now();
    final current = DateTime.tryParse(_expectedDate.text) ?? now.add(const Duration(days: 5));
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: now.subtract(const Duration(days: 30)),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (picked != null) {
      setState(() => _expectedDate.text = DateFmt.date(picked));
    }
  }

  void _applyTreatment(ClinicStore store) {
    final basePriceMinor = MoneyRules.tryParseMinor(_price.text) ?? 0;
    final addonPriceMinor = MoneyRules.tryParseMinor(_addonPrice.text) ?? 0;
    final totalPriceMinor = basePriceMinor + addonPriceMinor;
    final addonName = _addonName.text.trim();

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
        priceMinor: totalPriceMinor,
        addonName: addonName,
        addonPriceMinor: addonPriceMinor,
        notes: _notes.text.trim(),
      );

      if (_syncBilling && totalPriceMinor > 0 && store.can('billing', 'create')) {
        try {
          final billNote = [
            if (_notes.text.trim().isNotEmpty) _notes.text.trim(),
            if (addonName.isNotEmpty && addonPriceMinor > 0)
              'إضافة: $addonName (+${MoneyRules.format(addonPriceMinor, currency: store.currency)})',
          ].join(' | ');

          store.billDentalProcedure(
            patientId: widget.patientId,
            tooth: widget.tooth,
            procedureName: _activeTool.label,
            priceMinor: totalPriceMinor,
            notes: billNote,
          );
        } catch (_) {}
      }

      setState(() {
        _saving = false;
        _notes.clear();
        _addonPrice.text = '0';
        _addonName.clear();
      });
      showSnack(context, 'تم حفظ معالجة ${_activeTool.label} وتوثيق التكلفة والإضافات بنجاح');
    } catch (e) {
      setState(() {
        _saving = false;
        _error = describeError(e);
      });
    }
  }

  void _submitLabOrder(ClinicStore store) {
    final costMinor = MoneyRules.tryParseMinor(_labCost.text) ?? 0;

    setState(() => _savingLab = true);
    try {
      store.addDentalLabOrder(
        patientId: widget.patientId,
        tooth: widget.tooth,
        labName: _labName.text.trim(),
        workType: _workType.text.trim(),
        shade: _shade.text.trim(),
        costMinor: costMinor,
        expectedAt: _expectedDate.text.trim().isEmpty ? null : DateTime.tryParse(_expectedDate.text.trim()),
        notes: _labNotes.text.trim(),
      );
      setState(() {
        _savingLab = false;
        _labNotes.clear();
      });
      showSnack(context, 'تم تحويل السن إلى المخبر بنجاح وتوثيق التكلفة');
    } catch (e) {
      setState(() => _savingLab = false);
      showSnack(context, describeError(e), error: true);
    }
  }

  void _updateLabStatus(ClinicStore store, String orderId, String newStatus) {
    try {
      store.updateDentalLabOrderStatus(
        orderId,
        newStatus,
        receivedAt: newStatus == 'received' ? DateTime.now() : null,
      );
      setState(() {});
      showSnack(context, 'تم تحديث حالة معاملة المخبر بنجاح');
    } catch (e) {
      showSnack(context, describeError(e), error: true);
    }
  }

  void _submitConsumable(ClinicStore store) {
    final qty = double.tryParse(_materialQty.text) ?? 1.0;
    final costMinor = MoneyRules.tryParseMinor(_materialCost.text) ?? 0;

    setState(() => _savingConsumable = true);
    try {
      store.addProcedureConsumable(
        patientId: widget.patientId,
        tooth: widget.tooth,
        materialName: _materialName.text.trim(),
        qty: qty,
        unit: _materialUnit.text.trim(),
        costMinor: costMinor,
      );
      setState(() {
        _savingConsumable = false;
      });
      showSnack(context, 'تم توثيق استهلاك المادة بنجاح وتحديث ربحية السن');
    } catch (e) {
      setState(() => _savingConsumable = false);
      showSnack(context, describeError(e), error: true);
    }
  }

  void _deleteConsumable(ClinicStore store, String id) {
    try {
      store.deleteProcedureConsumable(id);
      setState(() {});
      showSnack(context, 'تم حذف استهلاك المادة');
    } catch (e) {
      showSnack(context, describeError(e), error: true);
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
        width: dialogWidth(context, max: 400),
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
        width: dialogWidth(context, max: 480),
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
              final priceMinor = MoneyRules.tryParseMinor(_price.text) ?? 0;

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
        width: dialogWidth(context, max: 440),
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
                    final minor = MoneyRules.tryParseMinor(_amount.text) ?? 0;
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
