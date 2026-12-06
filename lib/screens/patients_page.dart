import 'package:flutter/material.dart';

import '../app.dart';
import '../domain/models.dart';
import '../domain/rules.dart';
import '../storage/clinic_store.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'patient_dossier_page.dart';
import '../ui/adaptive.dart';

class PatientsPage extends StatefulWidget {
  const PatientsPage({super.key});

  @override
  State<PatientsPage> createState() => _PatientsPageState();
}

class _PatientsPageState extends State<PatientsPage> {
  final _search = TextEditingController();
  bool _includeInactive = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _open(Patient patient) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PatientDossierPage(patientId: patient.id)));
  }

  Future<void> _register() async {
    final store = AppScope.read(context).store;
    if (!store.isCommercialLicensed && store.totalPatientsCount >= ClinicStoreClinical.freeTierMaxPatients) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('النسخة المجانية (25 مريضاً)'),
          content: const Text(
            'لقد بلغت الحد الأقصى للنسخة المجانية وهو 25 مريضاً.\n\n'
            'كافة المرضى المسجلين (25) تظل زياراتهم ومواعيدهم وفواتيرهم وسجلاتهم تعمل بشكل كامل دون أي قيد.\n\n'
            'لتسجيل مرضى جدد، يرجى ترقية الترخيص إلى النسخة التجارية.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                AppScope.read(context).openRoute('/settings');
              },
              child: const Text('ترقية الترخيص'),
            ),
          ],
        ),
      );
      return;
    }
    final created = await showDialog<Patient>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PatientFormDialog(),
    );
    if (created != null && mounted) _open(created);
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final rows = store.patients(search: _search.text, includeInactive: _includeInactive);
    final clinical = store.seesClinical;
    final warning = store.freeTierWarning;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      children: [
        if (warning != null) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: store.totalPatientsCount >= ClinicStoreClinical.freeTierMaxPatients
                  ? const Color(0xFFFEF2F2)
                  : const Color(0xFFFFFBEB),
              border: Border.all(
                color: store.totalPatientsCount >= ClinicStoreClinical.freeTierMaxPatients
                    ? const Color(0xFFF87171)
                    : const Color(0xFFFBBF24),
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Icon(
                  store.totalPatientsCount >= ClinicStoreClinical.freeTierMaxPatients
                      ? Icons.lock_outline
                      : Icons.info_outline,
                  color: store.totalPatientsCount >= ClinicStoreClinical.freeTierMaxPatients
                      ? const Color(0xFFB91C1C)
                      : const Color(0xFFB45309),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    warning,
                    style: TextStyle(
                      color: store.totalPatientsCount >= ClinicStoreClinical.freeTierMaxPatients
                          ? const Color(0xFF991B1B)
                          : const Color(0xFF92400E),
                      fontSize: 13,
                    ),
                  ),
                ),
                if (!store.isCommercialLicensed)
                  TextButton(
                    onPressed: () => AppScope.read(context).openRoute('/settings'),
                    child: const Text('ترقية'),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        PageHeader(
          title: 'دليل المرضى',
          subtitle: '${rows.length} ملف · البحث يطبّع العربية ويقبل الهاتف ورقم الملف',
          actions: [
            if (store.can('patients', 'create'))
              FilledButton.icon(onPressed: _register, icon: const Icon(Icons.person_add_alt), label: const Text('مريض جديد')),
          ],
        ),
        SectionCard(
          title: 'البحث والتصفية',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SmartTextField(
                label: 'بحث',
                controller: _search,
                onChanged: (_) => setState(() {}),
                hint: 'اسم، هاتف، رقم ملف أو رقم وطني',
                suffix: _search.text.isEmpty
                    ? const Icon(Icons.search, size: 20)
                    : IconButton(
                        onPressed: () => setState(_search.clear),
                        icon: const Icon(Icons.close, size: 18),
                        tooltip: 'مسح البحث',
                      ),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilterChip(
                  label: const Text('إظهار الملفات المؤرشفة'),
                  selected: _includeInactive,
                  onSelected: (v) => setState(() => _includeInactive = v),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: 'الملفات',
          child: DataGrid<Patient>(
            rows: rows,
            onRowTap: _open,
            emptyMessage: _search.text.isEmpty ? 'لا توجد ملفات مرضى بعد' : 'لا نتائج مطابقة للبحث',
            columns: [
              GridColumn(label: 'رقم الملف', flex: 2, sortValue: (p) => p.mrn, cell: (_, p) => LtrText(p.mrn)),
              GridColumn(
                label: 'الاسم',
                flex: 4,
                sortValue: (p) => p.name,
                cell: (context, p) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(p.name, overflow: TextOverflow.ellipsis),
                    if (p.latinName.isNotEmpty || p.alias.isNotEmpty)
                      Text(
                        [if (p.latinName.isNotEmpty) p.latinName, if (p.alias.isNotEmpty) '(${p.alias})'].join(' '),
                        style: TextStyle(color: context.tokens.inkMuted, fontSize: 11),
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              GridColumn(label: 'الجنس', flex: 2, sortValue: (p) => p.sex, cell: (_, p) => Text(p.sexLabel)),
              GridColumn(
                label: 'العمر',
                flex: 2,
                sortValue: (p) => p.age ?? -1,
                cell: (_, p) => Text(p.age == null ? 'غير محدد' : '${p.age} · ${p.ageGroup}'),
              ),
              GridColumn(label: 'الهاتف', flex: 3, sortValue: (p) => p.phone, cell: (_, p) => LtrText(p.phone)),
              if (clinical)
                GridColumn(
                  label: 'تنبيه سريري',
                  flex: 3,
                  cell: (_, p) => p.allergies.trim().isEmpty
                      ? const Text('—')
                      : const StatusChip('حساسية', tone: StatusTone.warning, icon: Icons.warning_amber_rounded),
                ),
              GridColumn(
                label: 'الحالة',
                flex: 2,
                sortValue: (p) => p.registrationState == 'pending' ? 2 : (p.active ? 0 : 1),
                cell: (_, p) => StatusChip(
                  p.registrationState == 'pending' ? 'تسجيل معلّق' : (p.active ? 'نشط' : 'مؤرشف'),
                  tone: p.registrationState == 'pending' ? StatusTone.warning : (p.active ? StatusTone.success : StatusTone.neutral),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Registration and correction share one form so validation and the duplicate
/// preflight can never diverge between the two paths.
class PatientFormDialog extends StatefulWidget {
  const PatientFormDialog({super.key, this.existing});

  final Patient? existing;

  @override
  State<PatientFormDialog> createState() => _PatientFormDialogState();
}

class _PatientFormDialogState extends State<PatientFormDialog> {
  late final TextEditingController _name;
  late final TextEditingController _latinName;
  late final TextEditingController _alias;
  late final TextEditingController _birth;
  late final TextEditingController _phone;
  late final TextEditingController _email;
  late final TextEditingController _address;
  late final TextEditingController _nationalId;
  late final TextEditingController _occupation;
  late final TextEditingController _emergencyName;
  late final TextEditingController _emergencyPhone;
  late final TextEditingController _allergies;
  late final TextEditingController _history;
  late final TextEditingController _notes;
  late String _sex;
  late String _bloodType;
  String? _error;
  bool _busy = false;

  bool get _editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final p = widget.existing;
    _name = TextEditingController(text: p?.name ?? '');
    _latinName = TextEditingController(text: p?.latinName ?? '');
    _alias = TextEditingController(text: p?.alias ?? '');
    _birth = TextEditingController(text: p?.birth ?? '');
    _phone = TextEditingController(text: p?.phone ?? '');
    _email = TextEditingController(text: p?.email ?? '');
    _address = TextEditingController(text: p?.address ?? '');
    _nationalId = TextEditingController(text: p?.nationalId ?? '');
    _occupation = TextEditingController(text: p?.occupation ?? '');
    _emergencyName = TextEditingController(text: p?.emergencyName ?? '');
    _emergencyPhone = TextEditingController(text: p?.emergencyPhone ?? '');
    _allergies = TextEditingController(text: p?.allergies ?? '');
    _history = TextEditingController(text: p?.history ?? '');
    _notes = TextEditingController(text: p?.notes ?? '');
    _sex = p?.sex ?? 'male';
    _bloodType = p?.bloodType ?? '';
  }

  @override
  void dispose() {
    for (final c in [
      _name, _latinName, _alias, _birth, _phone, _email, _address, _nationalId, _occupation,
      _emergencyName, _emergencyPhone, _allergies, _history, _notes,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    final store = AppScope.read(context).store;
    final problem = PatientRules.validate(name: _name.text, sex: _sex, birth: _birth.text, phone: _phone.text);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (!_editing) {
        final duplicates = store.duplicateCandidates(name: _name.text, phone: _phone.text, birth: _birth.text);
        if (duplicates.isNotEmpty) {
          final proceed = await _confirmDuplicates(duplicates);
          if (!proceed) {
            setState(() => _busy = false);
            return;
          }
        }
      }
      final fields = <String, Object?>{
        'name': _name.text.trim(),
        'latin_name': _latinName.text.trim(),
        'alias': _alias.text.trim(),
        'sex': _sex,
        'birth': _birth.text.trim(),
        'phone': _phone.text.trim(),
        'email': _email.text.trim(),
        'address': _address.text.trim(),
        'national_id': _nationalId.text.trim(),
        'occupation': _occupation.text.trim(),
        'emergency_name': _emergencyName.text.trim(),
        'emergency_phone': _emergencyPhone.text.trim(),
        'notes': _notes.text.trim(),
      };
      if (store.can('encounters', _editing ? 'edit' : 'create')) {
        fields['blood_type'] = _bloodType;
        fields['allergies'] = _allergies.text.trim();
        fields['history'] = _history.text.trim();
      }
      final Patient saved;
      if (_editing) {
        store.updatePatient(widget.existing!.id, fields);
        saved = store.patientById(widget.existing!.id)!;
      } else {
        saved = store.addPatient(
          name: _name.text.trim(),
          latinName: _latinName.text.trim(),
          alias: _alias.text.trim(),
          sex: _sex,
          birth: _birth.text.trim(),
          phone: _phone.text.trim(),
          email: _email.text.trim(),
          address: _address.text.trim(),
          nationalId: _nationalId.text.trim(),
          occupation: _occupation.text.trim(),
          emergencyName: _emergencyName.text.trim(),
          emergencyPhone: _emergencyPhone.text.trim(),
          bloodType: _bloodType,
          allergies: _allergies.text.trim(),
          history: _history.text.trim(),
          notes: _notes.text.trim(),
        );
      }
      if (!mounted) return;
      showSnack(context, _editing ? 'تم حفظ التعديل' : 'تم تسجيل المريض ${saved.mrn}');
      Navigator.pop(context, saved);
    } catch (error) {
      if (mounted) setState(() => _error = describeError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirmDuplicates(List<Patient> duplicates) async {
    final list = duplicates
        .map((p) => '• ${p.name} — ${p.mrn} — ${p.phone.isEmpty ? 'بلا هاتف' : p.phone}')
        .join('\n');
    return confirmAction(
      context,
      title: 'ملفات مشابهة موجودة',
      message: 'وجد النظام ملفات قد تكون لنفس المريض:\n$list\n\nالتسجيل رغم التشابه ينشئ ملفاً جديداً ولا يدمج الملفات. الدمج يتم بمراجعة المالك.',
      confirmLabel: 'تسجيل ملف جديد رغم التشابه',
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final clinical = store.can('encounters', _editing ? 'edit' : 'create');
    return AlertDialog(
      title: Text(_editing ? 'تعديل ملف ${widget.existing!.mrn}' : 'تسجيل مريض جديد'),
      content: SizedBox(
        width: dialogWidth(context, max: 640),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FormSection(
                title: 'الهوية والاتصال',
                children: [
                  SmartTextField(label: 'الاسم الكامل', controller: _name, required: true, enabled: !_busy),
                  SmartTextField(label: 'الاسم باللاتينية', controller: _latinName, enabled: !_busy),
                  SmartTextField(label: 'الاسم المستعار أو الشهرة', controller: _alias, enabled: !_busy),
                  SmartSelect<String>(
                    label: 'الجنس',
                    value: _sex,
                    required: true,
                    enabled: !_busy,
                    items: const [
                      DropdownMenuItem(value: 'male', child: Text('ذكر')),
                      DropdownMenuItem(value: 'female', child: Text('أنثى')),
                    ],
                    onChanged: (v) => setState(() => _sex = v ?? 'male'),
                  ),
                  SmartTextField(label: 'تاريخ الميلاد', controller: _birth, kind: FieldKind.date, hint: 'YYYY-MM-DD', enabled: !_busy),
                  SmartTextField(label: 'الهاتف', controller: _phone, kind: FieldKind.phone, enabled: !_busy),
                  SmartTextField(label: 'البريد الإلكتروني', controller: _email, kind: FieldKind.email, enabled: !_busy),
                  SmartTextField(label: 'الرقم الوطني', controller: _nationalId, enabled: !_busy),
                  SmartTextField(label: 'المهنة', controller: _occupation, enabled: !_busy),
                  SmartTextField(label: 'العنوان', controller: _address, enabled: !_busy),
                  SmartTextField(label: 'اسم جهة الاتصال للطوارئ', controller: _emergencyName, enabled: !_busy),
                  SmartTextField(label: 'هاتف الطوارئ', controller: _emergencyPhone, kind: FieldKind.phone, enabled: !_busy),
                ],
              ),
              if (clinical) ...[
                const SizedBox(height: 14),
                FormSection(
                  title: 'بيانات سريرية',
                  subtitle: 'تظهر للأدوار الطبية فقط ولا تُنسخ للأجهزة بلا نطاق سريري',
                  children: [
                    SmartSelect<String>(
                      label: 'فصيلة الدم',
                      value: _bloodType.isEmpty ? null : _bloodType,
                      enabled: !_busy,
                      items: const ['', 'A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-']
                          .map((v) => DropdownMenuItem(value: v, child: Text(v.isEmpty ? 'غير محددة' : v)))
                          .toList(),
                      onChanged: (v) => setState(() => _bloodType = v ?? ''),
                    ),
                    SmartTextField(label: 'الحساسية', controller: _allergies, enabled: !_busy),
                    SmartTextField(label: 'التاريخ المرضي', controller: _history, kind: FieldKind.multiline, enabled: !_busy),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              SmartTextField(label: 'ملاحظات إدارية', controller: _notes, kind: FieldKind.multiline, enabled: !_busy),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: TextStyle(color: context.tokens.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(_busy ? 'جارٍ الحفظ…' : (_editing ? 'حفظ التعديل' : 'تسجيل المريض')),
        ),
      ],
    );
  }
}
