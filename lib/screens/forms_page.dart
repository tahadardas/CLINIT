import 'package:flutter/material.dart';

import '../app.dart';
import '../clinical/form_engine.dart';
import '../domain/models.dart';
import '../storage/clinic_store.dart';
import '../ui/theme.dart';
import '../ui/adaptive.dart';

/// نماذج طبية ذكية – REQ-INP-005 / REQ-MOD-004
/// مستوحى من: Medplum FHIR Questionnaire + Flutter Form Builder
class FormsPage extends StatefulWidget {
  const FormsPage({super.key});

  @override
  State<FormsPage> createState() => _FormsPageState();
}

class _FormsPageState extends State<FormsPage> {
  String _selectedSpecialty = 'all';

  List<String> _specialties(List<ClinicalFormDefinition> all) {
    final set = <String>{};
    for (final d in all) {
      set.add(d.specialty);
    }
    return set.toList()..sort();
  }

  String _specialtyLabel(String s) => switch (s) {
        'dental' => 'طب الأسنان',
        'general' => 'طب عام',
        'pediatric' => 'طب الأطفال',
        'cardiology' => 'القلب والأوعية',
        'orthopedics' => 'العظام',
        _ => s,
      };

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final tokens = context.tokens;
    final allDefs = store.formDefinitions();
    final specialties = _specialties(allDefs);
    final defs = _selectedSpecialty == 'all'
        ? allDefs
        : allDefs.where((d) => d.specialty == _selectedSpecialty).toList();

    return Scaffold(
      backgroundColor: tokens.canvas,
      appBar: AppBar(
        backgroundColor: tokens.sidebar,
        foregroundColor: Colors.white,
        title: const Text('النماذج الطبية', style: TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'تحديث',
            onPressed: () => setState(() {}),
          ),
        ],
      ),
      body: Directionality(
        textDirection: TextDirection.rtl,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── Filter Bar ──────────────────────────────────────────────
            Container(
              color: tokens.card,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _filterChip('all', 'الكل', tokens),
                    ...specialties.map((s) => _filterChip(s, _specialtyLabel(s), tokens)),
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            // ── Form List ───────────────────────────────────────────────
            Expanded(
              child: defs.isEmpty
                  ? Center(
                      child: Text('لا توجد نماذج متاحة', style: TextStyle(color: tokens.inkMuted)),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: defs.length,
                      itemBuilder: (ctx, i) => _FormCard(def: defs[i]),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filterChip(String value, String label, ClinicTokens tokens) {
    final selected = _selectedSpecialty == value;
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: FilterChip(
        label: Text(label),
        selected: selected,
        selectedColor: tokens.primary.withValues(alpha: 0.2),
        checkmarkColor: tokens.primary,
        onSelected: (_) => setState(() => _selectedSpecialty = value),
      ),
    );
  }
}

// ── Form Definition Card ───────────────────────────────────────────────────────
class _FormCard extends StatelessWidget {
  const _FormCard({required this.def});
  final ClinicalFormDefinition def;

  String _specialtyLabel(String s) => switch (s) {
        'dental' => 'طب الأسنان',
        'general' => 'طب عام',
        'pediatric' => 'طب الأطفال',
        'cardiology' => 'القلب والأوعية',
        _ => s,
      };

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _openFormPicker(context),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: tokens.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.assignment_outlined, color: tokens.primary),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(def.title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: tokens.sidebar.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            _specialtyLabel(def.specialty),
                            style: TextStyle(fontSize: 11, color: tokens.sidebar),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text('v${def.version}', style: TextStyle(fontSize: 11, color: tokens.inkMuted)),
                      ],
                    ),
                    if (def.description.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(def.description, style: TextStyle(fontSize: 12, color: tokens.inkMuted)),
                      ),
                  ],
                ),
              ),
              Icon(Icons.arrow_back_ios_new, size: 16, color: tokens.inkMuted),
            ],
          ),
        ),
      ),
    );
  }

  void _openFormPicker(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (_) => _PatientPickerDialog(def: def),
    );
  }
}

// ── Patient Picker Dialog ──────────────────────────────────────────────────────
class _PatientPickerDialog extends StatefulWidget {
  const _PatientPickerDialog({required this.def});
  final ClinicalFormDefinition def;

  @override
  State<_PatientPickerDialog> createState() => _PatientPickerDialogState();
}

