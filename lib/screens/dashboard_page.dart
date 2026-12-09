import 'package:flutter/material.dart';

import '../app.dart';
import '../domain/models.dart';
import '../domain/rules.dart';
import '../storage/clinic_store.dart';
import '../ui/charts.dart';
import '../ui/routes.dart';
import '../ui/sync_status.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import '../ui/adaptive.dart';

/// Role-aware landing page. Every block is gated by the same permission key the
/// store enforces, so a receptionist never sees profit figures.
class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final store = controller.store;
    try {
      final stats = store.dashboardStats();
      final today = DateTime.now();
      final appointments = store.can('appointments', 'view')
          ? store.appointments(day: today).reversed.toList()
          : const <Appointment>[];
      final queue = store.can('appointments', 'view') ? store.waitingQueue : const <Map<String, Object?>>[];
      final series = store.can('billing', 'view') ? store.collectionSeries(days: 14) : const <({String label, int value})>[];
      final conflicts = store.can('licensing', 'view') ? store.syncConflicts() : const <SyncConflict>[];
      final backups = store.can('backup', 'view') ? store.backupRuns.take(4).toList() : const <BackupRun>[];
      final report = store.dailyReport(today);

      return LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 1100;
          final main = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: 'لوحة المعلومات',
                subtitle: '${DateFmt.arabicDateWithDay(today)} · ${store.currentUser?.roleLabel ?? ''}',
                actions: [
                  _quickAction(context, '/patients', 'مريض جديد', Icons.person_add_alt_outlined),
                  _quickAction(context, '/schedule', 'موعد جديد', Icons.event_available_outlined),
                  _quickAction(context, '/billing', 'فاتورة جديدة', Icons.receipt_long_outlined),
                ].whereType<Widget>().toList(),
              ),
              _StatGrid(stats: stats, canSeeFinance: store.can('billing', 'view')),
              const SizedBox(height: 16),
              _TodayAppointments(appointments: appointments),
              const SizedBox(height: 16),
              _WaitingQueue(queue: queue),
              if (store.can('billing', 'view')) ...[
                const SizedBox(height: 16),
                SectionCard(
                  title: 'التحصيل — آخر 14 يوماً',
                  subtitle: 'المبالغ بوحدات العملة الصغرى، معروضة بمنزلتين عشريتين',
                  child: BarSeriesChart(points: series, money: true, currency: store.currency),
                ),
              ],
            ],
          );
          final side = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _DailySummary(report: report, currency: store.currency, canSeeFinance: store.can('billing', 'view')),
              const SizedBox(height: 16),
              _SyncHealth(conflicts: conflicts),
              if (store.can('backup', 'view')) ...[
                const SizedBox(height: 16),
                _BackupHealth(runs: backups),
              ],
            ],
          );
          return SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 7, child: main),
                      const SizedBox(width: 16),
                      Expanded(flex: 4, child: side),
                    ],
                  )
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [main, const SizedBox(height: 16), side]),
          );
        },
      );
    } catch (error) {
      return ErrorView(message: describeError(error));
    }
  }

  Widget? _quickAction(BuildContext context, String routeId, String label, IconData icon) {
    final controller = AppScope.read(context);
    final route = findRoute(routeId);
    if (route == null || !route.visibleTo(controller)) return null;
    return FilledButton.tonalIcon(
      onPressed: () => controller.openRoute(routeId),
      icon: Icon(icon, size: 18),
      label: Text(label),
    );
  }
}

class _StatGrid extends StatelessWidget {
  const _StatGrid({required this.stats, required this.canSeeFinance});

