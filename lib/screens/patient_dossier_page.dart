import 'dart:io';
import 'dart:typed_data';
import '../clinical/dicom_parser.dart';
import 'dicom_viewer_page.dart';
import 'forms_page.dart';
import 'package:flutter/material.dart';

import '../app.dart';
import '../domain/models.dart';
import '../domain/rules.dart';
import '../storage/clinic_store.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'encounters_page.dart';
import 'patients_page.dart';

/// Patient dossier: a fixed identity header with priority alerts, then tabs that
/// only exist when the role may read them (docs/07 §4-ج).
class PatientDossierPage extends StatefulWidget {
  const PatientDossierPage({super.key, required this.patientId});

  final String patientId;

  @override
  State<PatientDossierPage> createState() => _PatientDossierPageState();
}

class _PatientDossierPageState extends State<PatientDossierPage> with SingleTickerProviderStateMixin {
  TabController? _tabs;
  int _tab = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final labels = _tabsFor(AppScope.of(context).store);
    if (_tabs == null || _tabs!.length != labels.length) {
      _tabs?.removeListener(_onTab);
      _tabs?.dispose();
      _tab = _tab.clamp(0, labels.length - 1);
      _tabs = TabController(length: labels.length, initialIndex: _tab, vsync: this)..addListener(_onTab);
    }
  }

  void _onTab() {
    if (_tabs != null && _tab != _tabs!.index) setState(() => _tab = _tabs!.index);
  }

  @override
  void dispose() {
    _tabs?.removeListener(_onTab);
    _tabs?.dispose();
    super.dispose();
  }

  Future<void> _edit(Patient p) async {
    await showDialog<Patient>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PatientFormDialog(existing: p),
    );
    if (mounted) setState(() {});
  }

  Future<void> _toggleArchive(Patient p) async {
    final ok = await confirmAction(
      context,
      title: p.active ? 'أرشفة الملف' : 'استعادة الملف',
      message: p.active
          ? 'الأرشفة تخفي الملف من القوائم النشطة ولا تحذف أي سجل طبي أو مالي. يبقى السجل قابلاً للاستعادة والتدقيق.'
          : 'استعادة الملف تعيده إلى القوائم النشطة.',
      confirmLabel: p.active ? 'أرشفة' : 'استعادة',
      destructive: p.active,
    );
    if (!ok || !mounted) return;
    try {
      AppScope.read(context).store.setPatientActive(p.id, !p.active);
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) showSnack(context, describeError(error), error: true);
    }
  }

  Future<void> _newEncounter(Patient p) async {
    final created = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => EncounterFormDialog(initialPatient: p),
    );
    if (created == true && mounted) _goToTab('الزيارات');
  }

  void _goToTab(String label) {
    final i = _indexOf(label);
    setState(() => _tab = i);
    _tabs?.index = i;
  }

  List<String> _tabsFor(ClinicStore store) => [
        'الملخص',
        if (store.can('encounters', 'view')) 'التاريخ الطبي',
        if (store.can('encounters', 'view')) 'الزيارات',
        if (store.can('encounters', 'view')) 'النماذج الطبية',
        if (store.can('patients', 'view')) 'المرفقات والأشعة',
        if (store.can('appointments', 'view')) 'المواعيد',
        if (store.can('billing', 'view')) 'المالية',
      ];

  int _indexOf(String label) {
    final tabs = _tabsFor(AppScope.read(context).store);
    final i = tabs.indexOf(label);
    return i < 0 ? 0 : i;
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final p = store.patientById(widget.patientId);
    if (p == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('ملف المريض')),
        body: const ErrorView(title: 'الملف غير موجود', message: 'ربما أُرشف أو حُذف من جهاز آخر؛ حدّث القائمة.'),
      );
    }
    final tabs = _tabsFor(store);
    final t = context.tokens;
    return Scaffold(
      appBar: AppBar(
        title: Text(p.name),
        actions: [
          if (store.can('encounters', 'create'))
            TextButton.icon(onPressed: () => _newEncounter(p), icon: const Icon(Icons.note_add_outlined), label: const Text('زيارة')),
          if (store.can('patients', 'edit')) ...[
            TextButton.icon(onPressed: () => _edit(p), icon: const Icon(Icons.edit_outlined), label: const Text('تعديل')),
            TextButton.icon(
              onPressed: () => _toggleArchive(p),
              icon: Icon(p.active ? Icons.archive_outlined : Icons.unarchive_outlined),
              label: Text(p.active ? 'أرشفة' : 'استعادة'),
            ),
          ],
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: t.card,
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(radius: 22, backgroundColor: t.primary, child: Text(p.initial, style: const TextStyle(color: Colors.white, fontSize: 18))),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(p.name, style: Theme.of(context).textTheme.titleLarge),
                          const SizedBox(height: 2),
                          LtrText('${p.mrn} · ${p.sexLabel} · ${p.age == null ? 'عمر غير محدد' : '${p.age} سنة (${p.ageGroup})'}'),
                        ],
                      ),
                    ),
                    StatusChip(p.active ? 'نشط' : 'مؤرشف', tone: p.active ? StatusTone.success : StatusTone.neutral),
                  ],
                ),
                if (store.seesClinical && p.allergies.trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: t.warningSoft, borderRadius: BorderRadius.circular(10)),
                    child: Row(
                      children: [
                        Icon(Icons.warning_amber_rounded, color: t.warning),
                        const SizedBox(width: 8),
                        Expanded(child: Text('تنبيه حساسية: ${p.allergies}', style: TextStyle(color: t.warning, fontWeight: FontWeight.w600))),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            controller: _tabs,
            tabs: tabs.map((label) => Tab(text: label)).toList(),
          ),
          Expanded(
            child: ColoredBox(
              color: t.canvas,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                children: [_tabBody(store, p, tabs[_tab.clamp(0, tabs.length - 1)])],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tabBody(ClinicStore store, Patient p, String tab) => switch (tab) {
        'التاريخ الطبي' => _HistoryTab(patient: p),
        'الزيارات' => _EncountersTab(patient: p),
        'النماذج الطبية' => PatientFormsTab(patientId: p.id, patientName: p.name),
        'المرفقات والأشعة' => _AttachmentsTab(patient: p),
        'المواعيد' => _AppointmentsTab(patient: p),
        'المالية' => _FinanceTab(patient: p),
        _ => _SummaryTab(patient: p),
      };
}

class _SummaryTab extends StatelessWidget {
  const _SummaryTab({required this.patient});

  final Patient patient;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final p = patient;
    Widget row(String label, String value, {bool ltr = false}) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 150, child: Text(label, style: TextStyle(color: context.tokens.inkMuted))),
              Expanded(child: ltr ? LtrText(value.isEmpty ? '—' : value) : Text(value.isEmpty ? '—' : value)),
            ],
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionCard(
          title: 'بيانات الاتصال',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (p.latinName.isNotEmpty) row('الاسم اللاتيني', p.latinName, ltr: true),
              if (p.alias.isNotEmpty) row('الاسم المستعار / الشهرة', p.alias),
              row('الهاتف', p.phone, ltr: true),
              row('البريد الإلكتروني', p.email, ltr: true),
              row('العنوان', p.address),
              row('الرقم الوطني', p.nationalId, ltr: true),
              row('المهنة', p.occupation),
              row('جهة الطوارئ', p.emergencyName),
              row('هاتف الطوارئ', p.emergencyPhone, ltr: true),
              row('تاريخ الميلاد', p.birth, ltr: true),
              row('أُنشئ في', DateFmt.date(p.createdAt), ltr: true),
              row('آخر تحديث', DateFmt.date(p.updatedAt), ltr: true),
            ],
          ),
        ),
        if (store.seesClinical) ...[
          const SizedBox(height: 16),
          SectionCard(
            title: 'الملخص السريري',
            subtitle: 'نطاق سريري — لا يظهر لأدوار الاستقبال والمحاسبة',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                row('فصيلة الدم', p.bloodType, ltr: true),
                row('الحساسية', p.allergies),
                row('التاريخ المرضي', p.history),
              ],
            ),
          ),
        ],
        if (p.notes.trim().isNotEmpty) ...[
          const SizedBox(height: 16),
          SectionCard(title: 'ملاحظات إدارية', child: Text(p.notes)),
        ],
      ],
    );
  }
}

