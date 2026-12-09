import 'package:file_picker/file_picker.dart';
import '../clinical/dicom_parser.dart';
import 'attachment_add_dialog.dart';
import 'billing_page.dart';
import 'dicom_viewer_page.dart';
import 'forms_page.dart';
import 'prescriptions_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app.dart';
import '../domain/models.dart';
import '../domain/rules.dart';
import '../storage/clinic_store.dart';
import '../ui/adaptive.dart';
import '../ui/patient_context.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'dental_page.dart';
import 'orthopedics_page.dart';
import 'encounters_page.dart';
import 'patient_lab_tab.dart';
import 'patients_page.dart';
import 'schedule_page.dart';

/// Patient dossier: a fixed identity header with priority alerts, then tabs that
/// only exist when the role may read them (docs/07 §4-ج).
class PatientWorkspace extends StatefulWidget {
  const PatientWorkspace({super.key, required this.patientId, this.initialTab});

  final String patientId;

  /// Optional tab label to open first (e.g. 'مخطط الأسنان' from the waiting room).
  final String? initialTab;

  @override
  State<PatientWorkspace> createState() => _PatientWorkspaceState();
}

/// Historical name, kept so existing routes and tests keep working.
typedef PatientDossierPage = PatientWorkspace;

class _PatientWorkspaceState extends State<PatientWorkspace> with SingleTickerProviderStateMixin {
  TabController? _tabs;
  int _tab = 0;
  late final PatientContext _patientContext = PatientContext(widget.patientId);
  bool _initialTabApplied = false;

  @override
  void initState() {
    super.initState();
    // Publish the patient to the shell (header chip, other routes) after the first
    // frame: notifying listeners while the tree is building is not allowed.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppScope.read(context).setActivePatient(widget.patientId);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final labels = _tabsFor(AppScope.of(context).store);
    if (_tabs == null || _tabs!.length != labels.length) {
      _tabs?.removeListener(_onTab);
      _tabs?.dispose();
      _tab = _tab.clamp(0, labels.length - 1);
      if (!_initialTabApplied && widget.initialTab != null) {
        final i = labels.indexOf(widget.initialTab!);
        if (i >= 0) _tab = i;
      }
      _initialTabApplied = true;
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
    _patientContext.dispose();
    super.dispose();
  }

  Future<void> _newAppointment(Patient p) async {
    // The patient is fixed: the booking form never asks for it. Doctor/chair conflict
    // checks stay in ClinicStore.addAppointment.
    final created = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AppointmentFormDialog(day: DateTime.now(), initialPatient: p),
    );
    if (created == true && mounted) {
      setState(() {});
      if (_tabsFor(AppScope.read(context).store).contains('المواعيد')) _goToTab('المواعيد');
    }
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

  Future<void> _newPrescription(Patient p) async {
    final created = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PrescriptionFormDialog(initialPatient: p),
    );
    if (created == true && mounted) {
      if (_tabsFor(AppScope.read(context).store).contains('الوصفات والإحالات')) {
        _goToTab('الوصفات والإحالات');
      }
    }
  }