  final DashboardStats stats;
  final bool canSeeFinance;

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.read(context);
    final cards = <Widget>[
      StatCard(
        label: 'المرضى النشطون',
        value: Text('${stats.patients}'),
        icon: Icons.people_alt_outlined,
        onTap: findRoute('/patients')?.visibleTo(controller) ?? false ? () => controller.openRoute('/patients') : null,
      ),
      StatCard(
        label: 'مواعيد اليوم',
        value: Text('${stats.todayAppointments}'),
        icon: Icons.event_outlined,
        tone: StatusTone.info,
      ),
      StatCard(
        label: 'في الانتظار',
        value: Text('${stats.waiting}'),
        icon: Icons.hourglass_empty_outlined,
        tone: stats.waiting > 0 ? StatusTone.warning : StatusTone.neutral,
      ),
      if (canSeeFinance) ...[
        StatCard(
          label: 'مستحقات غير مدفوعة',
          value: MoneyText(stats.outstandingMinor, currency: controller.store.currency, emphasize: true),
          icon: Icons.account_balance_wallet_outlined,
          tone: stats.outstandingMinor > 0 ? StatusTone.warning : StatusTone.success,
        ),
        StatCard(
          label: 'تحصيل اليوم',
          value: MoneyText(stats.collectedTodayMinor, currency: controller.store.currency, emphasize: true),
          icon: Icons.payments_outlined,
          tone: StatusTone.success,
        ),
      ],
      StatCard(
        label: 'عمليات بانتظار الإرسال',
        value: Text('${stats.pendingOps}'),
        icon: Icons.outbox_outlined,
        tone: stats.pendingOps > 0 ? StatusTone.pending : StatusTone.success,
      ),
      StatCard(
        label: 'تعارضات مفتوحة',
        value: Text('${stats.conflicts}'),
        icon: Icons.call_split_outlined,
        tone: stats.conflicts > 0 ? StatusTone.error : StatusTone.success,
        onTap: stats.conflicts > 0 ? () => showSyncPanel(context) : null,
      ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 1000 ? 4 : (constraints.maxWidth >= 560 ? 2 : 1);
        const gap = 12.0;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [for (final card in cards) SizedBox(width: width, child: card)],
        );
      },
    );
  }
}

class _TodayAppointments extends StatelessWidget {
  const _TodayAppointments({required this.appointments});

