import 'package:flutter/material.dart';

import '../app.dart';
import '../domain/models.dart';
import '../domain/rules.dart';
import '../storage/clinic_store.dart';
import '../ui/widgets.dart';
import '../ui/adaptive.dart';
import '../ui/printable_documents.dart';

class PrescriptionsPage extends StatefulWidget {
  const PrescriptionsPage({super.key, this.patient, this.embedded = false});

  final Patient? patient;
  final bool embedded;

  @override
  State<PrescriptionsPage> createState() => _PrescriptionsPageState();
}

class _PrescriptionsPageState extends State<PrescriptionsPage> {
  final _search = TextEditingController();
  String _filter = '';
  int _tab = 0;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final pId = widget.patient?.id;
    final all = store.prescriptions(limit: 200);
    final baseRows = pId != null
        ? all.where((r) => r['patient_id'] == pId).toList()
        : all;
    final rows = _filter.isEmpty
        ? baseRows
        : baseRows.where((r) => (r['patient_name'] as String? ?? '').contains(_filter)).toList();

    final allReferrals = store.referrals();
    final baseReferrals = pId != null
        ? allReferrals.where((r) => r.patientId == pId).toList()
        : allReferrals;
    final referralRows = _filter.isEmpty
        ? baseReferrals
        : baseReferrals.where((r) => r.patientName.contains(_filter) || r.destination.contains(_filter)).toList();

