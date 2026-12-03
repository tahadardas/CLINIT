import 'package:flutter/material.dart';

import '../app.dart';
import '../domain/models.dart';
import '../domain/rules.dart';
import '../storage/clinic_store.dart';
import '../ui/widgets.dart';
import '../ui/adaptive.dart';
import 'patient_dossier_page.dart';

class EncountersPage extends StatefulWidget {
  const EncountersPage({super.key});

  @override
  State<EncountersPage> createState() => _EncountersPageState();
}

class _EncountersPageState extends State<EncountersPage> {
  final _search = TextEditingController();
  String _filter = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final all = store.encounters(limit: 200);
    final rows = _filter.isEmpty
        ? all
        : all.where((e) => e.patientName.contains(_filter) || e.complaint.contains(_filter)).toList();

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Row(
          children: [
            Expanded(
              child: Text('الزيارات السريرية', style: Theme.of(context).textTheme.titleLarge),
            ),
            if (store.can('encounters', 'create'))
              FilledButton.icon(
                onPressed: () => _create(context, store),
                icon: const Icon(Icons.add),
                label: const Text('زيارة جديدة'),
              ),
          ],
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: fieldWidth(context, 320),
          child: SmartTextField(
            controller: _search,
            label: 'بحث باسم المريض أو سبب المراجعة',
            onChanged: (v) => setState(() => _filter = v.trim()),
          ),
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: 'سجل الزيارات',
          subtitle: '${rows.length} زيارة',
          child: rows.isEmpty
              ? const EmptyState(message: 'لا زيارات مطابقة', icon: Icons.event_note_outlined)
              : DataGrid<Encounter>(
                  rows: rows,
                  pageSize: 15,
                  columns: [
                    GridColumn(label: 'التاريخ', flex: 2, sortValue: (e) => e.visitAt.millisecondsSinceEpoch, cell: (_, e) => Text(DateFmt.smart(e.visitAt))),
                    GridColumn(label: 'المريض', flex: 3, cell: (_, e) => Text(e.patientName, overflow: TextOverflow.ellipsis)),
                    GridColumn(label: 'الطبيب', flex: 2, cell: (_, e) => Text(e.doctorName)),
                    GridColumn(label: 'سبب المراجعة', flex: 4, cell: (_, e) => Text(e.complaint, overflow: TextOverflow.ellipsis)),
                    GridColumn(
                      label: 'الحالة',
                      flex: 2,
                      cell: (_, e) => e.isSigned
                          ? const StatusChip('موقعة', tone: StatusTone.success, compact: true)
                          : const StatusChip('مسودة', tone: StatusTone.pending, compact: true),
                    ),
                    GridColumn(
                      label: '',
                      flex: 2,
                      cell: (ctx, e) => Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.folder_open_outlined, size: 18),
                            tooltip: 'ملف المريض',
                            onPressed: () {
                              AppScope.read(ctx).setActivePatient(e.patientId);
                              Navigator.of(ctx).push(
                                MaterialPageRoute<void>(builder: (_) => PatientWorkspace(patientId: e.patientId)),
                              );
                            },
                          ),
                          IconButton(
                            icon: const Icon(Icons.open_in_new, size: 18),
                            tooltip: 'فتح التفاصيل',
                            onPressed: () => _openDetail(ctx, store, e),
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

  Future<void> _create(BuildContext context, ClinicStore store) async {
    final activePatient = AppScope.of(context).activePatient;
    final created = await showDialog<bool>(
      context: context,
      builder: (_) => EncounterFormDialog(initialPatient: activePatient),
    );
    if (created == true && mounted) setState(() {});
  }

  Future<void> _openDetail(BuildContext context, ClinicStore store, Encounter e) async {
    await showDialog<void>(
      context: context,
      builder: (_) => EncounterDetailDialog(encounterId: e.id),
    );
    if (mounted) setState(() {});
  }
}

class EncounterFormDialog extends StatefulWidget {
  const EncounterFormDialog({super.key, this.initialPatient});

  final Patient? initialPatient;

  @override
  State<EncounterFormDialog> createState() => _EncounterFormDialogState();
}

class _EncounterFormDialogState extends State<EncounterFormDialog> {
  final _patientSearch = TextEditingController();
  final _complaint = TextEditingController();
  final _notes = TextEditingController();
  final _examination = TextEditingController();
  final _diagnosis = TextEditingController();
  final _plan = TextEditingController();
  Patient? _patient;
  String? _error;

  @override
  void initState() {
    super.initState();
    _patient = widget.initialPatient;
  }

  @override
  void dispose() {
    _patientSearch.dispose();
    _complaint.dispose();
    _notes.dispose();
    _examination.dispose();
    _diagnosis.dispose();
    _plan.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final patients = store.patients(search: _patientSearch.text, limit: 10);

    return AlertDialog(
      title: const Text('زيارة سريرية جديدة'),
      content: SizedBox(
        width: dialogWidth(context, max: 600),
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
                  trailing: IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() => _patient = null),
                  ),
                )
              else ...[
                SmartTextField(
                  controller: _patientSearch,
                  label: 'بحث عن مريض',
                  onChanged: (_) => setState(() {}),
                ),
                if (_patientSearch.text.isNotEmpty)
                  ...patients.map((p) => ListTile(
                        dense: true,
                        title: Text(p.name),
                        subtitle: Text(p.phone),
                        onTap: () => setState(() {
                          _patient = p;
                          _patientSearch.clear();
                        }),
                      )),
              ],
              const SizedBox(height: 12),
              SmartTextField(controller: _complaint, label: 'سبب المراجعة', required: true),
              const SizedBox(height: 8),
              SmartTextField(controller: _notes, label: 'ملاحظات الفحص', maxLines: 3),
              const SizedBox(height: 8),
              SmartTextField(controller: _examination, label: 'الفحص السريري', maxLines: 2),
              const SizedBox(height: 8),
              SmartTextField(controller: _diagnosis, label: 'التشخيص', maxLines: 2),
              const SizedBox(height: 8),
              SmartTextField(controller: _plan, label: 'الخطة العلاجية', maxLines: 2),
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
                    store.addEncounter(
                      patientId: _patient!.id,
                      complaint: _complaint.text.trim(),
                      notes: _notes.text.trim(),
                      examination: _examination.text.trim(),
                      diagnosis: _diagnosis.text.trim(),
                      plan: _plan.text.trim(),
                    );
                    Navigator.pop(context, true);
                  } catch (e) {
                    setState(() => _error = describeError(e));
                  }
                },
          child: const Text('حفظ الزيارة'),
        ),
      ],
    );
  }
}