class _PatientPickerDialogState extends State<_PatientPickerDialog> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final tokens = context.tokens;
    final patients = store.patients(search: _search, limit: 30);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text('اختر مريضاً – ${widget.def.title}'),
        content: SizedBox(
          width: dialogWidth(context, max: 400),
          height: 350,
          child: Column(
            children: [
              TextField(
                decoration: const InputDecoration(
                  hintText: 'ابحث عن مريض...',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                  contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                ),
                onChanged: (v) => setState(() => _search = v),
              ),
              const SizedBox(height: 8),
              if (_search.isEmpty && AppScope.of(context).activePatient != null) ...[
                Builder(builder: (ctx) {
                  final ap = AppScope.of(ctx).activePatient!;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      color: tokens.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: tokens.primary.withValues(alpha: 0.3)),
                    ),
                    child: ListTile(
                      dense: true,
                      leading: CircleAvatar(
                        backgroundColor: tokens.primary,
                        foregroundColor: Colors.white,
                        child: const Icon(Icons.star, size: 16),
                      ),
                      title: Text('${ap.name} (المريض المحدد حالياً)', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      subtitle: Text(ap.mrn.isNotEmpty ? 'MRN: ${ap.mrn}' : ap.phone, style: const TextStyle(fontSize: 11)),
                      trailing: const Icon(Icons.arrow_forward_ios, size: 14),
                      onTap: () {
                        Navigator.pop(context);
                        Navigator.push<void>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => FormFillerPage(def: widget.def, patient: ap),
                          ),
                        );
                      },
                    ),
                  );
                }),
                const Divider(height: 8),
              ],
              Expanded(
                child: patients.isEmpty
                    ? const Center(child: Text('لا نتائج'))
                    : ListView.builder(
                        itemCount: patients.length,
                        itemBuilder: (ctx, i) {
                          final p = patients[i];
                          return ListTile(
                            leading: CircleAvatar(
                              backgroundColor: tokens.primary.withValues(alpha: 0.15),
                              child: Text(p.name.isNotEmpty ? p.name[0] : '؟'),
                            ),
                            title: Text(p.name),
                            subtitle: Text(p.mrn.isNotEmpty ? 'MRN: ${p.mrn}' : p.phone),
                            onTap: () {
                              Navigator.pop(context);
                              Navigator.push<void>(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => FormFillerPage(def: widget.def, patient: p),
                                ),
                              );
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        ],
      ),
    );
  }
}

// ── Form Filler Page ───────────────────────────────────────────────────────────
class FormFillerPage extends StatefulWidget {
  const FormFillerPage({super.key, required this.def, required this.patient, this.existingResponse});
  final ClinicalFormDefinition def;
  final Patient patient;
  final ClinicalFormResponse? existingResponse;

  @override
  State<FormFillerPage> createState() => _FormFillerPageState();
}

class _FormFillerPageState extends State<FormFillerPage> {
  final Map<String, dynamic> _answers = {};
  FormSchema? _schema;
  bool _loading = true;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _parseSchema();
    if (widget.existingResponse != null) {
      _answers.addAll(widget.existingResponse!.answers);
    }
  }

  void _parseSchema() {
    try {
      _schema = FormSchema.fromJsonString(widget.def.schemaJson);
      setState(() => _loading = false);
    } catch (e) {
      setState(() {
        _error = 'خطأ في قراءة مخطط النموذج: $e';
        _loading = false;
      });
    }
  }

  Future<void> _save({bool sign = false}) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final store = AppScope.of(context).store;
      final tokens = context.tokens;
      if (widget.existingResponse == null) {
        final resp = store.saveFormResponse(
          formId: widget.def.id,
          patientId: widget.patient.id,
          answers: _answers,
        );
        if (sign) store.signFormResponse(resp.id);
      } else {
        store.updateFormResponse(responseId: widget.existingResponse!.id, answers: _answers);
        if (sign) store.signFormResponse(widget.existingResponse!.id);
      }
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(sign ? 'تم حفظ وتوقيع النموذج ✓' : 'تم حفظ المسودة ✓'),
            backgroundColor: tokens.primary,
          ),
        );
      }
    } catch (e) {
      setState(() => _saving = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('خطأ: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Scaffold(
      backgroundColor: tokens.canvas,
      appBar: AppBar(
        backgroundColor: tokens.sidebar,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.def.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
            Text(widget.patient.name, style: const TextStyle(fontSize: 12, color: Colors.white70)),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!, style: const TextStyle(color: Colors.red)))
              : Directionality(
                  textDirection: TextDirection.rtl,
                  child: Column(
                    children: [
                      Expanded(
                        child: ListView(
                          padding: const EdgeInsets.all(16),
                          children: [
                            for (final section in _schema!.sections) ...[
                              _SectionHeader(title: section.title),
                              const SizedBox(height: 8),
                              for (final item in section.items)
                                if (item.isVisible(_answers))
                                  _FieldWidget(
                                    item: item,
                                    value: _answers[item.id],
                                    onChanged: (v) => setState(() => _answers[item.id] = v),
                                  ),
                              const SizedBox(height: 16),
                            ],
                          ],
                        ),
                      ),
                      // ── Action Bar ─────────────────────────────────────
                      Container(
                        color: tokens.card,
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                        child: Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _saving ? null : () => _save(),
                                icon: const Icon(Icons.save_outlined),
                                label: const Text('حفظ كمسودة'),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: _saving ? null : () => _save(sign: true),
                                icon: _saving
                                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                    : const Icon(Icons.verified_outlined),
                                label: const Text('توقيع وإغلاق'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: tokens.sidebar,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
    );
  }
}

// ── Section Header ─────────────────────────────────────────────────────────────
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: tokens.sidebar,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
    );
  }
}

// ── Dynamic Field Widget ───────────────────────────────────────────────────────
class _FieldWidget extends StatelessWidget {
  const _FieldWidget({required this.item, required this.value, required this.onChanged});
  final FormFieldItem item;
  final dynamic value;
  final ValueChanged<dynamic> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: switch (item.type) {
        FormItemType.boolean => _BoolField(item: item, value: value as bool?, onChanged: onChanged),
        FormItemType.choice => _ChoiceField(item: item, value: value as String?, onChanged: onChanged),
        FormItemType.multiChoice => _MultiChoiceField(item: item, value: value as List<String>?, onChanged: onChanged),
        FormItemType.integer || FormItemType.decimal => _NumberField(item: item, value: value, onChanged: onChanged),
        _ => _TextField(item: item, value: value as String?, onChanged: onChanged),
      },
    );
  }
}