    return ListView(
      padding: widget.embedded ? const EdgeInsets.symmetric(horizontal: 4, vertical: 8) : const EdgeInsets.all(24),
      children: [
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 0, icon: Icon(Icons.medication_outlined), label: Text('الوصفات الطبية')),
            ButtonSegment(value: 1, icon: Icon(Icons.assignment_outlined), label: Text('الإحالات والتقارير الطبية')),
          ],
          selected: {_tab},
          onSelectionChanged: (s) => setState(() => _tab = s.first),
        ),
        const SizedBox(height: 20),
        if (_tab == 0) ...[
          Row(
            children: [
              Expanded(child: Text('الوصفات الطبية', style: Theme.of(context).textTheme.titleLarge)),
              if (store.can('prescriptions', 'create'))
                FilledButton.icon(
                  onPressed: () => _create(context),
                  icon: const Icon(Icons.add),
                  label: const Text('وصفة جديدة'),
                ),
            ],
          ),
          if (!widget.embedded) ...[
            const SizedBox(height: 16),
            SizedBox(
              width: fieldWidth(context, 320),
              child: SmartTextField(
                controller: _search,
                label: 'بحث باسم المريض',
                onChanged: (v) => setState(() => _filter = v.trim()),
              ),
            ),
          ],
          const SizedBox(height: 16),
          SectionCard(
            title: 'سجل الوصفات',
            subtitle: '${rows.length} وصفة',
            child: rows.isEmpty
                ? const EmptyState(message: 'لا وصفات مسجلة', icon: Icons.medication_outlined)
                : DataGrid<Map<String, Object?>>(
                    rows: rows,
                    pageSize: 15,
                    columns: [
                      GridColumn(
                        label: 'التاريخ',
                        flex: 2,
                        cell: (_, r) => LtrText(DateFmt.date(DateTime.tryParse(r['issued_at'] as String? ?? '') ?? DateTime.now())),
                      ),
                      GridColumn(label: 'المريض', flex: 3, cell: (_, r) => Text(r['patient_name'] as String? ?? '')),
                      GridColumn(label: 'الطبيب', flex: 2, cell: (_, r) => Text(r['doctor_name'] as String? ?? '')),
                      GridColumn(
                        label: 'الحالة',
                        flex: 2,
                        cell: (_, r) => r['status'] == 'signed'
                            ? const StatusChip('معتمدة', tone: StatusTone.success, compact: true)
                            : const StatusChip('مسودة', tone: StatusTone.pending, compact: true),
                      ),
                      GridColumn(
                        label: '',
                        flex: 3,
                        cell: (ctx, r) => Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.print_outlined, size: 18),
                              tooltip: 'طباعة الوصفة',
                              onPressed: () {
                                final items = store.prescriptionItems(r['id'] as String);
                                final p = store.patientById(r['patient_id'] as String? ?? '');
                                showPrintablePrescriptionDialog(ctx, store: store, prescription: r, items: items, patient: p);
                              },
                            ),
                            IconButton(
                              icon: const Icon(Icons.visibility_outlined, size: 18),
                              tooltip: 'عرض الأدوية',
                              onPressed: () => _viewItems(ctx, store, r),
                            ),
                            if (r['status'] == 'draft' && store.can('prescriptions', 'sign'))
                              IconButton(
                                icon: const Icon(Icons.check_circle_outline, size: 18),
                                tooltip: 'اعتماد',
                                onPressed: () => _sign(ctx, store, r['id'] as String),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
        ] else ...[
          Row(
            children: [
              Expanded(child: Text('الإحالات والتقارير الطبية', style: Theme.of(context).textTheme.titleLarge)),
              if (store.can('prescriptions', 'create') || store.can('encounters', 'create'))
                FilledButton.icon(
                  onPressed: () => _createReferral(context),
                  icon: const Icon(Icons.add),
                  label: const Text('إحالة جديدة'),
                ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: fieldWidth(context, 320),
            child: SmartTextField(
              controller: _search,
              label: 'بحث باسم المريض أو جهة الإحالة',
              onChanged: (v) => setState(() => _filter = v.trim()),
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            title: 'سجل الإحالات والتقارير',
            subtitle: '${referralRows.length} إحالة',
            child: referralRows.isEmpty
                ? const EmptyState(message: 'لا إحالات مسجلة', icon: Icons.assignment_outlined)
                : DataGrid<ClinicalReferral>(
                    rows: referralRows,
                    pageSize: 15,
                    columns: [
                      GridColumn(
                        label: 'التاريخ',
                        flex: 2,
                        cell: (_, r) => LtrText(DateFmt.date(r.createdAt)),
                      ),
                      GridColumn(label: 'المريض', flex: 3, cell: (_, r) => Text(r.patientName)),
                      GridColumn(label: 'الطبيب', flex: 2, cell: (_, r) => Text(r.doctorName)),
                      GridColumn(label: 'جهة الإحالة', flex: 3, cell: (_, r) => Text(r.destination)),
                      GridColumn(label: 'التخصص', flex: 2, cell: (_, r) => Text(r.specialty.isEmpty ? '—' : r.specialty)),
                      GridColumn(
                        label: 'الحالة',
                        flex: 2,
                        cell: (_, r) => r.status == 'signed'
                            ? const StatusChip('معتمدة', tone: StatusTone.success, compact: true)
                            : const StatusChip('مسودة', tone: StatusTone.pending, compact: true),
                      ),
                      GridColumn(
                        label: '',
                        flex: 3,
                        cell: (ctx, r) => Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.print_outlined, size: 18),
                              tooltip: 'طباعة الإحالة',
                              onPressed: () {
                                final p = store.patientById(r.patientId);
                                showPrintableReferralDialog(ctx, store: store, referral: r, patient: p);
                              },
                            ),
                            IconButton(
                              icon: const Icon(Icons.visibility_outlined, size: 18),
                              tooltip: 'عرض تفاصيل الإحالة',
                              onPressed: () => _viewReferral(ctx, r),
                            ),
                            if (r.status == 'draft' && (store.can('prescriptions', 'sign') || store.can('encounters', 'sign')))
                              IconButton(
                                icon: const Icon(Icons.check_circle_outline, size: 18),
                                tooltip: 'اعتماد وتوقيع',
                                onPressed: () => _signReferral(ctx, store, r.id),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ],
    );
  }

  Future<void> _createReferral(BuildContext context) async {
    final activePatient = widget.patient ?? AppScope.of(context).activePatient;
    final created = await showDialog<bool>(
      context: context,
      builder: (_) => ReferralFormDialog(initialPatient: activePatient),
    );
    if (created == true && mounted) setState(() {});
  }

  Future<void> _signReferral(BuildContext context, ClinicStore store, String id) async {
    final ok = await confirmAction(
      context,
      title: 'اعتماد الإحالة الطبية',
      message: 'التوقيع يعتمد الإحالة رسمياً ويقفلها بصفتها وثيقة طبية موقعة.',
      confirmLabel: 'اعتماد وتوقيع',
    );
    if (!ok || !context.mounted) return;
    try {
      store.signReferral(id);
      showSnack(context, 'تم توقيع الإحالة');
      setState(() {});
    } catch (e) {
      showSnack(context, describeError(e), error: true);
    }
  }

  Future<void> _viewReferral(BuildContext context, ClinicalReferral ref) async {
    final store = AppScope.of(context).store;
    await showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('تقرير إحالة طبية — ${ref.patientName}'),
        content: SizedBox(
          width: dialogWidth(context, max: 520),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                children: [
                  Text('الطبيب: ${ref.doctorName}'),
                  Text('التاريخ: ${DateFmt.date(ref.createdAt)}'),
                  StatusChip(ref.status == 'signed' ? 'معتمدة' : 'مسودة', tone: ref.status == 'signed' ? StatusTone.success : StatusTone.pending, compact: true),
                ],
              ),
              const Divider(height: 24),
              const Text('الجهة المحال إليها:', style: TextStyle(fontWeight: FontWeight.w600)),
              Text(ref.destination.isEmpty ? '—' : ref.destination),
              const SizedBox(height: 8),
              const Text('التخصص المطلوب:', style: TextStyle(fontWeight: FontWeight.w600)),
              Text(ref.specialty.isEmpty ? '—' : ref.specialty),
              const SizedBox(height: 8),
              const Text('سبب الإحالة / التشخيص:', style: TextStyle(fontWeight: FontWeight.w600)),
              Text(ref.reason),
              if (ref.notes.isNotEmpty) ...[
                const SizedBox(height: 8),
                const Text('ملاحظات وتوصيات:', style: TextStyle(fontWeight: FontWeight.w600)),
                Text(ref.notes),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('إغلاق')),
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(context);
              final p = store.patientById(ref.patientId);
              showPrintableReferralDialog(context, store: store, referral: ref, patient: p);
            },
            icon: const Icon(Icons.print, size: 16),
            label: const Text('طباعة تقرير الإحالة'),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
          ),
        ],
      ),
    );
  }

  Future<void> _create(BuildContext context) async {
    final activePatient = widget.patient ?? AppScope.of(context).activePatient;
    final created = await showDialog<bool>(
      context: context,
      builder: (_) => PrescriptionFormDialog(initialPatient: activePatient),
    );
    if (created == true && mounted) setState(() {});
  }

  Future<void> _viewItems(BuildContext context, ClinicStore store, Map<String, Object?> rx) async {
    final items = store.prescriptionItems(rx['id'] as String);
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('أدوية وصفة ${rx['patient_name']}'),
        content: SizedBox(
          width: dialogWidth(context, max: 560),
          child: items.isEmpty
              ? const Text('لا أدوية')
              : SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: items
                        .map((i) => ListTile(
                              dense: true,
                              title: Text('${i['medication']} ${i['strength'] ?? ''}'),
                              subtitle: Text([
                                if ((i['dose'] as String? ?? '').isNotEmpty) 'الجرعة: ${i['dose']}',
                                if ((i['route'] as String? ?? '').isNotEmpty) 'الطريق: ${i['route']}',
                                if ((i['frequency'] as String? ?? '').isNotEmpty) 'التكرار: ${i['frequency']}',
                                if ((i['duration'] as String? ?? '').isNotEmpty) 'المدة: ${i['duration']}',
                                if ((i['instructions'] as String? ?? '').isNotEmpty) '${i['instructions']}',
                              ].join(' · ')),
                            ))
                        .toList(),
                  ),
                ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('إغلاق')),
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(context);
              final p = store.patientById(rx['patient_id'] as String? ?? '');
              showPrintablePrescriptionDialog(context, store: store, prescription: rx, items: items, patient: p);
            },
            icon: const Icon(Icons.print, size: 16),
            label: const Text('طباعة الوصفة'),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
          ),
        ],
      ),
    );
  }

  Future<void> _sign(BuildContext context, ClinicStore store, String id) async {
    final ok = await confirmAction(
      context,
      title: 'اعتماد الوصفة',
      message: 'الاعتماد يثبت الوصفة ويمنع تعديلها. تأكد من مراجعة الأدوية والجرعات.',
      confirmLabel: 'اعتماد',
    );
    if (!ok || !context.mounted) return;
    try {
      store.signPrescription(id);
      showSnack(context, 'تم اعتماد الوصفة');
      setState(() {});
    } catch (e) {
      showSnack(context, describeError(e), error: true);
    }
  }
}