  Future<void> _newInvoice(Patient p) async {
    final created = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => InvoiceFormDialog(initialPatient: p),
    );
    if (created == true && mounted) {
      if (_tabsFor(AppScope.read(context).store).contains('المالية')) {
        _goToTab('المالية');
      }
    }
  }

  void _goToTab(String label) {
    final i = _indexOf(label);
    setState(() => _tab = i);
    _tabs?.index = i;
  }

  void _moveSection(int offset) {
    final tabs = _tabsFor(AppScope.read(context).store);
    final next = (_tab + offset).clamp(0, tabs.length - 1);
    if (next != _tab) _goToTab(tabs[next]);
  }

  bool _dentalEnabled(ClinicStore store) {
    final active = store.activeSpecialty;
    return store.can('dental', 'view') && (active == 'all' || active == 'multi' || active == 'dental');
  }

  bool _orthopedicsEnabled(ClinicStore store) {
    final active = store.activeSpecialty;
    return store.can('orthopedics', 'view') && (active == 'all' || active == 'multi' || active == 'orthopedics');
  }

  List<String> _tabsFor(ClinicStore store) => [
        'الملخص',
        if (_dentalEnabled(store)) 'مخطط الأسنان',
        if (_orthopedicsEnabled(store)) 'مخطط العظام',
        if (store.can('encounters', 'view')) 'الزيارات',
        if (store.can('prescriptions', 'view')) 'الوصفات والإحالات',
        if (store.can('appointments', 'view')) 'المواعيد',
        if (_dentalEnabled(store)) 'المخبر',
        if (store.can('patients', 'view')) 'المرفقات والأشعة',
        if (store.can('billing', 'view')) 'المالية',
        if (store.can('encounters', 'view')) 'التاريخ الطبي',
        if (store.can('encounters', 'view')) 'النماذج الطبية',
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
    final current = tabs[_tab.clamp(0, tabs.length - 1)];
    final page = Scaffold(
      appBar: AppBar(
        title: Text(p.name, overflow: TextOverflow.ellipsis),
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: AdaptiveActions(
              breakpoint: 900,
              actions: [
                if (store.can('encounters', 'create'))
                  AdaptiveAction(label: 'زيارة', icon: Icons.note_add_outlined, primary: true, onPressed: () => _newEncounter(p)),
                if (store.can('prescriptions', 'create'))
                  AdaptiveAction(label: 'وصفة Rx', icon: Icons.medication_outlined, onPressed: () => _newPrescription(p)),
                if (store.can('appointments', 'create'))
                  AdaptiveAction(label: 'موعد', icon: Icons.event_available_outlined, onPressed: () => _newAppointment(p)),
                if (store.can('billing', 'create'))
                  AdaptiveAction(label: 'فاتورة', icon: Icons.receipt_long_outlined, onPressed: () => _newInvoice(p)),
                if (store.can('patients', 'edit')) ...[
                  AdaptiveAction(label: 'تعديل', icon: Icons.edit_outlined, onPressed: () => _edit(p)),
                  AdaptiveAction(
                    label: p.active ? 'أرشفة' : 'استعادة',
                    icon: p.active ? Icons.archive_outlined : Icons.unarchive_outlined,
                    onPressed: () => _toggleArchive(p),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Flexible(
           child: SingleChildScrollView(
           child: Container(
            width: double.infinity,
            color: t.card,
            padding: EdgeInsets.fromLTRB(isCompact(context) ? 12 : 20, 10, isCompact(context) ? 12 : 20, 10),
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
          ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final content = ColoredBox(
                  color: t.canvas,
                  child: _workspaceContent(store, p, current),
                );
                if (constraints.maxWidth >= 1000) {
                  return Row(
                    children: [
                      SizedBox(
                        key: const Key('patient-workspace-side-navigation'),
                        width: 220,
                        child: Material(
                          color: t.card,
                          child: ListView(
                            children: [
                              for (final label in tabs)
                                ListTile(
                                  title: Text(label),
                                  selected: current == label,
                                  onTap: () => _goToTab(label),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const VerticalDivider(width: 1),
                      Expanded(child: content),
                    ],
                  );
                }
                return Column(
                  children: [
                    if (constraints.maxWidth < 600)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        child: DropdownButton<String>(
                          key: const Key('patient-workspace-section-selector'),
                          isExpanded: true,
                          value: current,
                          items: [
                            for (final label in tabs)
                              DropdownMenuItem(value: label, child: Text(label)),
                          ],
                          onChanged: (label) {
                            if (label != null) _goToTab(label);
                          },
                        ),
                      )
                    else
                      TabBar(
                        isScrollable: true,
                        tabAlignment: TabAlignment.start,
                        controller: _tabs,
                        tabs: tabs.map((label) => Tab(text: label)).toList(),
                      ),
                    Expanded(child: content),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
    return PatientContextScope(
      context: _patientContext,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.pageDown, control: true): () => _moveSection(1),
          const SingleActivator(LogicalKeyboardKey.pageUp, control: true): () => _moveSection(-1),
        },
        child: Focus(
          autofocus: true,
          child: page,
        ),
      ),
    );
  }

  Widget _workspaceContent(ClinicStore store, Patient patient, String current) {
    if (current == 'مخطط الأسنان') {
      return DentalPage(patient: patient, embedded: true);
    }
    if (current == 'مخطط العظام') {
      return OrthopedicsPage(patient: patient, embedded: true);
    }
    if (current == 'الوصفات والإحالات') {
      return PrescriptionsPage(patient: patient, embedded: true);
    }
    return ListView(
      padding: EdgeInsets.fromLTRB(isCompact(context) ? 12 : 20, 16,
          isCompact(context) ? 12 : 20, 24),
      children: [_tabBody(store, patient, current)],
    );
  }

  Widget _tabBody(ClinicStore store, Patient p, String tab) => switch (tab) {
        'التاريخ الطبي' => _HistoryTab(patient: p),
        'الزيارات' => _EncountersTab(patient: p, onNew: store.can('encounters', 'create') ? () => _newEncounter(p) : null),
        'النماذج الطبية' => PatientFormsTab(patientId: p.id, patientName: p.name),
        'المرفقات والأشعة' => _AttachmentsTab(patient: p),
        'المخبر' => PatientLabTab(patient: p),
        'المواعيد' => _AppointmentsTab(patient: p, onNew: store.can('appointments', 'create') ? () => _newAppointment(p) : null),
        'المالية' => _FinanceTab(patient: p, onNew: store.can('billing', 'create') ? () => _newInvoice(p) : null),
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
              SizedBox(width: fieldWidth(context, 150), child: Text(label, style: TextStyle(color: context.tokens.inkMuted))),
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
              row('تاريخ الميلاد', DateFmt.formatIso(p.birth, smartMode: false)),
              row('أُنشئ في', DateFmt.arabicDateTime(p.createdAt)),
              row('آخر تحديث', DateFmt.smart(p.updatedAt)),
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
    final historyRecords = store.historyRecordsFor(widget.patient.id);
    final mergedSummaries = store.mergedClinicalSummariesFor(widget.patient.id);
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
        if (historyRecords.any((r) => r['patient_id'] != widget.patient.id)) ...[
          const SizedBox(height: 16),
          SectionCard(
            title: 'سجلات التاريخ المرضي الموروثة',
            subtitle: 'محفوظة بمصدرها الأصلي بعد دمج ملفات المرضى، للقراءة والتدقيق',
            child: Column(
              children: historyRecords.map((record) => ListTile(
                title: Text('ملف المصدر: ${record['source_mrn']} · ${record['updated_at']}'),
                subtitle: Text([
                  if ('${record['risk_note']}'.isNotEmpty) 'المخاطر: ${record['risk_note']}',
                  if ('${record['surgical_history']}'.isNotEmpty) 'العمليات: ${record['surgical_history']}',
                  if ('${record['family_history']}'.isNotEmpty) 'العائلة: ${record['family_history']}',
                  if ('${record['social_history']}'.isNotEmpty) 'الاجتماعي: ${record['social_history']}',
                  'المسجّل: ${record['recorded_by']}',
                ].join(' · ')),
              )).toList(),
            ),
          ),
        ],
        if (mergedSummaries.isNotEmpty) ...[
          const SizedBox(height: 16),
          SectionCard(
            title: 'معلومات الملفات المدمجة',
            subtitle: 'البيانات الأصلية المحفوظة من الملفات المؤرشفة',
            child: Column(
              children: mergedSummaries.map((source) => ListTile(
                title: Text('ملف المصدر: ${source['mrn']}'),
                subtitle: Text([
                  if ('${source['blood_type']}'.isNotEmpty) 'فصيلة الدم: ${source['blood_type']}',
                  if ('${source['allergies']}'.isNotEmpty) 'الحساسية: ${source['allergies']}',
                  if ('${source['history']}'.isNotEmpty) 'التاريخ: ${source['history']}',
                  if ('${source['notes']}'.isNotEmpty) 'الملاحظات: ${source['notes']}',
                ].join(' · ')),
              )).toList(),
            ),
          ),
        ],
      ],
    );
  }
}

class _EncountersTab extends StatelessWidget {
  const _EncountersTab({required this.patient, this.onNew});

  final Patient patient;
  final VoidCallback? onNew;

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
      title: 'الزيارات والمعاينات السريرية',
      subtitle: '${rows.length} زيارة · المسودات غير معتمدة حتى التوقيع',
      actions: [
        if (onNew != null)
          FilledButton.icon(
            onPressed: onNew,
            icon: const Icon(Icons.note_add_outlined),
            label: const Text('زيارة جديدة'),
          ),
      ],
      child: rows.isEmpty
          ? const EmptyState(message: 'لا زيارات مسجلة', icon: Icons.event_note_outlined)
          : DataGrid<Encounter>(
              rows: rows,
              pageSize: 10,
              onRowTap: (e) => _openDetail(context, e),
              columns: [
                GridColumn(label: 'التاريخ', flex: 2, sortValue: (e) => e.visitAt.millisecondsSinceEpoch, cell: (_, e) => Text(DateFmt.smart(e.visitAt))),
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
                            final correction = await askClinicalCorrection(
                              context,
                              initialNotes: store.effectiveNotes(e.id),
                              initialDiagnosis: store.effectiveDiagnosis(e.id),
                            );
                            if (correction == null || !context.mounted) return;
                            try {
                              store.amendEncounter(e.id, correction.reason, correction.notes, revisedDiagnosis: correction.diagnosis);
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
  const _AppointmentsTab({required this.patient, this.onNew});

  final Patient patient;
  final VoidCallback? onNew;

  void _showActions(BuildContext context, ClinicStore store, Appointment a) {
    final next = AppointmentRules.allowedTransitions[a.status] ?? <String>{};
    showModalBottomSheet<void>(
      context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final s in next)
              ListTile(
                leading: const Icon(Icons.swap_horiz),
                title: Text(AppointmentRules.statuses[s] ?? s),
                onTap: () {
                  Navigator.pop(context);
                  try {
                    store.updateAppointmentStatus(a.id, s);
                    showSnack(context, 'تم تحديث حالة الموعد');
                  } catch (e) {
                    showSnack(context, describeError(e), error: true);
                  }
                },
              ),
            ListTile(
              leading: const Icon(Icons.edit_calendar),
              title: const Text('إعادة جدولة'),
              onTap: () async {
                Navigator.pop(context);
                await showDialog<bool>(
                  context: context,
                  builder: (_) => RescheduleDialog(appointment: a),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final rows = store.appointments(patientId: patient.id);
    final compact = MediaQuery.sizeOf(context).width < 600 ||
        MediaQuery.textScalerOf(context).scale(1) >= 1.4;
    return SectionCard(
      title: 'المواعيد',
      subtitle: '${rows.length} موعد',
      actions: [
        if (onNew != null)
          FilledButton.icon(onPressed: onNew, icon: const Icon(Icons.add), label: const Text('موعد جديد')),
      ],
      child: rows.isEmpty
          ? const EmptyState(message: 'لا مواعيد لهذا المريض', icon: Icons.event_busy_outlined)
          : Column(
              children: rows
                  .map((a) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.event_outlined),
                        title: Text('${DateFmt.smart(a.start)} — كرسي ${a.chair}'),
                        subtitle: compact
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(a.doctorName),
                                  const SizedBox(height: 4),
                                  Wrap(
                                    spacing: 4,
                                    runSpacing: 4,
                                    children: [
                                      StatusChip(a.statusLabel, tone: a.status == 'cancelled' || a.status == 'no_show' ? StatusTone.neutral : StatusTone.info, compact: true),
                                      StatusChip.commit(a.commitState),
                                    ],
                                  ),
                                ],
                              )
                            : Text(a.doctorName),
                        trailing: compact
                            ? (store.can('appointments', 'edit')
                                ? IconButton(
                                    icon: const Icon(Icons.more_vert, size: 18),
                                    tooltip: 'إجراءات الموعد',
                                    onPressed: () => _showActions(context, store, a),
                                  )
                                : null)
                            : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            StatusChip(a.statusLabel, tone: a.status == 'cancelled' || a.status == 'no_show' ? StatusTone.neutral : StatusTone.info, compact: true),
                            const SizedBox(width: 4),
                            StatusChip.commit(a.commitState),
                            if (store.can('appointments', 'edit'))
                              IconButton(
                                icon: const Icon(Icons.more_vert, size: 18),
                                tooltip: 'إجراءات الموعد',
                                onPressed: () => _showActions(context, store, a),
                              ),
                          ],
                        ),
                      ))
                  .toList(),
            ),
    );
  }
}

class _FinanceTab extends StatelessWidget {
  const _FinanceTab({required this.patient, this.onNew});

  final Patient patient;
  final VoidCallback? onNew;

  void _openDetail(BuildContext context, Invoice inv) {
    showDialog<void>(
      context: context,
      builder: (_) => InvoiceDetailDialog(invoiceId: inv.id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final rows = store.invoices(patientId: patient.id);
    final outstanding = rows.fold<int>(0, (sum, i) => sum + (i.totalMinor - i.paidMinor));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionCard(
          title: 'الرصيد المالي',
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('المستحق على المريض: ', style: TextStyle(color: context.tokens.inkMuted)),
              MoneyText(outstanding, currency: store.currency),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: 'الفواتير والمدفوعات',
          subtitle: '${rows.length} فاتورة',
          actions: [
            if (onNew != null)
              FilledButton.icon(
                onPressed: onNew,
                icon: const Icon(Icons.add),
                label: const Text('فاتورة جديدة'),
              ),
          ],
          child: rows.isEmpty
              ? const EmptyState(message: 'لا فواتير لهذا المريض', icon: Icons.receipt_long_outlined)
              : DataGrid<Invoice>(
                  rows: rows,
                  pageSize: 10,
                  onRowTap: (inv) => _openDetail(context, inv),
                  columns: [
                    GridColumn(label: 'الرقم', flex: 2, cell: (_, i) => LtrText(i.no)),
                    GridColumn(label: 'التاريخ', flex: 2, sortValue: (i) => i.issuedAt.millisecondsSinceEpoch, cell: (_, i) => Text(DateFmt.smart(i.issuedAt))),
                    GridColumn(label: 'الإجمالي', flex: 2, cell: (_, i) => MoneyText(i.totalMinor, currency: store.currency)),
                    GridColumn(label: 'المدفوع', flex: 2, cell: (_, i) => MoneyText(i.paidMinor, currency: store.currency)),
                    GridColumn(label: 'الحالة', flex: 2, cell: (_, i) => StatusChip(i.statusLabel, tone: i.status == 'paid' ? StatusTone.success : StatusTone.pending, compact: true)),
                    GridColumn(
                      label: '',
                      flex: 2,
                      cell: (ctx, i) => Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.receipt_outlined, size: 18),
                            tooltip: 'تفاصيل وتحصيل وطباعة السند',
                            onPressed: () => _openDetail(ctx, i),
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
        width: dialogWidth(context, max: 440),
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

  Future<void> _exportAttachment(BuildContext context, String id,
      String filename, String mime) async {
    final store = AppScope.of(context).store;
    setState(() => _busy = true);
    try {
      final bytes = await store.readAttachmentForExport(id);
      final saved = await FilePicker.saveFile(
        fileName: filename,
        bytes: Uint8List.fromList(bytes),
        mimeType: mime.isEmpty ? 'application/octet-stream' : mime,
      );
      if (saved != null) {
        store.audit('attachment.export.saved', id);
        if (context.mounted) showSnack(context, 'تم حفظ نسخة من المرفق');
      }
    } catch (e) {
      if (context.mounted) showSnack(context, describeError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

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
    } on DicomUnsupportedException catch (e) {
      if (!context.mounted) return;
      showSnack(context, 'ملف DICOM غير مدعوم للعرض: ${e.message}', error: true);
    } catch (e) {
      if (!context.mounted) return;
      showSnack(context, 'تعذر فتح ملف DICOM: ${describeError(e)}', error: true);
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
      builder: (_) => AddAttachmentDialog(patient: widget.patient),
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
            Expanded(child: Text('المرفقات وصور الأشعة (${rows.length})', style: Theme.of(context).textTheme.titleMedium)),
            if (store.can('attachments_clinical', 'create') ||
                store.can('attachments_administrative', 'create'))
              FilledButton.icon(
                onPressed: _busy ? null : () => _addAttachmentDialog(context),
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: Text(isCompact(context) ? 'إضافة ملف' : 'إضافة صورة أو ملف من الكمبيوتر 📁'),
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
                  if (store.can('attachments_clinical', 'create') ||
                      store.can('attachments_administrative', 'create'))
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
            final resource = r['category'] == 'administrative'
                ? 'attachments_administrative' : 'attachments_clinical';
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
                trailing: isCompact(context)
                    ? PopupMenuButton<String>(
                        tooltip: 'إجراءات المرفق',
                        onSelected: (action) {
                          if (action == 'view') {
                            if (isDicom) {
                              _openDicom(context, id, filename);
                            } else if (isImage) {
                              _openImage(context, id, filename);
                            }
                          } else if (action == 'export') {
                            _exportAttachment(context, id, filename, mime);
                          } else if (action == 'delete') {
                            _deleteAttachment(context, id, filename);
                          }
                        },
                        itemBuilder: (_) => [
                          if (isDicom || isImage)
                            const PopupMenuItem(value: 'view', child: Text('عرض المرفق')),
                          if (store.can(resource, 'export'))
                            const PopupMenuItem(value: 'export', child: Text('تصدير المرفق')),
                          if (store.can(resource, 'delete'))
                            const PopupMenuItem(value: 'delete', child: Text('حذف المرفق')),
                        ],
                      )
                    : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (store.can(resource, 'export'))
                      IconButton(
                        icon: const Icon(Icons.download_outlined),
                        tooltip: 'تصدير المرفق',
                        onPressed: _busy ? null : () =>
                            _exportAttachment(context, id, filename, mime),
                      ),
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
                    if (store.can(resource, 'delete')) ...[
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
    // AppScope is an InheritedWidget: it cannot be depended on inside initState.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadImage();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    // Drop the decrypted radiograph from memory as soon as the viewer closes.
    _bytes = null;
    super.dispose();
  }

  Future<void> _loadImage() async {
    try {
      final store = AppScope.read(context).store;
      final raw = await store.readAttachment(widget.attachmentId);
      if (mounted) {
        setState(() {
          _bytes = raw is Uint8List ? raw : Uint8List.fromList(raw);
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
      // cacheWidth caps decoded size (large camera/radiograph JPEGs can exceed 100MB
      // as raw pixels); gaplessPlayback + errorBuilder avoid crashes on corrupt data.
      Widget img = Image.memory(
        _bytes!,
        fit: BoxFit.contain,
        cacheWidth: 4096,
        gaplessPlayback: true,
        errorBuilder: (context, error, stack) => const Padding(
          padding: EdgeInsets.all(24),
          child: Text('تعذر فك ترميز الصورة؛ الملف تالف أو بصيغة غير مدعومة.', style: TextStyle(color: Colors.white70)),
        ),
      );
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