class _BoolField extends StatelessWidget {
  const _BoolField({required this.item, required this.value, required this.onChanged});
  final FormFieldItem item;
  final bool? value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Card(
      margin: EdgeInsets.zero,
      child: SwitchListTile(
        title: Text(item.label, style: const TextStyle(fontSize: 14)),
        subtitle: item.required ? const Text('* مطلوب', style: TextStyle(color: Colors.red, fontSize: 11)) : null,
        value: value ?? false,
        activeThumbColor: tokens.primary,
        onChanged: onChanged,
      ),
    );
  }
}

class _ChoiceField extends StatelessWidget {
  const _ChoiceField({required this.item, required this.value, required this.onChanged});
  final FormFieldItem item;
  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              item.required ? '${item.label} *' : item.label,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: value,
              decoration: const InputDecoration(border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8)),
              hint: const Text('اختر...'),
              items: item.options.map((o) => DropdownMenuItem(value: o, child: Text(o))).toList(),
              onChanged: onChanged,
            ),
          ],
        ),
      ),
    );
  }
}

class _MultiChoiceField extends StatelessWidget {
  const _MultiChoiceField({required this.item, required this.value, required this.onChanged});
  final FormFieldItem item;
  final List<String>? value;
  final ValueChanged<List<String>> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final selected = value ?? <String>[];
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              item.required ? '${item.label} *' : item.label,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: item.options.map((o) {
                final isSelected = selected.contains(o);
                return FilterChip(
                  label: Text(o),
                  selected: isSelected,
                  selectedColor: tokens.primary.withValues(alpha: 0.2),
                  checkmarkColor: tokens.primary,
                  onSelected: (v) {
                    final next = [...selected];
                    if (v) {
                      next.add(o);
                    } else {
                      next.remove(o);
                    }
                    onChanged(next);
                  },
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }
}

class _NumberField extends StatefulWidget {
  const _NumberField({required this.item, required this.value, required this.onChanged});
  final FormFieldItem item;
  final dynamic value;
  final ValueChanged<num?> onChanged;

  @override
  State<_NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<_NumberField> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.value?.toString() ?? '');
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: TextField(
          controller: _ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: widget.item.required ? '${widget.item.label} *' : widget.item.label,
            border: const OutlineInputBorder(),
            helperText: (widget.item.minValue != null || widget.item.maxValue != null)
                ? 'النطاق: ${widget.item.minValue ?? ''}–${widget.item.maxValue ?? ''}'
                : null,
          ),
          onChanged: (v) => widget.onChanged(num.tryParse(v)),
        ),
      ),
    );
  }
}

class _TextField extends StatefulWidget {
  const _TextField({required this.item, required this.value, required this.onChanged});
  final FormFieldItem item;
  final String? value;
  final ValueChanged<String> onChanged;

  @override
  State<_TextField> createState() => _TextFieldState();
}

