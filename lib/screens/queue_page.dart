import 'package:flutter/material.dart';

import '../app.dart';
import '../domain/rules.dart';
import '../storage/clinic_store.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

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
    final picked = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تسجيل وصول مريض'),
        content: SizedBox(
          width: 480,
          height: 360,
          child: ListView.builder(
            itemCount: today.length,
            itemBuilder: (_, i) {
              final a = today[i];
              return ListTile(
                dense: true,
                leading: const Icon(Icons.person_outline),
                title: Text(a.patientName),
                subtitle: LtrText('${DateFmt.time(a.start)} · ${a.doctorName} · ${a.chair}'),
                onTap: () => Navigator.pop(dialogContext, a.id),
              );
            },
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء'))],
      ),
    );
    if (picked == null || !mounted) return;
    try {
      store.updateAppointmentStatus(picked, 'arrived');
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
                  ],
                ),
              ),
              if (urgency != 'normal')
                StatusChip(urgency == 'urgent' ? 'عاجل' : 'أولوية', tone: StatusTone.warning, compact: true),
              if (status == 'called') ...[
                const SizedBox(width: 6),
                const StatusChip('تمت المناداة', tone: StatusTone.info, compact: true),
              ],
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