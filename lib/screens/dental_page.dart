import 'package:flutter/material.dart';

import '../app.dart';
import '../domain/models.dart';
import '../domain/rules.dart';
import '../storage/clinic_store.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

class DentalPage extends StatefulWidget {
  const DentalPage({super.key});

  @override
  State<DentalPage> createState() => _DentalPageState();
}

class _DentalPageState extends State<DentalPage> {
  final _search = TextEditingController();
  Patient? _patient;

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
        ],
      );
    }

    final chart = store.chartFor(_patient!.id);
    final procedures = store.procedures(_patient!.id);
    final summary = store.planSummary(_patient!.id);

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Row(
          children: [
            IconButton(
              icon: const Icon(Icons.arrow_forward),
              onPressed: () => setState(() => _patient = null),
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
        _Odontogram(
          chart: chart,
          onToothTap: (tooth) => _toothDialog(context, store, tooth),
        ),
        const SizedBox(height: 16),
        const _Legend(),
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
}

class _Odontogram extends StatelessWidget {
  const _Odontogram({required this.chart, required this.onToothTap});

  final Map<int, Map<String, String>> chart;
  final void Function(int tooth) onToothTap;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'المخطط السني',
      subtitle: 'اضغط على سن لعرض حالته أو تسجيل كشف',
      child: Column(
        children: [
          Text('الفك العلوي', style: Theme.of(context).textTheme.labelSmall),
          const SizedBox(height: 8),
          _archRow(context, DentalRules.upperPermanent),
          const SizedBox(height: 4),
          _archRow(context, DentalRules.upperPrimary, primary: true),
          const Divider(height: 24),
          _archRow(context, DentalRules.lowerPrimary, primary: true),
          const SizedBox(height: 4),
          _archRow(context, DentalRules.lowerPermanent),
          const SizedBox(height: 8),
          Text('الفك السفلي', style: Theme.of(context).textTheme.labelSmall),
        ],
      ),
    );
  }

  Widget _archRow(BuildContext context, List<int> teeth, {bool primary = false}) {
    final t = context.tokens;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: teeth.map((tooth) {
        final surfaces = chart[tooth];
        final condition = DentalRules.dominantCondition(surfaces);
        final missing = DentalRules.isMissing(surfaces);
        final color = _conditionColor(condition, t);
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Tooltip(
            message: '${DentalRules.description(tooth)}\n${condition != null ? DentalRules.conditionLabel(condition) : 'سليم'}',
            child: InkWell(
              onTap: () => onToothTap(tooth),
              borderRadius: BorderRadius.circular(6),
              child: Container(
                width: primary ? 28 : 34,
                height: primary ? 32 : 38,
                decoration: BoxDecoration(
                  color: missing ? t.canvas : color.withValues(alpha: 0.15),
                  border: Border.all(color: missing ? t.border : color, width: 1.5),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (missing)
                      Icon(Icons.close, size: 14, color: t.inkMuted)
                    else if (condition != null && condition != 'healthy')
                      Icon(_conditionIcon(condition), size: 14, color: color),
                    Text(
                      '$tooth',
                      style: TextStyle(fontSize: primary ? 9 : 11, color: t.ink, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  Color _conditionColor(String? condition, ClinicTokens t) {
    switch (condition) {
      case 'caries':
        return t.error;
      case 'restoration_composite':
      case 'restoration_amalgam':
        return t.info;
      case 'crown':
      case 'bridge_abutment':
        return t.warning;
      case 'endodontic':
        return const Color(0xFF7C3AED);
      case 'implant':
        return t.primary;
      case 'missing':
      case 'extraction':
        return t.inkMuted;
      default:
        return t.success;
    }
  }

  IconData _conditionIcon(String condition) {
    switch (condition) {
      case 'caries':
        return Icons.brightness_1;
      case 'restoration_composite':
      case 'restoration_amalgam':
        return Icons.square;
      case 'crown':
        return Icons.workspace_premium;
      case 'endodontic':
        return Icons.vertical_align_bottom;
      case 'implant':
        return Icons.hardware;
      default:
        return Icons.circle_outlined;
    }
  }
}

class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final items = <(String, Color, IconData)>[
      ('سليم', t.success, Icons.circle_outlined),
      ('تسوس', t.error, Icons.brightness_1),
      ('حشوة', t.info, Icons.square),
      ('تاج', t.warning, Icons.workspace_premium),
      ('لب', const Color(0xFF7C3AED), Icons.vertical_align_bottom),
      ('زرعة', t.primary, Icons.hardware),
      ('مفقود', t.inkMuted, Icons.close),
    ];
    return Wrap(
      spacing: 16,
      runSpacing: 8,
      children: items
          .map((i) => Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(i.$3, size: 14, color: i.$2),
                  const SizedBox(width: 4),
                  Text(i.$1, style: TextStyle(fontSize: 12, color: t.inkMuted)),
                ],
              ))
          .toList(),
    );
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