class _TextFieldState extends State<_TextField> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.value ?? '');
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: TextField(
          controller: _ctrl,
          maxLines: widget.item.type == FormItemType.text ? 2 : 1,
          decoration: InputDecoration(
            labelText: widget.item.required ? '${widget.item.label} *' : widget.item.label,
            border: const OutlineInputBorder(),
          ),
          onChanged: widget.onChanged,
        ),
      ),
    );
  }
}

// ── Patient Form History Screen ────────────────────────────────────────────────
/// Shows all form responses for a given patient, embedded in patient detail view.
class PatientFormsTab extends StatefulWidget {
  const PatientFormsTab({super.key, required this.patientId, required this.patientName});
  final String patientId;
  final String patientName;

  @override
  State<PatientFormsTab> createState() => _PatientFormsTabState();
}

class _PatientFormsTabState extends State<PatientFormsTab> {
  Future<void> _fillForm(BuildContext context) async {
    final store = AppScope.of(context).store;
    final defs = store.formDefinitions().where((d) => d.isActive).toList();
    if (defs.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لا توجد قوالب نماذج طبية نشطة معرّفة')),
      );
      return;
    }
    final chosen = await showDialog<ClinicalFormDefinition>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('اختر النموذج الطبي'),
        content: SizedBox(
          width: dialogWidth(ctx, max: 420),
          child: ListView(
            shrinkWrap: true,
            children: defs.map((d) => ListTile(
              leading: const Icon(Icons.description_outlined, color: Color(0xFF0F766E)),
              title: Text(d.title),
              subtitle: Text(d.description.isNotEmpty ? d.description : d.specialty),
              onTap: () => Navigator.pop(ctx, d),
            )).toList(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
        ],
      ),
    );
    if (chosen == null || !mounted || !context.mounted) return;
    final patient = store.patientById(widget.patientId);
    if (patient == null) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => FormFillerPage(def: chosen, patient: patient)),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openResponse(BuildContext context, ClinicalFormResponse r) async {
    final store = AppScope.of(context).store;
    final patient = store.patientById(widget.patientId);
    if (patient == null) return;
    final def = store.formDefinitions().where((d) => d.id == r.formId).firstOrNull;
    if (def == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر العثور على مخطط هذا النموذج')),
      );
      return;
    }
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => FormFillerPage(def: def, patient: patient, existingResponse: r),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final tokens = context.tokens;
    final responses = store.formResponses(patientId: widget.patientId);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final title = Text(
              'النماذج والتقارير الطبية (${responses.length})',
              style: Theme.of(context).textTheme.titleMedium,
            );
            final button = FilledButton.icon(
              onPressed: () => _fillForm(context),
              icon: const Icon(Icons.note_add_outlined),
              label: const Text('تعبئة نموذج طبي'),
            );
            if (constraints.maxWidth < 480) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  title,
                  if (store.can('encounters', 'create')) ...[
                    const SizedBox(height: 8),
                    button,
                  ],
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: title),
                if (store.can('encounters', 'create')) button,
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        if (responses.isEmpty)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.assignment_outlined, size: 48, color: tokens.inkMuted),
                  const SizedBox(height: 8),
                  Text('لا توجد نماذج مملوءة لهذا المريض', style: TextStyle(color: tokens.inkMuted)),
                  const SizedBox(height: 16),
                  if (store.can('encounters', 'create'))
                    ElevatedButton.icon(
                      onPressed: () => _fillForm(context),
                      icon: const Icon(Icons.add),
                      label: const Text('تعبئة نموذج طبي للمريض'),
                      style: ElevatedButton.styleFrom(backgroundColor: tokens.primary, foregroundColor: Colors.white),
                    ),
                ],
              ),
            ),
          )
        else
          ...responses.map((r) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  onTap: () => _openResponse(context, r),
                  leading: Icon(
                    r.isSigned ? Icons.verified_outlined : Icons.edit_note_outlined,
                    color: r.isSigned ? tokens.primary : tokens.warning,
                  ),
                  title: Text(r.formTitle),
                  subtitle: Text('${r.doctorName} · ${_formatDate(r.createdAt)}'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Chip(
                        label: Text(r.isSigned ? 'موقع' : 'مسودة', style: const TextStyle(fontSize: 11)),
                        backgroundColor: r.isSigned
                            ? tokens.primary.withValues(alpha: 0.15)
                            : tokens.warning.withValues(alpha: 0.15),
                        labelStyle: TextStyle(color: r.isSigned ? tokens.primary : tokens.warning),
                      ),
                      const SizedBox(width: 4),
                      const Icon(Icons.chevron_left, size: 20),
                    ],
                  ),
                ),
              )),
      ],
    );
  }

  String _formatDate(DateTime d) {
    return '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';
  }
}
