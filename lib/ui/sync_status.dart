import 'package:flutter/material.dart';

import '../app.dart';
import '../domain/rules.dart';
import '../services/sync_service.dart';
import 'theme.dart';
import 'widgets.dart';
import 'adaptive.dart';

/// Compact, always-visible replication health. A pending operation is never
/// presented as committed: the badge counts stay on screen until the coordinator
/// confirms them (docs/03 §partition, REQ-SYN-005/011).
class SyncStatus extends StatelessWidget {
  const SyncStatus({super.key, this.compact = false});

  final bool compact;

  static ({String label, StatusTone tone, IconData icon}) describe(SyncConnectionState state) => switch (state) {
        SyncConnectionState.stopped => (label: 'المزامنة متوقفة', tone: StatusTone.neutral, icon: Icons.sync_disabled_outlined),
        SyncConnectionState.idle => (label: 'المزامنة جاهزة', tone: StatusTone.neutral, icon: Icons.sync_outlined),
        SyncConnectionState.listening => (label: 'يستمع للأجهزة', tone: StatusTone.info, icon: Icons.wifi_tethering_outlined),
        SyncConnectionState.connecting => (label: 'جارٍ الاتصال', tone: StatusTone.pending, icon: Icons.lan_outlined),
        SyncConnectionState.syncing => (label: 'جارٍ المزامنة', tone: StatusTone.pending, icon: Icons.sync_rounded),
        SyncConnectionState.offline => (label: 'الشبكة غير متاحة', tone: StatusTone.warning, icon: Icons.wifi_off_outlined),
        SyncConnectionState.error => (label: 'خطأ في المزامنة', tone: StatusTone.error, icon: Icons.error_outline),
      };

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final sync = controller.sync;
    final t = context.tokens;
    final info = describe(sync.state);
    final pending = sync.pendingCount;
    final conflicts = sync.conflictCount;
    final enabled = controller.store.syncEnabled;

    final chip = StatusChip(
      enabled ? info.label : 'المزامنة معطلة',
      tone: enabled ? info.tone : StatusTone.neutral,
      icon: enabled ? info.icon : Icons.sync_disabled_outlined,
      compact: compact,
    );

    return Tooltip(
      message: sync.lastSyncAt == null
          ? 'لم تتم مزامنة بعد'
          : 'آخر مزامنة: ${DateFmt.relative(sync.lastSyncAt!)}',
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => showSyncPanel(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              chip,
              if (pending > 0) ...[
                const SizedBox(width: 6),
                StatusChip('$pending معلق', tone: StatusTone.pending, icon: Icons.pending_actions_outlined, compact: true),
              ],
              if (conflicts > 0) ...[
                const SizedBox(width: 6),
                StatusChip('$conflicts تعارض', tone: StatusTone.error, icon: Icons.call_split_outlined, compact: true),
              ],
              if (sync.state == SyncConnectionState.syncing || sync.state == SyncConnectionState.connecting) ...[
                const SizedBox(width: 8),
                SizedBox(width: fieldWidth(context, 14), height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: t.primary)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showSyncPanel(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => const _SyncPanel(),
  );
}

class _SyncPanel extends StatefulWidget {
  const _SyncPanel();

  @override
  State<_SyncPanel> createState() => _SyncPanelState();
}

class _SyncPanelState extends State<_SyncPanel> {
  bool _busy = false;
  String? _message;

  Future<void> _syncNow() async {
    final controller = AppScope.read(context);
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      if (!controller.sync.isRunning) await controller.sync.start();
      final results = await controller.sync.syncAll();
      if (!mounted) return;
      final ok = results.where((r) => r.ok).length;
      final pulled = results.fold<int>(0, (s, r) => s + r.pulled);
      final pushed = results.fold<int>(0, (s, r) => s + r.pushed);
      setState(() => _message = results.isEmpty
          ? 'لا توجد أجهزة معروفة للمزامنة'
          : 'اكتملت $ok جلسة من ${results.length} — وارد $pulled، صادر $pushed');
    } catch (error) {
      if (mounted) setState(() => _message = describeError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final sync = controller.sync;
    final store = controller.store;
    final t = context.tokens;
    final info = SyncStatus.describe(sync.state);
    return AlertDialog(
      title: Row(
        children: [
          Icon(info.icon, color: t.primary),
          const SizedBox(width: 8),
          const Expanded(child: Text('حالة المزامنة')),
          IconButton(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close),
            tooltip: 'إغلاق',
          ),
        ],
      ),
      content: SizedBox(
        width: dialogWidth(context, max: 560),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  StatusChip(store.syncEnabled ? info.label : 'المزامنة معطلة', tone: store.syncEnabled ? info.tone : StatusTone.neutral),
                  StatusChip(store.isCoordinator ? 'هذا الجهاز هو المنسق' : 'جهاز تابع', tone: store.isCoordinator ? StatusTone.info : StatusTone.neutral),
                  StatusChip('فترة التنسيق ${store.coordinatorEpoch}', tone: StatusTone.neutral),
                  StatusChip('${sync.pendingCount} عملية معلقة', tone: sync.pendingCount == 0 ? StatusTone.success : StatusTone.pending),
                  StatusChip('${sync.conflictCount} تعارض مفتوح', tone: sync.conflictCount == 0 ? StatusTone.success : StatusTone.error),
                ],
              ),
              const SizedBox(height: 14),
              if (sync.lastError.isNotEmpty) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: t.errorSoft, borderRadius: BorderRadius.circular(10)),
                  child: Text(sync.lastError, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: t.error)),
                ),
                const SizedBox(height: 14),
              ],
              Text('الأجهزة', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              if (sync.peers.isEmpty)
                Text('لم يتم التعرف على أجهزة بعد.', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: t.inkMuted))
              else
                for (final peer in sync.peers)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(peer.lastError.isEmpty ? Icons.desktop_windows_outlined : Icons.desktop_access_disabled_outlined,
                            size: 18, color: peer.lastError.isEmpty ? t.primary : t.error),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(peer.name.isEmpty ? peer.deviceId : peer.name, style: Theme.of(context).textTheme.bodyMedium),
                              LtrText('${peer.host}:${peer.port}', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: t.inkMuted)),
                              Text(
                                peer.lastSuccess == null
                                    ? (peer.lastError.isEmpty ? 'لم تتم المزامنة' : peer.lastError)
                                    : 'آخر نجاح ${DateFmt.relative(peer.lastSuccess!)} · وارد ${peer.appliedOps} · صادر ${peer.sentOps}',
                                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: peer.lastError.isEmpty ? t.inkMuted : t.error),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              if (_message != null) ...[
                const SizedBox(height: 12),
                Text(_message!, style: Theme.of(context).textTheme.bodySmall),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إغلاق')),
        FilledButton.icon(
          onPressed: _busy || !store.syncEnabled ? null : _syncNow,
          icon: _busy
              ? const SizedBox(width: fieldWidth(context, 16), height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.sync),
          label: const Text('مزامنة الآن'),
        ),
      ],
    );
  }
}