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
          Text('مخطط الأسنان', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          SizedBox(
            width: 360,
            child: SmartTextField(
              controller: _search,
              label: 'بحث عن مريض لفتح المخطط',
              onChanged: (_) => setState(() {}),
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            title: 'اختر مريضاً',
            child: patients.isEmpty
                ? const EmptyState(message: 'لا مرضى مطابقون', icon: Icons.person_search_outlined)
                : Column(
                    children: patients
                        .map((p) => ListTile(
                              title: Text(p.name),
                              subtitle: Text(p.phone),
                              trailing: const Icon(Icons.chevron_left),
                              onTap: () => setState(() => _patient = p),
                            ))
                        .toList(),
                  ),
          ),
          const SizedBox(height: 24),
          SectionCard(
            title: 'المخطط السني التفاعلي (عرض تشريحي مباشر)',
            subtitle: 'يمكنك تجربة المخطط والأدوات التفاعلية وسجل المعالجات مباشرة',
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

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Row(
          children: [
            IconButton(
              icon: const Icon(Icons.arrow_forward),
              onPressed: () => setState(() {
                _patient = null;
                _selectedTooth = null;
              }),
            ),
            Expanded(
              child: Text('مخطط الأسنان — ${_patient!.name}', style: Theme.of(context).textTheme.titleLarge),
            ),
            if (store.can('dental', 'edit'))
              FilledButton.icon(
                onPressed: () => _addProcedure(context, store),
                icon: const Icon(Icons.add),
                label: const Text('إجراء جديد'),
              ),
          ],
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: 'المخطط السني',
          subtitle: 'مخطط تشريحي تفاعلي للأقواس العلوية والسفلية — اختر المعالجة من الشريط وطبقها مباشرة على السن',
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
        DentalTreatmentLogCard(
          records: treatmentRecords,
          onReset: () => _resetTreatments(store),
          onRecordTap: (rec) {
            setState(() => _selectedTooth = rec.tooth);
          },
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: 'خطة العلاج',
          subtitle: '${summary.planned} مخطط (${summary.plannedMinor ~/ 100}) · ${summary.completed} مكتمل (${summary.completedMinor ~/ 100})',
          actions: [
            if (store.can('dental', 'edit'))
              TextButton.icon(
                onPressed: () => _addProcedure(context, store),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('إضافة'),
              ),
          ],
          child: procedures.isEmpty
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
                      flex: 2,
                      cell: (ctx, p) => store.can('dental', 'edit') && p.status != 'completed' && p.status != 'cancelled'
                          ? PopupMenuButton<String>(
                              icon: const Icon(Icons.more_vert, size: 18),
                              onSelected: (status) {
                                try {
                                  store.updateProcedureStatus(p.id, status);
                                  setState(() {});
                                } catch (e) {
                                  showSnack(ctx, describeError(e), error: true);
                                }
                              },
                              itemBuilder: (_) => [
                                if (p.status == 'planned') const PopupMenuItem(value: 'in_progress', child: Text('بدء التنفيذ')),
                                if (p.status == 'in_progress') const PopupMenuItem(value: 'completed', child: Text('إكمال')),
                                const PopupMenuItem(value: 'cancelled', child: Text('إلغاء')),
                              ],
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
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
      showSnack(context, 'السن $tooth — ${DentalRules.description(tooth)}');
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
        store.addFinding(
          patientId: _patient!.id,
          tooth: tooth,
          surface: 'whole',
          condition: 'healthy',
        );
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
        showSnack(context, 'تمت إزالة المعالجة من السن $tooth');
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
      showSnack(context, 'تم تطبيق ${tool.label} على السن $tooth بنجاح');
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
          store.addFinding(
            patientId: _patient!.id,
            tooth: tooth,
            surface: 'whole',
            condition: 'healthy',
          );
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

class _ToothDialog extends StatelessWidget {
  const _ToothDialog({required this.patientId, required this.tooth});

  final String patientId;
  final int tooth;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final findings = store.findings(patientId).where((f) => f.tooth == tooth).toList();
    final surfaces = DentalRules.surfaces(tooth);

    return AlertDialog(
      title: Text('السن $tooth — ${DentalRules.description(tooth)}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('الأسطح: ${surfaces.map(DentalRules.surfaceLabel).join('، ')}'),
              const SizedBox(height: 12),
              if (findings.isEmpty)
                const Text('لا كشف مسجل لهذا السن')
              else
                ...findings.map((f) => ListTile(
                      dense: true,
                      title: Text('${f.conditionLabel} — ${f.surfaceLabel}'),
                      subtitle: Text(f.notes),
                      trailing: Text(DateFmt.date(f.createdAt), textDirection: TextDirection.ltr),
                    )),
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
                builder: (_) => _FindingFormDialog(patientId: patientId, tooth: tooth),
              );
              if (added == true && context.mounted) {
                Navigator.pop(context);
              }
            },
            child: const Text('تسجيل كشف'),
          ),
      ],
    );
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
  String? _error;

  @override
  void dispose() {
    _tooth.dispose();
    _name.dispose();
    _price.dispose();
    _notes.dispose();
    super.dispose();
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
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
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
              const SizedBox(height: 12),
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
              store.addProcedures(
                patientId: widget.patientId,
                teeth: teeth,
                surface: _surface,
                procedureName: _name.text.trim(),
                priceMinor: (price * 100).round(),
                notes: _notes.text.trim(),
                encounterId: _encounterId ?? '',
              );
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