  final List<Appointment> appointments;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return SectionCard(
      title: 'مواعيد اليوم',
      subtitle: '${appointments.length} موعد',
      child: appointments.isEmpty
          ? const EmptyState(message: 'لا توجد مواعيد اليوم', icon: Icons.event_busy_outlined)
          : Column(
              children: [
                for (final appointment in appointments.take(12))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        SizedBox(
                          width: fieldWidth(context, 92),
                          child: LtrText(
                            '${DateFmt.time(appointment.start)} - ${DateFmt.time(appointment.end)}',
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: t.inkMuted),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(appointment.patientName, maxLines: 1, overflow: TextOverflow.ellipsis),
                              Text(
                                '${appointment.doctorName.isEmpty ? 'بدون طبيب' : appointment.doctorName}'
                                '${appointment.chair.isEmpty ? '' : ' · ${appointment.chair}'}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: t.inkMuted),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        StatusChip(appointment.statusLabel, tone: _tone(appointment.status), compact: true),
                        if (appointment.isPendingCommit) ...[
                          const SizedBox(width: 6),
                          StatusChip.commit(appointment.commitState),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
    );
  }

  static StatusTone _tone(String status) => switch (status) {
        'completed' => StatusTone.success,
        'in_progress' => StatusTone.info,
        'arrived' => StatusTone.pending,
        'cancelled' || 'no_show' => StatusTone.error,
        _ => StatusTone.neutral,
      };
}

class _WaitingQueue extends StatefulWidget {
  const _WaitingQueue({required this.queue});

  final List<Map<String, Object?>> queue;

  @override
  State<_WaitingQueue> createState() => _WaitingQueueState();
}

class _WaitingQueueState extends State<_WaitingQueue> {
  bool _busy = false;

  Future<void> _callNext() async {
    final store = AppScope.read(context).store;
    setState(() => _busy = true);
    try {
      store.callNextPatient();
      if (mounted) showSnack(context, 'تمت مناداة المريض التالي');
    } catch (error) {
      if (mounted) showSnack(context, describeError(error), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final t = context.tokens;
    return SectionCard(
      title: 'قاعة الانتظار',
      subtitle: '${widget.queue.length} مريض',
      actions: [
        if (store.can('appointments', 'edit'))
          FilledButton.tonalIcon(
            onPressed: _busy || widget.queue.isEmpty ? null : _callNext,
            icon: const Icon(Icons.campaign_outlined, size: 18),
            label: const Text('مناداة التالي'),
          ),
      ],
      child: widget.queue.isEmpty
          ? const EmptyState(message: 'لا أحد في الانتظار', icon: Icons.weekend_outlined)
          : Column(
              children: [
                for (final row in widget.queue)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Icon(
                          row['status'] == 'called' ? Icons.record_voice_over_outlined : Icons.person_outline,
                          size: 18,
                          color: row['status'] == 'called' ? t.primary : t.inkMuted,
                        ),
                        const SizedBox(width: 9),
                        Expanded(child: Text(row['patient_name'] as String? ?? '')),
                        Text(
                          row['doctor_name'] as String? ?? '',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: t.inkMuted),
                        ),
                        const SizedBox(width: 8),
                        StatusChip(
                          row['status'] == 'called' ? 'تمت المناداة' : 'ينتظر',
                          tone: row['status'] == 'called' ? StatusTone.info : StatusTone.pending,
                          compact: true,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

class _DailySummary extends StatelessWidget {
  const _DailySummary({required this.report, required this.currency, required this.canSeeFinance});

  final Map<String, Object?> report;
  final String currency;
  final bool canSeeFinance;

  @override
  Widget build(BuildContext context) {
    final appointments = (report['appointments'] as Map<String, Object?>?) ?? const {};
    return SectionCard(
      title: 'ملخص اليوم',
      subtitle: report['day'] as String? ?? '',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _line(context, 'مرضى جدد', Text('${report['new_patients'] ?? 0}')),
          _line(context, 'فواتير صادرة', Text('${report['invoices_issued'] ?? 0}')),
          _line(context, 'إجراءات مكتملة', Text('${report['procedures_completed'] ?? 0}')),
          _line(context, 'زيارات معتمدة', Text('${report['encounters_signed'] ?? 0}')),
          if (canSeeFinance) ...[
            const Divider(height: 20),
            _line(context, 'إجمالي الفواتير', MoneyText((report['billed_minor'] as int?) ?? 0, currency: currency)),
            _line(context, 'المحصل', MoneyText((report['collected_minor'] as int?) ?? 0, currency: currency)),
            _line(context, 'المردود', MoneyText((report['refunded_minor'] as int?) ?? 0, currency: currency)),
          ],
          if (appointments.isNotEmpty) ...[
            const Divider(height: 20),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final entry in appointments.entries)
                  StatusChip(
                    '${AppointmentRules.statuses[entry.key] ?? entry.key}: ${entry.value}',
                    tone: StatusTone.neutral,
                    compact: true,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _line(BuildContext context, String label, Widget value) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          children: [
            Expanded(child: Text(label, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.tokens.inkMuted))),
            value,
          ],
        ),
      );
}

class _SyncHealth extends StatelessWidget {
  const _SyncHealth({required this.conflicts});

  final List<SyncConflict> conflicts;

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final store = controller.store;
    final pendingCommits = store.pendingCommitCount;
    return SectionCard(
      title: 'سلامة المزامنة',
      actions: [
        TextButton(onPressed: () => showSyncPanel(context), child: const Text('التفاصيل')),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              StatusChip(store.isCoordinator ? 'منسق العيادة' : 'جهاز تابع', tone: StatusTone.info),
              StatusChip('فترة ${store.coordinatorEpoch}', tone: StatusTone.neutral),
              StatusChip(
                store.isCommitAuthority ? 'صلاحية الاعتماد كاملة' : 'الاعتماد لدى المنسق',
                tone: store.isCommitAuthority ? StatusTone.success : StatusTone.pending,
              ),
            ],
          ),
          if (pendingCommits > 0) ...[
            const SizedBox(height: 12),
            Text(
              '$pendingCommits عملية غير معتمدة. تبقى معلقة حتى يؤكد المنسق؛ لا تُحتسب نهائية في التقارير.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.tokens.warning),
            ),
          ],
          if (conflicts.isNotEmpty) ...[
            const SizedBox(height: 12),
            for (final conflict in conflicts.take(4))
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.call_split_outlined, size: 16, color: context.tokens.error),
                        const SizedBox(width: 7),
                        Expanded(child: Text(
                          conflict.conflictType == 'free_tier_limit'
                              ? 'تسجيل مريض معلّق بسبب حد النسخة المجانية'
                              : '${resources[conflict.entity] ?? conflict.entity} · ${conflict.conflictType}',
                          maxLines: 2, overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        )),
                        Text(DateFmt.relative(conflict.createdAt), style: Theme.of(context).textTheme.labelSmall),
                      ],
                    ),
                    if (conflict.entity == 'patient' && conflict.conflictType == 'free_tier_limit' &&
                        store.isOwner && store.isCommitAuthority)
                      TextButton.icon(
                        onPressed: store.isCommercialLicensed || store.totalPatientsCount < ClinicStoreClinical.freeTierMaxPatients
                            ? () {
                                try {
                                  store.resolveConflict(conflict.id, keepLocal: true,
                                    note: 'اعتماد تسجيل المريض بعد توفر مقعد');
                                  showSnack(context, 'تم اعتماد تسجيل المريض المعلّق');
                                } catch (error) {
                                  showSnack(context, describeError(error), error: true);
                                }
                              }
                            : null,
                        icon: const Icon(Icons.person_add_alt_1, size: 16),
                        label: Text(store.isCommercialLicensed || store.totalPatientsCount < ClinicStoreClinical.freeTierMaxPatients
                            ? 'اعتماد التسجيل' : 'يتطلب مقعداً أو ترقية'),
                      ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _BackupHealth extends StatelessWidget {
  const _BackupHealth({required this.runs});

  final List<BackupRun> runs;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final successes = runs.where((r) => r.status == 'success').toList();
    final lastSuccess = successes.isEmpty ? null : successes.first;
    return SectionCard(
      title: 'النسخ الاحتياطي',
      actions: [
        if (findRoute('/backup')?.visibleTo(AppScope.read(context)) ?? false)
          TextButton(onPressed: () => AppScope.read(context).openRoute('/backup'), child: const Text('إدارة')),
      ],
      child: runs.isEmpty
          ? const EmptyState(message: 'لم تُنشأ نسخة احتياطية بعد', icon: Icons.backup_outlined)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (lastSuccess == null)
                  Text('لا يوجد نسخ ناجح حديث؛ أنشئ نسخة وتحقق منها.', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: t.warning))
                else
                  Text(
                    'آخر نسخة ناجحة ${DateFmt.relative(lastSuccess.createdAt)}'
                    '${lastSuccess.verifiedAt == null ? ' (غير متحقق منها)' : ' · تم التحقق'}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: lastSuccess.verifiedAt == null ? t.warning : t.success),
                  ),
                const SizedBox(height: 12),
                for (final run in runs)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(DateFmt.dateTime(run.createdAt), style: Theme.of(context).textTheme.bodySmall),
                        ),
                        Text(_size(run.sizeBytes), style: Theme.of(context).textTheme.labelSmall?.copyWith(color: t.inkMuted)),
                        const SizedBox(width: 8),
                        StatusChip(
                          run.status == 'success' ? 'ناجحة' : (run.status == 'failed' ? 'فاشلة' : run.status),
                          tone: run.status == 'success' ? StatusTone.success : StatusTone.error,
                          compact: true,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }

  static String _size(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