class EncounterDetailDialog extends StatefulWidget {
  const EncounterDetailDialog({super.key, required this.encounterId});

  final String encounterId;

  @override
  State<EncounterDetailDialog> createState() => _EncounterDetailDialogState();
}

class _EncounterDetailDialogState extends State<EncounterDetailDialog> {
  bool _editing = false;
  final _complaint = TextEditingController();
  final _notes = TextEditingController();
  final _examination = TextEditingController();
  final _diagnosis = TextEditingController();
  final _plan = TextEditingController();
  bool _loaded = false;

  @override
  void dispose() {
    _complaint.dispose();
    _notes.dispose();
    _examination.dispose();
    _diagnosis.dispose();
    _plan.dispose();
    super.dispose();
  }

  void _loadFields(Encounter e) {
    if (_loaded) return;
    _loaded = true;
    _complaint.text = e.complaint;
    _notes.text = e.notes;
    _examination.text = e.examination;
    _diagnosis.text = e.diagnosis;
    _plan.text = e.plan;
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final e = store.encounterById(widget.encounterId);
    if (e == null) return const SizedBox.shrink();
    _loadFields(e);
    final canEdit = !e.isSigned && store.can('encounters', 'edit');
    final canSign = !e.isSigned && store.can('encounters', 'sign');

    return AlertDialog(
      title: Text('زيارة ${e.patientName}'),
      content: SizedBox(
        width: dialogWidth(context, max: 620),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                children: [
                  Text(DateFmt.smart(e.visitAt)),
                  Text(e.doctorName),
                  e.isSigned
                      ? const StatusChip('موقعة', tone: StatusTone.success, compact: true)
                      : const StatusChip('مسودة', tone: StatusTone.pending, compact: true),
                ],
              ),
              const Divider(height: 24),
              if (_editing) ...[
                SmartTextField(controller: _complaint, label: 'سبب المراجعة'),
                const SizedBox(height: 8),
                SmartTextField(controller: _notes, label: 'ملاحظات', maxLines: 4),
                const SizedBox(height: 8),
                SmartTextField(controller: _examination, label: 'الفحص السريري', maxLines: 3),
                const SizedBox(height: 8),
                SmartTextField(controller: _diagnosis, label: 'التشخيص', maxLines: 2),
                const SizedBox(height: 8),
                SmartTextField(controller: _plan, label: 'الخطة العلاجية', maxLines: 2),
              ] else ...[
                _field('سبب المراجعة', e.complaint),
                _field('ملاحظات الفحص', e.isSigned ? store.effectiveNotes(e.id) : e.notes),
                _field('الفحص السريري', e.examination),
                _field('التشخيص', e.isSigned ? store.effectiveDiagnosis(e.id) : e.diagnosis),
                _field('الخطة العلاجية', e.plan),
              ],
              if (e.isSigned) ...[
                const Divider(height: 24),
                Text('التصحيحات الموثقة', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 8),
                ...store.amendmentsFor(e.id).map((a) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text('${a['reason']} — ${a['new_notes']} — التشخيص: ${a['new_diagnosis']}', style: Theme.of(context).textTheme.bodyMedium),
                    )),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (_editing) ...[
          TextButton(onPressed: () => setState(() => _editing = false), child: const Text('إلغاء التعديل')),
          FilledButton(
            onPressed: () {
              try {
                store.updateEncounter(e.id, {
                  'complaint': _complaint.text.trim(),
                  'notes': _notes.text.trim(),
                  'examination': _examination.text.trim(),
                  'diagnosis': _diagnosis.text.trim(),
                  'plan': _plan.text.trim(),
                });
                setState(() => _editing = false);
                showSnack(context, 'تم حفظ التعديل');
              } catch (err) {
                showSnack(context, describeError(err), error: true);
              }
            },
            child: const Text('حفظ'),
          ),
        ] else ...[
          IconButton(
            icon: const Icon(Icons.folder_open_outlined),
            tooltip: 'فتح ملف المريض الشامل',
            onPressed: () {
              Navigator.pop(context);
              AppScope.read(context).setActivePatient(e.patientId);
              Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => PatientWorkspace(patientId: e.patientId)),
              );
            },
          ),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('إغلاق')),
          if (canEdit)
            OutlinedButton(
              onPressed: () => setState(() => _editing = true),
              child: const Text('تعديل'),
            ),
          if (canSign)
            FilledButton(
              onPressed: () async {
                final ok = await confirmAction(
                  context,
                  title: 'توقيع الزيارة',
                  message: 'التوقيع يعتمد الزيارة سريرياً ويمنع التعديل المباشر بعدها.',
                  confirmLabel: 'توقيع واعتماد',
                );
                if (!ok || !context.mounted) return;
                try {
                  store.signEncounter(e.id);
                  showSnack(context, 'تم توقيع الزيارة');
                  setState(() {});
                } catch (err) {
                  showSnack(context, describeError(err), error: true);
                }
              },
              child: const Text('توقيع'),
            ),
          if (e.isSigned && store.can('encounters', 'edit'))
            OutlinedButton(
              onPressed: () async {
                final correction = await askClinicalCorrection(
                  context,
                  initialNotes: store.effectiveNotes(e.id),
                  initialDiagnosis: store.effectiveDiagnosis(e.id),
                );
                if (correction == null || !context.mounted) return;
                try {
                  store.amendEncounter(e.id, correction.reason, correction.notes, revisedDiagnosis: correction.diagnosis);
                  showSnack(context, 'تم تسجيل التصحيح');
                  setState(() {});
                } catch (err) {
                  showSnack(context, describeError(err), error: true);
                }
              },
              child: const Text('تصحيح'),
            ),
        ],
      ],
    );
  }

  Widget _field(String label, String value) {
    if (value.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 4),
          Text(value, style: Theme.of(context).textTheme.bodyMedium),
        ],
      ),
    );
  }
}
