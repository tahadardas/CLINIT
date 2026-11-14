import 'package:flutter/material.dart';

import '../app.dart';
import '../domain/models.dart';
import '../domain/rules.dart';
import '../storage/clinic_store.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import '../ui/adaptive.dart';
import 'patient_dossier_page.dart';

class SchedulePage extends StatefulWidget {
  const SchedulePage({super.key});

  @override
  State<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends State<SchedulePage> {
  DateTime _day = DateTime.now();
  _CalView _view = _CalView.day;
  String? _doctorFilter;
  String? _chairFilter;

  List<Appointment> _filtered(ClinicStore store) {
    var rows = store.appointments(day: _day);
    if (_doctorFilter != null) rows = rows.where((a) => a.doctorId == _doctorFilter).toList();
    if (_chairFilter != null) rows = rows.where((a) => a.chair == _chairFilter).toList();
    rows.sort((a, b) => a.start.compareTo(b.start));
    return rows;
  }

  void _shift(int delta) {
    setState(() {
      _day = switch (_view) {
        _CalView.day => _day.add(Duration(days: delta)),
        _CalView.week => _day.add(Duration(days: 7 * delta)),
        _CalView.month => DateTime(_day.year, _day.month + delta, 1),
      };
    });
  }

  Future<void> _create() async {
    final created = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AppointmentFormDialog(day: _day),
    );
    if (created == true && mounted) setState(() {});
  }