class PrescriptionFormDialog extends StatefulWidget {
  const PrescriptionFormDialog({super.key, this.initialPatient});

  final Patient? initialPatient;

  @override
  State<PrescriptionFormDialog> createState() => _PrescriptionFormDialogState();
}

class _PrescriptionFormDialogState extends State<PrescriptionFormDialog> {
  final _patientSearch = TextEditingController();
  final _notes = TextEditingController();
  Patient? _patient;
  String? _error;
  final _items = <_MedItem>[_MedItem()];

  @override
  void initState() {
    super.initState();
    _patient = widget.initialPatient;
    if (_patient != null) {
      _patientSearch.text = _patient!.name;
    }
  }

  @override
  void dispose() {
    _patientSearch.dispose();
    _notes.dispose();
    for (final i in _items) {
      i.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final patients = store.patients(search: _patientSearch.text, limit: 10);

    return AlertDialog(
      title: const Text('وصفة طبية جديدة'),
      content: SizedBox(
        width: dialogWidth(context, max: 640),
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
              Text('الأدوية', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              ..._items.asMap().entries.map((entry) => _itemRow(entry.key, entry.value)),
              TextButton.icon(
                onPressed: () => setState(() => _items.add(_MedItem())),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('إضافة دواء'),
              ),
              const SizedBox(height: 8),
              SmartTextField(controller: _notes, label: 'ملاحظات عامة', maxLines: 2),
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
                    store.addPrescription(
                      patientId: _patient!.id,
                      notes: _notes.text.trim(),
                      items: _items
                          .where((i) => i.medication.text.trim().isNotEmpty)
                          .map((i) => {
                                'medication': i.medication.text.trim(),
                                'strength': i.strength.text.trim(),
                                'dose': i.dose.text.trim(),
                                'route': i.route.text.trim(),
                                'frequency': i.frequency.text.trim(),
                                'duration': i.duration.text.trim(),
                                'instructions': i.instructions.text.trim(),
                              })
                          .toList(),
                    );
                    Navigator.pop(context, true);
                  } catch (e) {
                    setState(() => _error = describeError(e));
                  }
                },
          child: const Text('حفظ الوصفة'),
        ),
      ],
    );
  }

  Widget _itemRow(int index, _MedItem item) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(flex: 3, child: SmartTextField(controller: item.medication, label: 'الدواء', required: true)),
              const SizedBox(width: 8),
              Expanded(flex: 2, child: SmartTextField(controller: item.strength, label: 'التركيز')),
              const SizedBox(width: 8),
              Expanded(flex: 2, child: SmartTextField(controller: item.dose, label: 'الجرعة')),
              if (_items.length > 1)
                IconButton(
                  icon: const Icon(Icons.remove_circle_outline, size: 20),
                  onPressed: () => setState(() {
                    _items.removeAt(index).dispose();
                  }),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(child: SmartTextField(controller: item.route, label: 'طريقة الإعطاء')),
              const SizedBox(width: 8),
              Expanded(child: SmartTextField(controller: item.frequency, label: 'التكرار')),
              const SizedBox(width: 8),
              Expanded(child: SmartTextField(controller: item.duration, label: 'المدة')),
              const SizedBox(width: 8),
              Expanded(flex: 2, child: SmartTextField(controller: item.instructions, label: 'تعليمات')),
            ],
          ),
        ],
      ),
    );
  }
}

