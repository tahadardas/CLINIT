import 'package:flutter/material.dart';

import '../app.dart';
import '../domain/models.dart';
import '../domain/rules.dart';
import '../storage/clinic_store.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'patient_dossier_page.dart';
import '../ui/adaptive.dart';

class QueuePage extends StatefulWidget {
  const QueuePage({super.key});

  @override
  State<QueuePage> createState() => _QueuePageState();
}

class _QueuePageState extends State<QueuePage> {
  Future<void> _callNext() async {
    final store = AppScope.read(context).store;
    try {
      store.callNextPatient();
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) showSnack(context, describeError(error), error: true);
    }
  }

  Future<void> _registerArrival() async {
    final store = AppScope.read(context).store;
    final today = store.appointments(day: DateTime.now())
        .where((a) => a.status == 'scheduled')
        .toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    if (today.isEmpty) {
      showSnack(context, 'لا مواعيد محجوزة اليوم لتسجيل الوصول', error: true);
      return;
    }
    final res = await showDialog<({String appointmentId, String urgency})>(
      context: context,
      builder: (_) => _CheckInDialog(appointments: today),
    );
    if (res == null || !mounted) return;
    try {
      store.checkInWithUrgency(res.appointmentId, urgency: res.urgency);
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) showSnack(context, describeError(error), error: true);
    }
  }

  Future<void> _transition(String appointmentId, String status, String patientName) async {
    final store = AppScope.read(context).store;
    final label = AppointmentRules.statuses[status] ?? status;
    final ok = await confirmAction(
      context,
      title: 'تحديث حالة',
      message: 'تحويل موعد $patientName إلى «$label».',
      confirmLabel: label,
      destructive: status == 'cancelled',
    );
    if (!ok || !mounted) return;
    try {
      store.updateAppointmentStatus(appointmentId, status);
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) showSnack(context, describeError(error), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final canEdit = store.can('appointments', 'edit');
    final queue = store.waitingQueue;
    final waiting = queue.where((r) => r['status'] == 'waiting').toList();
    final called = queue.where((r) => r['status'] == 'called').toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      children: [
        PageHeader(
          title: 'قاعة الانتظار',
          subtitle: '${waiting.length} بانتظار · ${called.length} تمت مناداتهم',
          actions: [
            if (canEdit) ...[
              OutlinedButton.icon(onPressed: _registerArrival, icon: const Icon(Icons.login), label: const Text('تسجيل وصول')),
              const SizedBox(width: 8),
              FilledButton.icon(onPressed: waiting.isEmpty ? null : _callNext, icon: const Icon(Icons.campaign_outlined), label: const Text('مناداة التالي')),
            ],
          ],
        ),
        if (called.isNotEmpty) ...[
          SectionCard(
            title: 'تمت المناداة',
            subtitle: 'بانتظار الدخول إلى الغرفة',
            child: Column(children: called.map((r) => _queueRow(context, r, canEdit, store)).toList()),
          ),
          const SizedBox(height: 16),
        ],
        SectionCard(
          title: 'قائمة الانتظار',
          subtitle: 'مرتبة حسب وقت الوصول',
          child: waiting.isEmpty
              ? const EmptyState(message: 'لا أحد في الانتظار حالياً', icon: Icons.weekend_outlined)
              : Column(children: waiting.map((r) => _queueRow(context, r, canEdit, store)).toList()),
        ),
      ],
    );
  }

  Widget _queueRow(BuildContext context, Map<String, Object?> r, bool canEdit, ClinicStore store) {
    final t = context.tokens;
    final name = '${r['patient_name'] ?? ''}';
    final chair = '${r['chair'] ?? ''}';
    final doctor = '${r['doctor_name'] ?? ''}';
    final urgency = '${r['urgency'] ?? 'normal'}';
    final status = '${r['status']}';
    final appointmentId = '${r['appointment_id']}';
    final arrivedAt = r['arrived_at'] != null ? DateTime.tryParse('${r['arrived_at']}') : null;
    final appointment = store.appointmentById(appointmentId);
    final next = appointment != null ? (AppointmentRules.allowedTransitions[appointment.status] ?? <String>{}) : <String>{};

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: status == 'called' ? t.infoSoft : t.card,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Icon(
                status == 'called' ? Icons.volume_up_outlined : Icons.hourglass_top_outlined,
                color: status == 'called' ? t.info : t.inkMuted,
                size: 22,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(
                      '$doctor · $chair${arrivedAt != null ? ' · وصل ${DateFmt.time(arrivedAt)}' : ''}',
                      style: TextStyle(color: t.inkMuted, fontSize: 12),
                    ),
                    if (urgency != 'normal' || status == 'called')
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            if (urgency != 'normal')
                              StatusChip(urgency == 'urgent' ? 'عاجل' : 'أولوية', tone: StatusTone.warning, compact: true),
                            if (status == 'called') const StatusChip('تمت المناداة', tone: StatusTone.info, compact: true),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              if (status == 'waiting' && canEdit)
                IconButton(
                  tooltip: 'مناداة هذا المريض',
                  icon: const Icon(Icons.campaign_outlined, color: Color(0xFF0F766E), size: 22),
                  onPressed: () {
                    try {
                      store.database.execute(
                        "UPDATE waiting_queue SET status='called',called_at=? WHERE appointment_id=?",
                        [DateTime.now().toIso8601String(), appointmentId],
                      );
                      setState(() {});
                      showSnack(context, 'تمت مناداة المريض $name 📢');
                    } catch (e) {
                      showSnack(context, describeError(e), error: true);
                    }
                  },
                ),
              if (status == 'called' && appointment != null && store.can('encounters', 'create')) ...[
                const SizedBox(width: 6),
                FilledButton.tonalIcon(
                  onPressed: () {
                    AppScope.read(context).setActivePatient(appointment.patientId);
                    try {
                      store.updateAppointmentStatus(appointmentId, 'in_progress');
                    } catch (_) {}
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => PatientWorkspace(patientId: appointment.patientId, initialTab: 'الزيارات'),
                      ),
                    );
                  },
                  icon: const Icon(Icons.login, size: 16),
                  label: const Text('دخول العيادة', style: TextStyle(fontSize: 12)),
                ),
              ],
              if (appointment != null && store.can('patients', 'view'))
                IconButton(
                  tooltip: 'فتح ملف المريض',
                  icon: const Icon(Icons.folder_open_outlined, size: 22),
                  onPressed: () {
                    AppScope.read(context).setActivePatient(appointment.patientId);
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => PatientWorkspace(patientId: appointment.patientId)),
                    );
                  },
                ),
              if (canEdit && next.isNotEmpty) ...[
                const SizedBox(width: 8),
                PopupMenuButton<String>(
                  tooltip: 'إجراء',
                  icon: const Icon(Icons.more_vert, size: 20),
                  onSelected: (s) => _transition(appointmentId, s, name),
                  itemBuilder: (_) => next
                      .map((s) => PopupMenuItem(value: s, child: Text(AppointmentRules.statuses[s] ?? s)))
                      .toList(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _CheckInDialog extends StatefulWidget {
  const _CheckInDialog({required this.appointments});

  final List<Appointment> appointments;

  @override
  State<_CheckInDialog> createState() => _CheckInDialogState();
}

class _CheckInDialogState extends State<_CheckInDialog> {
  String? _selectedId;
  String _urgency = 'normal';

  @override
  void initState() {
    super.initState();
    _selectedId = widget.appointments.firstOrNull?.id;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('تسجيل وصول مريض وتصنيف الأولوية'),
      content: SizedBox(
        width: dialogWidth(context, max: 480),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('اختر الموعد:', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              SizedBox(
                height: 180,
                child: ListView.builder(
                  itemCount: widget.appointments.length,
                  itemBuilder: (_, i) {
                    final a = widget.appointments[i];
                    final selected = _selectedId == a.id;
                    return ListTile(
                      dense: true,
                      selected: selected,
                      leading: Icon(selected ? Icons.check_circle : Icons.circle_outlined),
                      title: Text(a.patientName),
                      subtitle: LtrText('${DateFmt.time(a.start)} · ${a.doctorName} · ${a.chair}'),
                      onTap: () => setState(() => _selectedId = a.id),
                    );
                  },
                ),
              ),
              const Divider(height: 24),
              Text('مستوى الأولوية في قاعة الانتظار (Triage):', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'normal', label: Text('عادي')),
                  ButtonSegment(value: 'priority', label: Text('أولوية')),
                  ButtonSegment(value: 'urgent', label: Text('عاجل (طوارئ)')),
                ],
                selected: {_urgency},
                onSelectionChanged: (s) => setState(() => _urgency = s.first),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: _selectedId == null
              ? null
              : () => Navigator.pop(context, (appointmentId: _selectedId!, urgency: _urgency)),
          child: const Text('تأكيد الوصول'),
        ),
      ],
    );
  }
}