class _HistoryTab extends StatefulWidget {
  const _HistoryTab({required this.patient});

  final Patient patient;

  @override
  State<_HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends State<_HistoryTab> {
  final _risk = TextEditingController();
  final _surgical = TextEditingController();
  final _family = TextEditingController();
  final _social = TextEditingController();
  bool _loaded = false;

  @override
  void dispose() {
    for (final c in [_risk, _surgical, _family, _social]) {
      c.dispose();
    }
    super.dispose();
  }

  void _load(ClinicStore store) {
    if (_loaded) return;
    final h = store.historyFor(widget.patient.id);
    _risk.text = (h['risk_note'] ?? '') as String;
    _surgical.text = (h['surgical_history'] ?? '') as String;
    _family.text = (h['family_history'] ?? '') as String;
    _social.text = (h['social_history'] ?? '') as String;
    _loaded = true;
  }

  Future<void> _add(String kind) async {
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AddHistoryDialog(patientId: widget.patient.id, kind: kind),
    );
    if (ok == true && mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    _load(store);
    final canEdit = store.can('encounters', 'edit');
    final allergies = store.allergiesFor(widget.patient.id);
    final conditions = store.conditionsFor(widget.patient.id);
    final medications = store.medicationsFor(widget.patient.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionCard(
          title: 'الحساسية',
          actions: [if (canEdit) TextButton.icon(onPressed: () => _add('allergy'), icon: const Icon(Icons.add), label: const Text('إضافة'))],
          child: allergies.isEmpty
              ? const EmptyState(message: 'لا حساسية مسجلة', icon: Icons.health_and_safety_outlined)
              : Column(
                  children: allergies
                      .map((r) => ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.warning_amber_rounded, color: Color(0xFFB42318)),
                            title: Text('${r['substance']}'),
                            subtitle: Text([
                              if ('${r['reaction']}'.isNotEmpty) 'التفاعل: ${r['reaction']}',
                              if ('${r['source_date']}'.isNotEmpty) 'التاريخ: ${r['source_date']}',
                            ].join(' · ')),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                StatusChip(
                                  switch ('${r['status']}') {
                                    'confirmed' => 'مؤكد',
                                    'suspected' => 'مشتبه',
                                    'refuted' => 'منفي',
                                    _ => '${r['status']}'
                                  },
                                  tone: '${r['status']}' == 'refuted' ? StatusTone.neutral : StatusTone.warning,
                                  compact: true,
                                ),
                                if (canEdit)
                                  IconButton(
                                    tooltip: 'إيقاف التسجيل',
                                    icon: const Icon(Icons.delete_outline, size: 20),
                                    onPressed: () async {
                                      final ok = await confirmAction(
                                        context,
                                        title: 'إيقاف تسجيل الحساسية',
                                        message: 'يُؤرشف التسجيل ولا يُمحى من سجل التدقيق.',
                                        confirmLabel: 'إيقاف',
                                        destructive: true,
                                      );
                                      if (!ok || !mounted) return;
                                      store.removeAllergy('${r['id']}');
                                      setState(() {});
                                    },
                                  ),
                              ],
                            ),
                          ))
                      .toList(),
                ),
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: 'الأمراض المزمنة',
          actions: [if (canEdit) TextButton.icon(onPressed: () => _add('condition'), icon: const Icon(Icons.add), label: const Text('إضافة'))],
          child: conditions.isEmpty
              ? const EmptyState(message: 'لا أمراض مزمنة مسجلة', icon: Icons.monitor_heart_outlined)
              : Column(
                  children: conditions
                      .map((r) => ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text('${r['name']}'),
                            subtitle: Text([
                              if ('${r['notes']}'.isNotEmpty) '${r['notes']}',
                              if ('${r['source_date']}'.isNotEmpty) 'المصدر: ${r['source_date']}',
                            ].join(' · ')),
                            trailing: StatusChip(
                              switch ('${r['status']}') {
                                'active' => 'نشط',
                                'resolved' => 'متعافٍ',
                                'unknown' => 'غير معروف',
                                _ => '${r['status']}'
                              },
                              tone: '${r['status']}' == 'active' ? StatusTone.warning : StatusTone.neutral,
                            ),
                          ))
                      .toList(),
                ),
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: 'الأدوية الحالية',
          actions: [if (canEdit) TextButton.icon(onPressed: () => _add('medication'), icon: const Icon(Icons.add), label: const Text('إضافة'))],
          child: medications.isEmpty
              ? const EmptyState(message: 'لا أدوية مسجلة', icon: Icons.medication_outlined)
              : Column(
                  children: medications
                      .map((r) => ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text('${r['drug']}'),
                            subtitle: Text('${r['dose']} ${r['frequency']}'.trim()),
                            trailing: canEdit && '${r['active']}' == '1'
                                ? IconButton(
                                    tooltip: 'إيقاف الدواء',
                                    icon: const Icon(Icons.stop_circle_outlined, size: 20),
                                    onPressed: () {
                                      store.stopMedication('${r['id']}');
                                      setState(() {});
                                    },
                                  )
                                : null,
                          ))
                      .toList(),
                ),
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: 'التاريخ المرضي المفصّل',
          subtitle: canEdit ? 'يحفظ بإصدار متزايد مع اسم المسجّل ووقته' : 'للقراءة فقط — يتطلب صلاحية تعديل طبية',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SmartTextField(label: 'تنبيهات ومخاطر', controller: _risk, kind: FieldKind.multiline, enabled: canEdit),
              const SizedBox(height: 12),
              SmartTextField(label: 'العمليات السابقة', controller: _surgical, kind: FieldKind.multiline, enabled: canEdit),
              const SizedBox(height: 12),
              SmartTextField(label: 'التاريخ العائلي', controller: _family, kind: FieldKind.multiline, enabled: canEdit),
              const SizedBox(height: 12),
              SmartTextField(label: 'التاريخ الاجتماعي', controller: _social, kind: FieldKind.multiline, enabled: canEdit),
              if (canEdit) ...[
                const SizedBox(height: 12),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FilledButton.icon(
                    onPressed: () {
                      try {
                        store.saveHistory(
                          widget.patient.id,
                          riskNote: _risk.text.trim(),
                          surgical: _surgical.text.trim(),
                          family: _family.text.trim(),
                          social: _social.text.trim(),
                        );
                        showSnack(context, 'تم حفظ التاريخ المرضي');
                      } catch (error) {
                        showSnack(context, describeError(error), error: true);
                      }
                    },
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('حفظ التاريخ'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _EncountersTab extends StatelessWidget {
  const _EncountersTab({required this.patient});

  final Patient patient;

  void _openDetail(BuildContext context, Encounter e) {
    showDialog<void>(
      context: context,
      builder: (_) => EncounterDetailDialog(encounterId: e.id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final rows = store.encounters(patientId: patient.id);
    return SectionCard(
      title: 'الزيارات',
      subtitle: '${rows.length} زيارة · المسودات غير معتمدة حتى التوقيع',
      child: rows.isEmpty
          ? const EmptyState(message: 'لا زيارات مسجلة', icon: Icons.event_note_outlined)
          : DataGrid<Encounter>(
              rows: rows,
              pageSize: 10,
              onRowTap: (e) => _openDetail(context, e),
              columns: [
                GridColumn(label: 'التاريخ', flex: 2, sortValue: (e) => e.visitAt.millisecondsSinceEpoch, cell: (_, e) => LtrText(DateFmt.date(e.visitAt))),
                GridColumn(label: 'الطبيب', flex: 2, cell: (_, e) => Text(e.doctorName)),
                GridColumn(label: 'سبب المراجعة', flex: 4, cell: (_, e) => Text(e.complaint, overflow: TextOverflow.ellipsis)),
                GridColumn(
                  label: 'الاعتماد',
                  flex: 2,
                  cell: (context, e) => e.isSigned
                      ? const StatusChip('موقعة', tone: StatusTone.success, compact: true)
                      : const StatusChip('مسودة', tone: StatusTone.pending, compact: true),
                ),
                GridColumn(
                  label: 'إجراء',
                  flex: 2,
                  cell: (context, e) => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.visibility_outlined, size: 18),
                        tooltip: 'عرض وتعديل التفاصيل',
                        onPressed: () => _openDetail(context, e),
                      ),
                      if (e.isSigned && store.can('encounters', 'edit'))
                        TextButton(
                          onPressed: () async {
                            final reason = await askReason(
                              context,
                              title: 'تصحيح زيارة موقعة',
                              label: 'سبب التصحيح',
                              message: 'يبقى النص الأصلي محفوظاً؛ يُضاف التصحيح مؤرخاً ومسبباً ولا يستبدل الأصل.',
                              confirmLabel: 'حفظ التصحيح',
                            );
                            if (reason == null || !context.mounted) return;
                            try {
                              store.amendEncounter(e.id, reason, store.effectiveNotes(e.id));
                              showSnack(context, 'تم تسجيل التصحيح');
                            } catch (error) {
                              showSnack(context, describeError(error), error: true);
                            }
                          },
                          child: const Text('تصحيح'),
                        )
                      else if (!e.isSigned && store.can('encounters', 'sign'))
                        TextButton(
                          onPressed: () async {
                            final ok = await confirmAction(
                              context,
                              title: 'توقيع الزيارة',
                              message: 'التوقيع يعتمد الزيارة سريرياً ويمنع التعديل المباشر بعدها؛ أي تغيير لاحق يكون تصحيحاً مسبباً.',
                              confirmLabel: 'توقيع واعتماد',
                            );
                            if (!ok || !context.mounted) return;
                            try {
                              store.signEncounter(e.id);
                              showSnack(context, 'تم توقيع الزيارة');
                            } catch (error) {
                              showSnack(context, describeError(error), error: true);
                            }
                          },
                          child: const Text('توقيع'),
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _AppointmentsTab extends StatelessWidget {
  const _AppointmentsTab({required this.patient});

  final Patient patient;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final rows = store.appointments(patientId: patient.id);
    return SectionCard(
      title: 'المواعيد',
      subtitle: '${rows.length} موعد',
      child: rows.isEmpty
          ? const EmptyState(message: 'لا مواعيد لهذا المريض', icon: Icons.event_busy_outlined)
          : Column(
              children: rows
                  .map((a) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.event_outlined),
                        title: LtrText('${DateFmt.date(a.start)} ${DateFmt.time(a.start)} — ${a.chair}'),
                        subtitle: Text(a.doctorName),
                        trailing: Wrap(
                          spacing: 6,
                          children: [
                            StatusChip(a.statusLabel, tone: a.status == 'cancelled' || a.status == 'no_show' ? StatusTone.neutral : StatusTone.info, compact: true),
                            StatusChip.commit(a.commitState),
                          ],
                        ),
                      ))
                  .toList(),
            ),
    );
  }
}

class _FinanceTab extends StatelessWidget {
  const _FinanceTab({required this.patient});

  final Patient patient;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final rows = store.invoices(patientId: patient.id);
    final outstanding = rows.fold<int>(0, (sum, i) => sum + (i.totalMinor - i.paidMinor));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionCard(
          title: 'الرصيد',
          child: Row(
            children: [
              Text('المستحق على المريض: ', style: TextStyle(color: context.tokens.inkMuted)),
              MoneyText(outstanding, currency: store.currency),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: 'الفواتير',
          subtitle: '${rows.length} فاتورة',
          child: rows.isEmpty
              ? const EmptyState(message: 'لا فواتير لهذا المريض', icon: Icons.receipt_long_outlined)
              : DataGrid<Invoice>(
                  rows: rows,
                  pageSize: 10,
                  columns: [
                    GridColumn(label: 'الرقم', flex: 2, cell: (_, i) => LtrText(i.no)),
                    GridColumn(label: 'التاريخ', flex: 2, sortValue: (i) => i.issuedAt.millisecondsSinceEpoch, cell: (_, i) => LtrText(DateFmt.date(i.issuedAt))),
                    GridColumn(label: 'الإجمالي', flex: 2, cell: (_, i) => MoneyText(i.totalMinor, currency: store.currency)),
                    GridColumn(label: 'المدفوع', flex: 2, cell: (_, i) => MoneyText(i.paidMinor, currency: store.currency)),
                    GridColumn(label: 'الحالة', flex: 2, cell: (_, i) => StatusChip(i.statusLabel, tone: i.status == 'paid' ? StatusTone.success : StatusTone.pending, compact: true)),
                  ],
                ),
        ),
      ],
    );
  }
}

class _AddHistoryDialog extends StatefulWidget {
  const _AddHistoryDialog({required this.patientId, required this.kind});

  final String patientId;
  final String kind;

  @override
  State<_AddHistoryDialog> createState() => _AddHistoryDialogState();
}

class _AddHistoryDialogState extends State<_AddHistoryDialog> {
  late final TextEditingController _name;
  late final TextEditingController _detail;
  late final TextEditingController _sourceDate;
  String _status = 'confirmed';
  String? _error;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController();
    _detail = TextEditingController();
    _sourceDate = TextEditingController();
    _status = widget.kind == 'allergy' ? 'confirmed' : (widget.kind == 'condition' ? 'active' : 'active');
  }

  @override
  void dispose() {
    _name.dispose();
    _detail.dispose();
    _sourceDate.dispose();
    super.dispose();
  }

  void _submit() {
    final store = AppScope.read(context).store;
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'الحقل مطلوب');
      return;
    }
    try {
      switch (widget.kind) {
        case 'allergy':
          store.addAllergy(
            widget.patientId,
            name,
            reaction: _detail.text.trim(),
            status: _status,
            sourceDate: _sourceDate.text.trim(),
          );
        case 'condition':
          store.addCondition(
            widget.patientId,
            name,
            notes: _detail.text.trim(),
            status: _status,
            sourceDate: _sourceDate.text.trim(),
          );
        default:
          store.addMedication(
            widget.patientId,
            name,
            dose: _detail.text.trim(),
          );
      }
      Navigator.pop(context, true);
    } catch (e) {
      setState(() => _error = describeError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = switch (widget.kind) {
      'allergy' => 'إضافة حساسية',
      'condition' => 'إضافة مرض مزمن',
      _ => 'إضافة دواء',
    };
    final nameLabel = switch (widget.kind) {
      'allergy' => 'المادة المسببة للحساسية',
      'condition' => 'اسم المرض المزمن',
      _ => 'اسم الدواء',
    };
    final detailLabel = switch (widget.kind) {
      'allergy' => 'التفاعل والأعراض',
      'condition' => 'ملاحظات',
      _ => 'الجرعة والتكرار',
    };

    return AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SmartTextField(label: nameLabel, controller: _name, required: true),
              const SizedBox(height: 12),
              SmartTextField(label: detailLabel, controller: _detail),
              if (widget.kind == 'allergy') ...[
                const SizedBox(height: 12),
                SmartSelect<String>(
                  label: 'حالة الحساسية (Tri-state)',
                  value: _status,
                  items: const [
                    DropdownMenuItem(value: 'confirmed', child: Text('مؤكدة (Yes)')),
                    DropdownMenuItem(value: 'suspected', child: Text('مشتبهة (Suspected)')),
                    DropdownMenuItem(value: 'refuted', child: Text('منفية (No)')),
                  ],
                  onChanged: (v) => setState(() => _status = v ?? 'confirmed'),
                ),
                const SizedBox(height: 12),
                SmartTextField(label: 'تاريخ التوثيق أو الظهور', controller: _sourceDate, hint: 'YYYY-MM-DD', kind: FieldKind.date),
              ],
              if (widget.kind == 'condition') ...[
                const SizedBox(height: 12),
                SmartSelect<String>(
                  label: 'حالة المرض المزمن (Tri-state)',
                  value: _status,
                  items: const [
                    DropdownMenuItem(value: 'active', child: Text('نشط (Active / Yes)')),
                    DropdownMenuItem(value: 'resolved', child: Text('متعافٍ أو منفي (Resolved / No)')),
                    DropdownMenuItem(value: 'unknown', child: Text('غير معروف بدقة (Unknown)')),
                  ],
                  onChanged: (v) => setState(() => _status = v ?? 'active'),
                ),
                const SizedBox(height: 12),
                SmartTextField(label: 'تاريخ التشخيص أو البدء', controller: _sourceDate, hint: 'YYYY-MM-DD', kind: FieldKind.date),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
        FilledButton(onPressed: _submit, child: const Text('إضافة')),
      ],
    );
  }
}

class _AttachmentsTab extends StatefulWidget {
  const _AttachmentsTab({required this.patient});
  final Patient patient;

  @override
  State<_AttachmentsTab> createState() => _AttachmentsTabState();
}

class _AttachmentsTabState extends State<_AttachmentsTab> {
  bool _busy = false;

  Future<void> _openDicom(BuildContext context, String attachmentId, String filename) async {
    final store = AppScope.of(context).store;
    setState(() => _busy = true);
    try {
      final bytes = await store.readAttachment(attachmentId);
      final dicom = DicomParser.parse(Uint8List.fromList(bytes));
      if (!context.mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => DicomViewerPage(
            dicom: dicom,
            title: filename,
          ),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      showSnack(context, 'تعذر فتح ملف DICOM: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openImage(BuildContext context, String attachmentId, String filename) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _ImageViewerDialog(attachmentId: attachmentId, filename: filename),
    );
  }

  Future<void> _deleteAttachment(BuildContext context, String attachmentId, String filename) async {
    final ok = await confirmAction(
      context,
      title: 'حذف المرفق',
      message: 'هل أنت متأكد من حذف المرفق "$filename" من ملف المريض؟',
      confirmLabel: 'حذف المرفق',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    try {
      final store = AppScope.of(context).store;
      store.deleteAttachment(attachmentId);
      if (context.mounted) {
        setState(() {});
        showSnack(context, 'تم حذف المرفق بنجاح');
      }
    } catch (e) {
      if (context.mounted) showSnack(context, describeError(e), error: true);
    }
  }

  Future<void> _addAttachmentDialog(BuildContext context) async {
    final added = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AddAttachmentDialog(patient: widget.patient),
    );
    if (added == true && mounted && context.mounted) {
      setState(() {});
      showSnack(context, 'تم حفظ المرفق في ملف المريض بنجاح');
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final t = context.tokens;
    final rows = store.attachmentsFor(widget.patient.id);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('المرفقات وصور الأشعة (${rows.length})', style: Theme.of(context).textTheme.titleMedium),
            if (store.can('patients', 'edit'))
              FilledButton.icon(
                onPressed: _busy ? null : () => _addAttachmentDialog(context),
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: const Text('إضافة صورة أو ملف من الكمبيوتر 📁'),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (rows.isEmpty)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(40),
              child: Column(
                children: [
                  Icon(Icons.perm_media_outlined, size: 48, color: t.inkMuted),
                  const SizedBox(height: 8),
                  Text('لا توجد ملفات أو صور أشعة مرفقة لهذا المريض', style: TextStyle(color: t.inkMuted)),
                  const SizedBox(height: 12),
                  if (store.can('patients', 'edit'))
                    OutlinedButton.icon(
                      onPressed: () => _addAttachmentDialog(context),
                      icon: const Icon(Icons.file_upload_outlined),
                      label: const Text('اختيار ملف أو صورة من الكمبيوتر'),
                    ),
                ],
              ),
            ),
          )
        else
          ...rows.map((r) {
            final id = r['id'] as String;
            final filename = r['filename'] as String? ?? 'attachment';
            final mime = r['mime'] as String? ?? '';
            final size = r['size_bytes'] as int? ?? 0;
            final date = r['created_at'] as String? ?? '';
            final isDicom = mime == 'application/dicom' || filename.toLowerCase().endsWith('.dcm');
            final isImage = mime.startsWith('image/') ||
                filename.toLowerCase().endsWith('.png') ||
                filename.toLowerCase().endsWith('.jpg') ||
                filename.toLowerCase().endsWith('.jpeg') ||
                filename.toLowerCase().endsWith('.webp') ||
                filename.toLowerCase().endsWith('.bmp');

            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: (isDicom
                            ? Colors.indigo
                            : isImage
                                ? const Color(0xFF0F766E)
                                : t.primary)
                        .withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    isDicom
                        ? Icons.medical_services_outlined
                        : isImage
                            ? Icons.image_outlined
                            : Icons.insert_drive_file_outlined,
                    color: isDicom
                        ? Colors.indigo
                        : isImage
                            ? const Color(0xFF0F766E)
                            : t.primary,
                  ),
                ),
                title: Text(filename, style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(
                  '${(size / 1024).toStringAsFixed(1)} KB · ${mime.isEmpty ? 'ملف طبي' : mime} · ${date.length >= 10 ? date.substring(0, 10) : date}',
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isDicom)
                      ElevatedButton.icon(
                        onPressed: _busy ? null : () => _openDicom(context, id, filename),
                        icon: const Icon(Icons.visibility_outlined, size: 16),
                        label: const Text('عرض الأشعة DICOM 🔬'),
                      )
                    else if (isImage)
                      ElevatedButton.icon(
                        onPressed: () => _openImage(context, id, filename),
                        icon: const Icon(Icons.zoom_in, size: 16),
                        label: const Text('عرض وتحليل الصورة 👁️'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0F766E),
                          foregroundColor: Colors.white,
                        ),
                      ),
                    if (store.can('patients', 'edit')) ...[
                      const SizedBox(width: 8),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                        tooltip: 'حذف المرفق',
                        onPressed: () => _deleteAttachment(context, id, filename),
                      ),
                    ],
                  ],
                ),
                onTap: isDicom
                    ? () => _openDicom(context, id, filename)
                    : isImage
                        ? () => _openImage(context, id, filename)
                        : null,
              ),
            );
          }),
      ],
    );
  }
}

