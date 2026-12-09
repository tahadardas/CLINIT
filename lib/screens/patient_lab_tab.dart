import 'package:flutter/material.dart';

import '../app.dart';
import '../domain/models.dart';
import '../domain/rules.dart';
import '../storage/clinic_store.dart';
import '../ui/adaptive.dart';
import '../ui/patient_context.dart';
import '../ui/widgets.dart';

/// Dental lab work for one patient, using the existing `dental_lab_orders` table and
/// ClinicStore lab functions. New orders are linked to the patient, a tooth and
/// (optionally) a treatment procedure; progress is tracked sent → in progress →
/// received → fitted.
class PatientLabTab extends StatefulWidget {
  const PatientLabTab({super.key, required this.patient});

  final Patient patient;

  @override
  State<PatientLabTab> createState() => _PatientLabTabState();
}

class _PatientLabTabState extends State<PatientLabTab> {
  Future<void> _newOrder() async {
    final ctx = PatientContextScope.maybeOf(context);
    final created = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => LabOrderFormDialog(patient: widget.patient, initialTooth: ctx?.selectedTooth, initialProcedureId: ctx?.selectedProcedureId),
    );
    if (created == true && mounted) setState(() {});
  }

  void _advance(DentalLabOrder o, String status) {
    final store = AppScope.read(context).store;
    try {
      store.updateDentalLabOrderStatus(o.id, status, receivedAt: status == 'received' ? DateTime.now() : null);
      setState(() {});
      showSnack(context, 'تم تحديث حالة طلب المخبر');
    } catch (e) {
      showSnack(context, describeError(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final canEdit = store.can('dental', 'edit');
    final orders = store.dentalLabOrders(patientId: widget.patient.id);
    final ctx = PatientContextScope.maybeOf(context);
    return SectionCard(
      title: 'المخبر',
      subtitle: '${orders.length} طلب',
      actions: [
        if (canEdit)
          FilledButton.icon(
            onPressed: _newOrder,
            icon: const Icon(Icons.add),
            label: Text(ctx?.selectedTooth == null ? 'طلب مخبري جديد' : 'طلب مخبري للسن ${ctx!.selectedTooth}'),
          ),
      ],
      child: orders.isEmpty
          ? const EmptyState(message: 'لا طلبات مخبرية لهذا المريض', icon: Icons.biotech_outlined)
          : Column(
              children: [
                for (final o in orders)
                  Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text('سن ${o.tooth} — ${o.workType}', style: const TextStyle(fontWeight: FontWeight.w700)),
                              StatusChip(o.statusLabel, tone: _tone(o.status), compact: true),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 16,
                            runSpacing: 4,
                            children: [
                              Text('المخبر: ${o.labName}'),
                              if (o.shade.isNotEmpty) Text('اللون: ${o.shade}'),
                              Text('الأجرة: ${MoneyRules.format(o.costMinor, currency: store.currency)}'),
                              Text('أُرسل: ${DateFmt.smart(o.sentAt)}'),
                              if (o.expectedAt != null) Text('المتوقع: ${DateFmt.smart(o.expectedAt!)}'),
                              if (o.receivedAt != null) Text('استُلم: ${DateFmt.smart(o.receivedAt!)}'),
                            ],
                          ),
                          if (o.notes.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(o.notes)),
                          if (canEdit && o.status != 'fitted' && o.status != 'cancelled')
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  if (o.status == 'sent')
                                    OutlinedButton.icon(
                                      onPressed: () => _advance(o, 'in_progress'),
                                      icon: const Icon(Icons.build_circle_outlined, size: 18),
                                      label: const Text('قيد التصنيع'),
                                    ),
                                  if (o.status == 'sent' || o.status == 'in_progress')
                                    FilledButton.icon(
                                      onPressed: () => _advance(o, 'received'),
                                      icon: const Icon(Icons.inventory_2_outlined, size: 18),
                                      label: const Text('تم الاستلام'),
                                    ),
                                  if (o.status == 'received')
                                    FilledButton.icon(
                                      onPressed: () => _advance(o, 'fitted'),
                                      icon: const Icon(Icons.check_circle_outline, size: 18),
                                      label: const Text('تم التركيب'),
                                    ),
                                  TextButton.icon(
                                    onPressed: () => _advance(o, 'cancelled'),
                                    icon: const Icon(Icons.cancel_outlined, size: 18),
                                    label: const Text('إلغاء'),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  StatusTone _tone(String status) => switch (status) {
        'fitted' => StatusTone.success,
        'received' => StatusTone.info,
        'cancelled' => StatusTone.neutral,
        _ => StatusTone.pending,
      };
}

/// New lab order for a known patient: tooth and treatment come from the patient's own
/// chart (no patient picker), and are pre-filled from the shared PatientContext.
class LabOrderFormDialog extends StatefulWidget {
  const LabOrderFormDialog({super.key, required this.patient, this.initialTooth, this.initialProcedureId});

  final Patient patient;
  final int? initialTooth;
  final String? initialProcedureId;

  @override
  State<LabOrderFormDialog> createState() => _LabOrderFormDialogState();
}

class _LabOrderFormDialogState extends State<LabOrderFormDialog> {
  final _lab = TextEditingController();
  final _work = TextEditingController();
  final _shade = TextEditingController();
  final _cost = TextEditingController(text: '0');
  final _notes = TextEditingController();
  int? _tooth;
  String? _procedureId;
  DateTime? _expected;
  String? _error;
  bool _busy = false;

  static final List<int> _teeth = [
    for (final q in [1, 2, 3, 4]) for (var n = 1; n <= 8; n++) q * 10 + n,
    for (final q in [5, 6, 7, 8]) for (var n = 1; n <= 5; n++) q * 10 + n,
  ];

  @override
  void initState() {
    super.initState();
    _tooth = widget.initialTooth;
    _procedureId = widget.initialProcedureId;
  }

  @override
  void dispose() {
    for (final c in [_lab, _work, _shade, _cost, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  void _submit() {
    final store = AppScope.read(context).store;
    if (_tooth == null) {
      setState(() => _error = 'اختر السن');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      store.addDentalLabOrder(
        patientId: widget.patient.id,
        tooth: _tooth!,
        procedureId: _procedureId ?? '',
        labName: _lab.text,
        workType: _work.text,
        shade: _shade.text,
        notes: _notes.text,
        costMinor: MoneyRules.tryParseMinor(_cost.text) ?? 0,
        expectedAt: _expected,
      );
      Navigator.pop(context, true);
    } catch (e) {
      setState(() {
        _busy = false;
        _error = describeError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final procedures = _tooth == null
        ? const <DentalProcedure>[]
        : store.procedures(widget.patient.id).where((p) => p.tooth == _tooth && p.status != 'cancelled').toList();
    if (_procedureId != null && procedures.every((p) => p.id != _procedureId)) _procedureId = null;
    return AlertDialog(
      scrollable: true,
      title: Text('طلب مخبري — ${widget.patient.name}', style: const TextStyle(fontSize: 16)),
      content: SizedBox(
        width: dialogWidth(context, max: 480),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SmartSelect<int>(
              label: 'السن',
              value: _tooth,
              required: true,
              items: _teeth.map((t) => DropdownMenuItem(value: t, child: LtrText('$t'))).toList(),
              onChanged: (v) => setState(() => _tooth = v),
            ),
            const SizedBox(height: 12),
            SmartSelect<String>(
              label: 'الإجراء العلاجي المرتبط',
              value: _procedureId,
              items: procedures.map((p) => DropdownMenuItem(value: p.id, child: Text(p.procedureName, overflow: TextOverflow.ellipsis))).toList(),
              onChanged: (v) => setState(() => _procedureId = v),
              helper: _tooth == null ? 'اختر السن أولاً' : (procedures.isEmpty ? 'لا إجراءات لهذا السن' : null),
            ),
            const SizedBox(height: 12),
            SmartTextField(label: 'اسم المخبر', controller: _lab, enabled: !_busy),
            const SizedBox(height: 12),
            SmartTextField(label: 'نوع العمل (تاج، جسر…)', controller: _work, enabled: !_busy),
            const SizedBox(height: 12),
            SmartTextField(label: 'اللون', controller: _shade, enabled: !_busy),
            const SizedBox(height: 12),
            SmartTextField(label: 'أجرة المخبر', controller: _cost, kind: FieldKind.money, enabled: !_busy),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _expected ?? DateTime.now().add(const Duration(days: 7)),
                        firstDate: DateTime.now().subtract(const Duration(days: 1)),
                        lastDate: DateTime(2100),
                      );
                      if (picked != null) setState(() => _expected = picked);
                    },
              icon: const Icon(Icons.event_outlined, size: 18),
              label: Text(_expected == null ? 'تاريخ الاستلام المتوقع' : DateFmt.arabicDateWithDay(_expected!)),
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
              ].map((p) => ActionChip(
                label: Text(p.$1, style: const TextStyle(fontSize: 10)),
                onPressed: _busy ? null : () => setState(() => _expected = DateTime.now().add(Duration(days: p.$2))),
              )).toList(),
            ),
            const SizedBox(height: 12),
            SmartTextField(label: 'ملاحظات', controller: _notes, kind: FieldKind.multiline, enabled: !_busy),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'جارٍ الحفظ…' : 'إرسال للمخبر')),
      ],
    );
  }
}