  Future<void> _reschedule(Appointment a) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => RescheduleDialog(appointment: a),
    );
    if (ok == true && mounted) setState(() {});
  }

  Future<void> _transition(Appointment a, String status) async {
    final store = AppScope.read(context).store;
    final label = AppointmentRules.statuses[status] ?? status;
    final ok = await confirmAction(
      context,
      title: 'تغيير حالة الموعد',
      message: 'تحويل موعد ${a.patientName} إلى «$label».',
      confirmLabel: label,
      destructive: status == 'cancelled' || status == 'no_show',
    );
    if (!ok || !mounted) return;
    try {
      store.updateAppointmentStatus(a.id, status);
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) showSnack(context, describeError(error), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final canCreate = store.can('appointments', 'create');
    final canEdit = store.can('appointments', 'edit');
    final practitioners = store.practitioners;
    final chairs = store.chairs;
    final rows = _filtered(store);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      children: [
        PageHeader(
          title: 'التقويم',
          subtitle: '${rows.length} موعد · ${DateFmt.arabicDateWithDay(_day)}',
          actions: [
            if (canCreate)
              FilledButton.icon(onPressed: _create, icon: const Icon(Icons.add), label: const Text('موعد جديد')),
          ],
        ),
        SectionCard(
          title: 'التصفية والعرض',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconButton(onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_right), tooltip: 'السابق'),
                  Expanded(
                    child: Center(
                      child: Text(
                        switch (_view) {
                          _CalView.day => DateFmt.arabicDateWithDay(_day),
                          _CalView.week => 'أسبوع ${DateFmt.arabicDate(_weekStart(_day))}',
                          _CalView.month => '${DateFmt.arabicMonths[(_day.month - 1).clamp(0, 11)]} ${_day.year}',
                        },
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ),
                  IconButton(onPressed: () => _shift(1), icon: const Icon(Icons.chevron_left), tooltip: 'التالي'),
                  TextButton(onPressed: () => setState(() => _day = DateTime.now()), child: const Text('اليوم')),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  SegmentedButton<_CalView>(
                    segments: const [
                      ButtonSegment(value: _CalView.day, label: Text('يوم')),
                      ButtonSegment(value: _CalView.week, label: Text('أسبوع')),
                      ButtonSegment(value: _CalView.month, label: Text('شهر')),
                    ],
                    selected: {_view},
                    onSelectionChanged: (s) => setState(() => _view = s.first),
                  ),
                  SizedBox(
                    width: fieldWidth(context, 200),
                    child: SmartSelect<String>(
                      label: 'الطبيب',
                      value: _doctorFilter,
                      items: [
                        const DropdownMenuItem(value: null, child: Text('الكل')),
                        ...practitioners.map((u) => DropdownMenuItem(value: u.id, child: Text(u.name))),
                      ],
                      onChanged: (v) => setState(() => _doctorFilter = v),
                    ),
                  ),
                  SizedBox(
                    width: fieldWidth(context, 180),
                    child: SmartSelect<String>(
                      label: 'الكرسي',
                      value: _chairFilter,
                      items: [
                        const DropdownMenuItem(value: null, child: Text('الكل')),
                        ...chairs.map((c) => DropdownMenuItem(value: '${c['name']}', child: Text('${c['name']}'))),
                      ],
                      onChanged: (v) => setState(() => _chairFilter = v),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (_view == _CalView.month)
          _MonthGrid(day: _day, store: store, onDayTap: (d) => setState(() { _day = d; _view = _CalView.day; }))
        else if (_view == _CalView.week)
          _WeekList(start: _weekStart(_day), store: store, doctorFilter: _doctorFilter, chairFilter: _chairFilter, canEdit: canEdit, onTransition: _transition, onReschedule: _reschedule)
        else
          SectionCard(
            title: 'مواعيد اليوم',
            child: rows.isEmpty
                ? const EmptyState(message: 'لا مواعيد في هذا اليوم', icon: Icons.event_busy_outlined)
                : Column(
                    children: rows.map((a) => _AppointmentTile(
                      appointment: a,
                      canEdit: canEdit,
                      onTransition: (s) => _transition(a, s),
                      onReschedule: () => _reschedule(a),
                    )).toList(),
                  ),
          ),
      ],
    );
  }
}

enum _CalView { day, week, month }

DateTime _weekStart(DateTime d) => d.subtract(Duration(days: d.weekday % 7));

class _AppointmentTile extends StatelessWidget {
  const _AppointmentTile({required this.appointment, required this.canEdit, required this.onTransition, required this.onReschedule});

  final Appointment appointment;
  final bool canEdit;
  final ValueChanged<String> onTransition;
  final VoidCallback onReschedule;

  @override
  Widget build(BuildContext context) {
    final a = appointment;
    final t = context.tokens;
    final tone = switch (a.status) {
      'scheduled' => StatusTone.info,
      'arrived' => StatusTone.pending,
      'in_progress' => StatusTone.warning,
      'completed' => StatusTone.success,
      _ => StatusTone.neutral,
    };
    final next = AppointmentRules.allowedTransitions[a.status] ?? <String>{};
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: t.card,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: canEdit && next.isNotEmpty ? () => _showActions(context, next) : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 620;
                return Row(
                  children: [
                    SizedBox(
                      width: fieldWidth(context, 85),
                      child: LtrText('${DateFmt.time(a.start)}–${DateFmt.time(a.end)}', style: TextStyle(color: t.inkMuted, fontSize: 13)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            a.patientName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            '${a.doctorName.isEmpty ? 'بدون طبيب' : a.doctorName}${a.chair.isEmpty ? '' : ' · ${a.chair}'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: t.inkMuted, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    if (a.isPendingCommit) ...[
                      const StatusChip('معلق', tone: StatusTone.pending, compact: true),
                      const SizedBox(width: 4),
                    ],
                    StatusChip(a.statusLabel, tone: tone, compact: true),
                    if (isWide) ...[
                      if (a.status == 'scheduled' && canEdit) ...[
                        const SizedBox(width: 4),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            visualDensity: VisualDensity.compact,
                          ),
                          icon: const Icon(Icons.login, size: 16, color: Color(0xFF0F766E)),
                          label: const Text('تسجيل وصول', style: TextStyle(fontSize: 11, color: Color(0xFF0F766E))),
                          onPressed: () => onTransition('arrived'),
                        ),
                      ],
                      IconButton(
                        tooltip: 'ملف المريض',
                        icon: const Icon(Icons.folder_open_outlined, size: 18),
                        onPressed: () {
                          AppScope.read(context).setActivePatient(a.patientId);
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(builder: (_) => PatientWorkspace(patientId: a.patientId)),
                          );
                        },
                      ),
                    ],
                    if (canEdit && next.isNotEmpty) ...[
                      const SizedBox(width: 4),
                      PopupMenuButton<String>(
                        tooltip: 'إجراءات',
                        icon: const Icon(Icons.more_vert, size: 20),
                        onSelected: (v) {
                          if (v == '_reschedule') {
                            onReschedule();
                          } else if (v == '_dossier') {
                            AppScope.read(context).setActivePatient(a.patientId);
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(builder: (_) => PatientWorkspace(patientId: a.patientId)),
                            );
                          } else {
                            onTransition(v);
                          }
                        },
                        itemBuilder: (_) => [
                          if (!isWide) ...[
                            const PopupMenuItem(
                              value: '_dossier',
                              child: Row(
                                children: [
                                  Icon(Icons.folder_open, size: 18, color: Color(0xFF0F766E)),
                                  SizedBox(width: 8),
                                  Text('ملف المريض'),
                                ],
                              ),
                            ),
                            const PopupMenuDivider(),
                          ],
                          ...next.map((s) => PopupMenuItem(value: s, child: Text(AppointmentRules.statuses[s] ?? s))),
                          const PopupMenuDivider(),
                          const PopupMenuItem(value: '_reschedule', child: Text('إعادة جدولة')),
                        ],
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  void _showActions(BuildContext context, Set<String> next) {
    showModalBottomSheet<void>(
      context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.folder_open_outlined, color: Color(0xFF0F766E)),
              title: const Text('فتح ملف المريض'),
              onTap: () {
                Navigator.pop(context);
                AppScope.read(context).setActivePatient(appointment.patientId);
                Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => PatientWorkspace(patientId: appointment.patientId)),
                );
              },
            ),
            for (final s in next)
              ListTile(
                leading: const Icon(Icons.swap_horiz),
                title: Text(AppointmentRules.statuses[s] ?? s),
                onTap: () { Navigator.pop(context); onTransition(s); },
              ),
            ListTile(
              leading: const Icon(Icons.edit_calendar),
              title: const Text('إعادة جدولة'),
              onTap: () { Navigator.pop(context); onReschedule(); },
            ),
          ],
        ),
      ),
    );
  }
}