/// Advanced Interactive Image Viewer for Medical and Dental Photography & Radiography.
class _ImageViewerDialog extends StatefulWidget {
  const _ImageViewerDialog({required this.attachmentId, required this.filename});

  final String attachmentId;
  final String filename;

  @override
  State<_ImageViewerDialog> createState() => _ImageViewerDialogState();
}

class _ImageViewerDialogState extends State<_ImageViewerDialog> {
  Uint8List? _bytes;
  String? _error;
  bool _loading = true;
  bool _invert = false;
  bool _grayscale = false;
  final TransformationController _controller = TransformationController();

  static const List<double> _negativeMatrix = <double>[
    -1, 0, 0, 0, 255,
    0, -1, 0, 0, 255,
    0, 0, -1, 0, 255,
    0, 0, 0, 1, 0,
  ];

  static const List<double> _grayscaleMatrix = <double>[
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0, 0, 0, 1, 0,
  ];

  @override
  void initState() {
    super.initState();
    _loadImage();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loadImage() async {
    try {
      final store = AppScope.of(context).store;
      final raw = await store.readAttachment(widget.attachmentId);
      if (mounted) {
        setState(() {
          _bytes = Uint8List.fromList(raw);
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = describeError(e);
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (_loading) {
      body = const Center(child: CircularProgressIndicator(color: Colors.teal));
    } else if (_error != null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.broken_image_outlined, size: 48, color: Colors.red),
              const SizedBox(height: 8),
              Text('تعذر قراءة الصورة: $_error', style: const TextStyle(color: Colors.white70)),
            ],
          ),
        ),
      );
    } else if (_bytes != null) {
      Widget img = Image.memory(_bytes!, fit: BoxFit.contain);
      if (_invert) {
        img = ColorFiltered(colorFilter: const ColorFilter.matrix(_negativeMatrix), child: img);
      }
      if (_grayscale) {
        img = ColorFiltered(colorFilter: const ColorFilter.matrix(_grayscaleMatrix), child: img);
      }
      body = InteractiveViewer(
        transformationController: _controller,
        minScale: 0.5,
        maxScale: 8.0,
        child: Center(child: img),
      );
    } else {
      body = const SizedBox.shrink();
    }

    return Dialog.fullscreen(
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: const Color(0xFF164E63),
          foregroundColor: Colors.white,
          title: Row(
            children: [
              const Icon(Icons.photo_library_outlined, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  widget.filename,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              icon: Icon(_invert ? Icons.invert_colors_off : Icons.invert_colors),
              tooltip: _invert ? 'إلغاء وضع الأشعة المعكوس' : 'وضع الأشعة المعكوس (Negative / X-Ray)',
              onPressed: () => setState(() => _invert = !_invert),
            ),
            IconButton(
              icon: Icon(_grayscale ? Icons.color_lens_outlined : Icons.filter_b_and_w),
              tooltip: _grayscale ? 'عرض الألوان الطبيعية' : 'تدرج رمادي عالي التباين (Grayscale)',
              onPressed: () => setState(() => _grayscale = !_grayscale),
            ),
            IconButton(
              icon: const Icon(Icons.restart_alt),
              tooltip: 'إعادة ضبط التكبير والتموضع',
              onPressed: () => _controller.value = Matrix4.identity(),
            ),
            const SizedBox(width: 8),
            IconButton(
              icon: const Icon(Icons.close),
              tooltip: 'إغلاق',
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
        body: body,
      ),
    );
  }
}

/// Dialog for picking files from computer or simulating DICOM X-Ray.
class _AddAttachmentDialog extends StatefulWidget {
  const _AddAttachmentDialog({required this.patient});

  final Patient patient;

  @override
  State<_AddAttachmentDialog> createState() => _AddAttachmentDialogState();
}

class _AddAttachmentDialogState extends State<_AddAttachmentDialog> {
  final _pathController = TextEditingController();
  String? _selectedFolder;
  List<File> _folderFiles = [];
  bool _syntheticDicom = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Default to workspace 'image' folder if it exists
    final imgDir = Directory('${Directory.current.path}${Platform.pathSeparator}image');
    if (imgDir.existsSync()) {
      _loadFolder(imgDir.path);
    } else {
      _loadFolder(Directory.current.path);
    }
  }

  @override
  void dispose() {
    _pathController.dispose();
    super.dispose();
  }

  void _loadFolder(String path) {
    try {
      final dir = Directory(path);
      if (dir.existsSync()) {
        final list = dir
            .listSync()
            .whereType<File>()
            .where((f) {
              final ext = f.path.split('.').last.toLowerCase();
              return {'png', 'jpg', 'jpeg', 'webp', 'bmp', 'dcm', 'pdf'}.contains(ext);
            })
            .toList();
        setState(() {
          _selectedFolder = path;
          _folderFiles = list;
          _error = null;
        });
      }
    } catch (e) {
      setState(() => _error = 'تعذر استعراض المجلد: $e');
    }
  }

  Future<void> _submit(BuildContext context) async {
    final store = AppScope.of(context).store;
    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      if (_syntheticDicom) {
        final tmp = Directory.systemTemp.createTempSync('clinit_dicom_');
        final path = '${tmp.path}${Platform.pathSeparator}xray_${DateTime.now().millisecondsSinceEpoch}.dcm';
        final bytes = DicomParser.createSyntheticDicom(
          patientName: widget.patient.name,
          patientId: widget.patient.mrn,
          modality: 'PX',
          rows: 128,
          cols: 128,
        );
        File(path).writeAsBytesSync(bytes);
        await store.addAttachment(patientId: widget.patient.id, filePath: path);
      } else {
        final filePath = _pathController.text.trim();
        if (filePath.isEmpty) {
          throw Exception('يرجى تحديد أو اختيار مسار الملف من الكمبيوتر');
        }
        final file = File(filePath);
        if (!file.existsSync()) {
          throw Exception('الملف المحدد غير موجود على مسار الكمبيوتر');
        }
        await store.addAttachment(patientId: widget.patient.id, filePath: filePath);
      }

      if (context.mounted) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      setState(() {
        _saving = false;
        _error = describeError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentPath = _pathController.text.trim();
    final fileSelected = File(currentPath).existsSync();

    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.computer, color: Color(0xFF164E63), size: 24),
          SizedBox(width: 8),
          Text('إضافة صورة أو مرفق من الكمبيوتر 📁', style: TextStyle(fontSize: 16)),
        ],
      ),
      content: SizedBox(
        width: 580,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Switch between local computer file and synthetic DICOM
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(
                    value: false,
                    label: Text('ملف من الكمبيوتر / المخبر 💻'),
                    icon: Icon(Icons.file_open_outlined),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text('توليد أشعة DICOM تجريبية 🔬'),
                    icon: Icon(Icons.auto_awesome),
                  ),
                ],
                selected: {_syntheticDicom},
                onSelectionChanged: (val) {
                  setState(() => _syntheticDicom = val.first);
                },
              ),
              const SizedBox(height: 16),