class _MedItem {
  final medication = TextEditingController();
  final strength = TextEditingController();
  final dose = TextEditingController();
  final route = TextEditingController();
  final frequency = TextEditingController();
  final duration = TextEditingController();
  final instructions = TextEditingController();

  void dispose() {
    medication.dispose();
    strength.dispose();
    dose.dispose();
    route.dispose();
    frequency.dispose();
    duration.dispose();
    instructions.dispose();
  }
}

class ReferralFormDialog extends StatefulWidget {
  const ReferralFormDialog({super.key, this.initialPatient});

  final Patient? initialPatient;

  @override
  State<ReferralFormDialog> createState() => _ReferralFormDialogState();
}

class _ReferralFormDialogState extends State<ReferralFormDialog> {
  final _search = TextEditingController();
  final _destination = TextEditingController();
  final _specialty = TextEditingController();
  final _reason = TextEditingController();
  final _notes = TextEditingController();
  Patient? _patient;
  String? _error;

  @override
  void initState() {
    super.initState();
    _patient = widget.initialPatient;
    if (_patient != null) {
      _search.text = _patient!.name;
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _destination.dispose();
    _specialty.dispose();
    _reason.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final patients = store.patients(search: _search.text, limit: 10);

    return AlertDialog(
      title: const Text('إحالة طبية جديدة'),
      content: SizedBox(
        width: dialogWidth(context, max: 520),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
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
                  controller: _search,
                  label: 'بحث عن مريض',
                  onChanged: (_) => setState(() {}),
                ),
                if (_search.text.isNotEmpty)
                  ...patients.map((p) => ListTile(
                        dense: true,
                        title: Text(p.name),
                        subtitle: Text(p.phone),
                        onTap: () => setState(() {
                          _patient = p;
                          _search.clear();
                        }),
                      )),
              ],
              const SizedBox(height: 12),
              SmartTextField(controller: _destination, label: 'الجهة المحال إليها (مستشفى / مركز)', required: true),
              const SizedBox(height: 12),
              SmartTextField(controller: _specialty, label: 'التخصص الطبي المطلوب'),
              const SizedBox(height: 12),
              SmartTextField(controller: _reason, label: 'سبب الإحالة والتشخيص', required: true, maxLines: 2),
              const SizedBox(height: 12),
              SmartTextField(controller: _notes, label: 'ملاحظات وتوصيات إضافية', maxLines: 2),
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
                    store.addReferral(
                      patientId: _patient!.id,
                      destination: _destination.text.trim(),
                      specialty: _specialty.text.trim(),
                      reason: _reason.text.trim(),
                      notes: _notes.text.trim(),
                    );
                    Navigator.pop(context, true);
                  } catch (e) {
                    setState(() => _error = describeError(e));
                  }
                },
          child: const Text('إنشاء الإحالة'),
        ),
      ],
    );
  }
}