class _WeekList extends StatelessWidget {
  const _WeekList({required this.start, required this.store, this.doctorFilter, this.chairFilter, required this.canEdit, required this.onTransition, required this.onReschedule});

  final DateTime start;
  final ClinicStore store;
  final String? doctorFilter;
  final String? chairFilter;
  final bool canEdit;
  final Future<void> Function(Appointment, String) onTransition;
  final Future<void> Function(Appointment) onReschedule;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < 7; i++) ...[
          _daySection(context, start.add(Duration(days: i))),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _daySection(BuildContext context, DateTime day) {
    var rows = store.appointments(day: day);
    if (doctorFilter != null) rows = rows.where((a) => a.doctorId == doctorFilter).toList();
    if (chairFilter != null) rows = rows.where((a) => a.chair == chairFilter).toList();
    rows.sort((a, b) => a.start.compareTo(b.start));
    final isToday = DateFmt.date(day) == DateFmt.date(DateTime.now());
    return SectionCard(
      title: '${_weekdayName(day.weekday)} ${DateFmt.date(day)}',
      subtitle: '${rows.length} موعد${isToday ? ' · اليوم' : ''}',
      child: rows.isEmpty
          ? Text('لا مواعيد', style: TextStyle(color: context.tokens.inkMuted))
          : Column(
              children: rows.map((a) => _AppointmentTile(
                appointment: a,
                canEdit: canEdit,
                onTransition: (s) => onTransition(a, s),
                onReschedule: () => onReschedule(a),
              )).toList(),
            ),
    );
  }

  static String _weekdayName(int wd) => switch (wd) {
    1 => 'الاثنين', 2 => 'الثلاثاء', 3 => 'الأربعاء', 4 => 'الخميس',
    5 => 'الجمعة', 6 => 'السبت', 7 => 'الأحد', _ => '',
  };
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({required this.day, required this.store, required this.onDayTap});

  final DateTime day;
  final ClinicStore store;
  final ValueChanged<DateTime> onDayTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final first = DateTime(day.year, day.month, 1);
    final daysInMonth = DateTime(day.year, day.month + 1, 0).day;
    final leadBlanks = first.weekday % 7;
    final today = DateFmt.date(DateTime.now());
    return SectionCard(
      title: 'شهر ${day.year}-${day.month.toString().padLeft(2, '0')}',
      child: Column(
        children: [
          Row(
            children: ['أحد', 'اثنين', 'ثلاثاء', 'أربعاء', 'خميس', 'جمعة', 'سبت']
                .map((d) => Expanded(child: Center(child: Text(d, style: TextStyle(color: t.inkMuted, fontSize: 12)))))
                .toList(),
          ),
          const SizedBox(height: 6),
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 1.4,
            children: [
              for (var i = 0; i < leadBlanks; i++) const SizedBox.shrink(),
              for (var d = 1; d <= daysInMonth; d++)
                _dayCell(context, DateTime(day.year, day.month, d), today),
            ],
          ),
        ],
      ),
    );
  }

  Widget _dayCell(BuildContext context, DateTime date, String today) {
    final t = context.tokens;
    final count = store.appointments(day: date).length;
    final isToday = DateFmt.date(date) == today;
    return InkWell(
      onTap: () => onDayTap(date),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        decoration: BoxDecoration(
          color: isToday ? t.selection : null,
          borderRadius: BorderRadius.circular(8),
          border: isToday ? Border.all(color: t.primary, width: 1.5) : null,
        ),
        alignment: Alignment.center,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('${date.day}', style: TextStyle(fontWeight: isToday ? FontWeight.w700 : FontWeight.w400, color: t.ink)),
            if (count > 0)
              Text('$count', style: TextStyle(fontSize: 11, color: t.primary, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

class AppointmentFormDialog extends StatefulWidget {
  const AppointmentFormDialog({super.key, required this.day, this.initialPatient});

  final DateTime day;

  /// When set (booking from inside a patient file) the patient is fixed and the
  /// search/selection controls are not shown.
  final Patient? initialPatient;

  @override
  State<AppointmentFormDialog> createState() => _AppointmentFormDialogState();
}

class _AppointmentFormDialogState extends State<AppointmentFormDialog> {
  final _search = TextEditingController();
  final _reason = TextEditingController();
  String? _patientId;
  String? _doctorId;
  String? _chair;
  late DateTime _date;
  TimeOfDay _start = const TimeOfDay(hour: 9, minute: 0);
  int _duration = 30;
  int _repeatWeeks = 0;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _date = widget.day;
    _patientId = widget.initialPatient?.id;
  }

  @override
  void dispose() {
    _search.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final store = AppScope.read(context).store;
    if (_patientId == null) { setState(() => _error = 'اختر المريض'); return; }
    if (_doctorId == null) { setState(() => _error = 'اختر الطبيب'); return; }
    if (_chair == null || _chair!.isEmpty) { setState(() => _error = 'اختر الكرسي'); return; }
    final start = DateTime(_date.year, _date.month, _date.day, _start.hour, _start.minute);
    final end = start.add(Duration(minutes: _duration));
    setState(() { _busy = true; _error = null; });
    try {
      store.addAppointment(
        patientId: _patientId!,
        doctorId: _doctorId!,
        chair: _chair!,
        start: start,
        end: end,
        reason: _reason.text.trim(),
        repeatWeeks: _repeatWeeks,
      );
      if (!mounted) return;
      showSnack(context, 'تم حجز الموعد');
      Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _error = describeError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final practitioners = store.practitioners;
    final chairs = store.chairs;
    final patients = widget.initialPatient != null ? const <Patient>[] : store.patients(search: _search.text, limit: 20);
    return AlertDialog(
      title: const Text('حجز موعد جديد'),
      content: SizedBox(
        width: dialogWidth(context, max: 560),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.initialPatient != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.person_outline),
                  title: Text(widget.initialPatient!.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: LtrText('${widget.initialPatient!.mrn} · ${widget.initialPatient!.phone}'),
                  trailing: const Icon(Icons.lock_outline, size: 18),
                )
              else ...[
              SmartTextField(
                  label: 'بحث عن مريض',
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  hint: 'اسم، هاتف أو رقم ملف',
                ),
                const SizedBox(height: 8),
                if (patients.isNotEmpty)
                  SizedBox(
                    height: 140,
                    child: ListView.builder(
                      itemCount: patients.length,
                      itemBuilder: (_, i) {
                        final p = patients[i];
                        final selected = _patientId == p.id;
                        return ListTile(
                          dense: true,
                          selected: selected,
                          leading: Icon(selected ? Icons.check_circle : Icons.circle_outlined, size: 20),
                          onTap: () => setState(() => _patientId = p.id),
                          title: Text(p.name),
                          subtitle: LtrText('${p.mrn} · ${p.phone}'),
                        );
                      },
                    ),
                  ),
              ],
              const SizedBox(height: 12),
              SmartSelect<String>(
                label: 'الطبيب',
                value: _doctorId,
                required: true,
                items: practitioners.map((u) => DropdownMenuItem(value: u.id, child: Text(u.name))).toList(),
                onChanged: (v) => setState(() => _doctorId = v),
              ),
              const SizedBox(height: 12),
              SmartSelect<String>(
                label: 'الكرسي',
                value: _chair,
                required: true,
                items: chairs.map((c) => DropdownMenuItem(value: '${c['name']}', child: Text('${c['name']}'))).toList(),
                onChanged: (v) => setState(() => _chair = v),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _date,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2100),
                        );
                        if (picked != null) setState(() => _date = picked);
                      },
                      icon: const Icon(Icons.calendar_today, size: 18),
                      label: Text(DateFmt.arabicDateWithDay(_date)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : () async {
                        final picked = await showTimePicker(context: context, initialTime: _start);
                        if (picked != null) setState(() => _start = picked);
                      },
                      icon: const Icon(Icons.access_time, size: 18),
                      label: LtrText('${_start.hour.toString().padLeft(2, '0')}:${_start.minute.toString().padLeft(2, '0')}'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SmartSelect<int>(
                label: 'المدة (دقيقة)',
                value: _duration,
                items: [15, 20, 30, 45, 60, 90, 120].map((m) => DropdownMenuItem(value: m, child: Text('$m'))).toList(),
                onChanged: (v) => setState(() => _duration = v ?? 30),
              ),
              const SizedBox(height: 12),
              SmartSelect<int>(
                label: 'التكرار الدوري (جدولة متكررة)',
                value: _repeatWeeks,
                items: const [
                  DropdownMenuItem(value: 0, child: Text('لا يتكرر (موعد واحد)')),
                  DropdownMenuItem(value: 1, child: Text('يتكرر أسبوعياً (موعدان)')),
                  DropdownMenuItem(value: 2, child: Text('يتكرر لـ 3 أسابيع (3 مواعيد)')),
                  DropdownMenuItem(value: 3, child: Text('يتكرر لـ 4 أسابيع (4 مواعيد)')),
                  DropdownMenuItem(value: 4, child: Text('يتكرر لـ 5 أسابيع (5 مواعيد)')),
                ],
                onChanged: (v) => setState(() => _repeatWeeks = v ?? 0),
              ),
              const SizedBox(height: 12),
              SmartTextField(label: 'سبب الزيارة', controller: _reason, enabled: !_busy),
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
        FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'جارٍ الحجز…' : 'حجز الموعد')),
      ],
    );
  }
}

class RescheduleDialog extends StatefulWidget {
  const RescheduleDialog({super.key, required this.appointment});

  final Appointment appointment;

  @override
  State<RescheduleDialog> createState() => _RescheduleDialogState();
}

class _RescheduleDialogState extends State<RescheduleDialog> {
  late DateTime _date;
  late TimeOfDay _start;
  String? _error;

  @override
  void initState() {
    super.initState();
    _date = widget.appointment.start;
    _start = TimeOfDay.fromDateTime(widget.appointment.start);
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.appointment;
    final minutes = a.duration.inMinutes;
    return AlertDialog(
      title: Text('إعادة جدولة — ${a.patientName}'),
      content: SizedBox(
        width: dialogWidth(context, max: 400),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('المدة الحالية: $minutes دقيقة · ${a.doctorName} · ${a.chair}'),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: () async {
                final picked = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2020), lastDate: DateTime(2100));
                if (picked != null) setState(() => _date = picked);
              },
              icon: const Icon(Icons.calendar_today, size: 18),
              label: Text(DateFmt.arabicDateWithDay(_date)),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () async {
                final picked = await showTimePicker(context: context, initialTime: _start);
                if (picked != null) setState(() => _start = picked);
              },
              icon: const Icon(Icons.access_time, size: 18),
              label: LtrText('${_start.hour.toString().padLeft(2, '0')}:${_start.minute.toString().padLeft(2, '0')}'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: context.tokens.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: () {
            final store = AppScope.read(context).store;
            final start = DateTime(_date.year, _date.month, _date.day, _start.hour, _start.minute);
            final end = start.add(Duration(minutes: minutes));
            try {
              store.rescheduleAppointment(a.id, start, end);
              Navigator.pop(context, true);
            } catch (error) {
              setState(() => _error = describeError(error));
            }
          },
          child: const Text('حفظ الموعد الجديد'),
        ),
      ],
    );
  }
}