              if (!_syntheticDicom) ...[
                // Quick Folder Shortcuts
                const Text('مجلدات سريعة على الجهاز:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ActionChip(
                      avatar: const Icon(Icons.folder_special, size: 16, color: Color(0xFF0F766E)),
                      label: const Text('مجلد صور العيادة (image/)'),
                      onPressed: () {
                        final p = '${Directory.current.path}${Platform.pathSeparator}image';
                        _loadFolder(p);
                      },
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.folder_open, size: 16),
                      label: const Text('مجلد العمل الرئيسي'),
                      onPressed: () => _loadFolder(Directory.current.path),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.access_time, size: 16),
                      label: const Text('المجلد المؤقت (Temp)'),
                      onPressed: () => _loadFolder(Directory.systemTemp.path),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Manual Path Input
                SmartTextField(
                  controller: _pathController,
                  label: 'مسار الملف الكامل على القرص',
                  hint: 'مثال: D:\\CLINIT_Flutter_Dart\\image\\photo.jpg',
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 10),

                // Files in current directory
                if (_selectedFolder != null) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'ملفات المجلد: $_selectedFolder',
                          style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text('(${_folderFiles.length} ملف مدعوم)', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Container(
                    height: 160,
                    decoration: BoxDecoration(
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                      borderRadius: BorderRadius.circular(8),
                      color: const Color(0xFFF8FAFC),
                    ),
                    child: _folderFiles.isEmpty
                        ? const Center(
                            child: Text(
                              'لا توجد صور أو ملفات مدعومة في هذا المجلد',
                              style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                            ),
                          )
                        : ListView.separated(
                            itemCount: _folderFiles.length,
                            separatorBuilder: (ctx, i) => const Divider(height: 1),
                            itemBuilder: (context, i) {
                              final f = _folderFiles[i];
                              final fname = f.uri.pathSegments.last;
                              final isSelected = _pathController.text == f.path;
                              final ext = fname.split('.').last.toLowerCase();
                              final isImg = {'jpg', 'jpeg', 'png', 'webp', 'bmp'}.contains(ext);
                              final isDcm = ext == 'dcm';

                              return ListTile(
                                dense: true,
                                selected: isSelected,
                                selectedTileColor: const Color(0xFF0F766E).withValues(alpha: 0.1),
                                leading: Icon(
                                  isDcm
                                      ? Icons.medical_services_outlined
                                      : isImg
                                          ? Icons.image_outlined
                                          : Icons.description_outlined,
                                  color: isSelected
                                      ? const Color(0xFF0F766E)
                                      : const Color(0xFF64748B),
                                  size: 20,
                                ),
                                title: Text(
                                  fname,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                  ),
                                ),
                                trailing: Text(
                                  '${(f.lengthSync() / 1024).toStringAsFixed(1)} KB',
                                  style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                                ),
                                onTap: () {
                                  setState(() {
                                    _pathController.text = f.path;
                                  });
                                },
                              );
                            },
                          ),
                  ),
                ],

                if (fileSelected) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.green.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: Colors.green.withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.check_circle_outline, color: Colors.green, size: 16),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'الملف محدد وجاهز للإضافة والتشفير (${(File(currentPath).lengthSync() / 1024).toStringAsFixed(1)} KB)',
                            style: const TextStyle(color: Colors.green, fontSize: 11, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ] else ...[
                // Synthetic DICOM generator description
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.indigo.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.indigo.withValues(alpha: 0.2)),
                  ),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.biotech, color: Colors.indigo, size: 20),
                          SizedBox(width: 8),
                          Text('مولّد أشعة الأسنان DICOM الرقمي', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.indigo)),
                        ],
                      ),
                      SizedBox(height: 6),
                      Text(
                        'سيتم توليد ملف أشعة سنيّة DICOM مطابق لمعايير DICOM PX 128x128 مشفر محلياً ومربوط باسم المريض ورقمه الطبي، لعرضه في عارض الأشعة المدمج بأدوات التكبير والنافذة والقياسات.',
                        style: TextStyle(fontSize: 12, color: Color(0xFF334155)),
                      ),
                    ],
                  ),
                ),
              ],

              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton.icon(
          onPressed: _saving || (!_syntheticDicom && !fileSelected) ? null : () => _submit(context),
          icon: const Icon(Icons.save_alt, size: 16),
          label: Text(_saving ? 'جاري الإضافة...' : 'إضافة المرفق وحفظه 📥'),
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
        ),
      ],
    );
  }
}
