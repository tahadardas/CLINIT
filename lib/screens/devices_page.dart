import 'package:flutter/material.dart';

import '../app.dart';
import '../domain/models.dart';
import '../domain/rules.dart';
import '../services/sync_service.dart';
import '../storage/clinic_store.dart';
import '../ui/widgets.dart';

class DevicesPage extends StatefulWidget {
  const DevicesPage({super.key});

  @override
  State<DevicesPage> createState() => _DevicesPageState();
}

class _DevicesPageState extends State<DevicesPage> {
  bool _syncBusy = false;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final controller = AppScope.read(context);
    final sync = controller.sync;
    final devices = store.devices;
    final requests = store.pairingRequests;
    final canEdit = store.can('licensing', 'edit');
    final theme = Theme.of(context);

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        SectionCard(
          title: 'حالة المزامنة',
          subtitle: 'الشبكة المحلية — اتصال مباشر بين الأجهزة',
          actions: [
            if (canEdit)
              FilledButton.icon(
                onPressed: _syncBusy ? null : () => _syncAll(sync),
                icon: const Icon(Icons.sync, size: 18),
                label: const Text('مزامنة الآن'),
              ),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  StatusChip(_stateLabel(sync.state), tone: _stateTone(sync.state)),
                  StatusChip('معلق: ${sync.pendingCount}', tone: sync.pendingCount > 0 ? StatusTone.pending : StatusTone.neutral),
                  StatusChip('تعارضات: ${sync.conflictCount}', tone: sync.conflictCount > 0 ? StatusTone.error : StatusTone.neutral),
                  if (sync.isRunning) StatusChip('المنفذ: ${sync.boundPort}', tone: StatusTone.info),
                ],
              ),
              const SizedBox(height: 12),
              if (sync.lastError.isNotEmpty)
                Text(sync.lastError, style: TextStyle(color: theme.colorScheme.error, fontSize: 12)),
              if (canEdit) ...[
                const SizedBox(height: 12),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Switch(
                      value: store.syncEnabled,
                      onChanged: (v) {
                        store.setSyncEnabled(v);
                        setState(() {});
                      },
                    ),
                    const Text('تفعيل المزامنة التلقائية'),
                    if (sync.isRunning)
                      OutlinedButton(
                        onPressed: () async {
                          await sync.stop();
                          if (mounted) setState(() {});
                        },
                        child: const Text('إيقاف الخدمة'),
                      )
                    else
                      OutlinedButton(
                        onPressed: () async {
                          await sync.start();
                          if (mounted) setState(() {});
                        },
                        child: const Text('تشغيل الخدمة'),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              Text('رمز الاقتران: ${sync.pairingCode}', style: theme.textTheme.titleSmall),
              Text('يظهر هذا الرمز على الجهاز الجديد عند طلب الاقتران', style: theme.textTheme.bodySmall),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (requests.isNotEmpty) ...[
          SectionCard(
            title: 'طلبات الاقتران المعلقة',
            subtitle: '${requests.length} طلب بانتظار موافقة المالك',
            child: Column(
              children: [
                for (final r in requests)
                  ListTile(
                    leading: const Icon(Icons.phonelink_ring_outlined),
                    title: Text(r['name'] as String? ?? 'جهاز'),
                    subtitle: Text('${r['platform'] ?? ''} — ${r['fingerprint'] ?? ''}'),
                    trailing: canEdit && store.isOwner
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.check_circle, color: Colors.green),
                                tooltip: 'اعتماد',
                                onPressed: () {
                                  store.approvePairing(r['id'] as String);
                                  setState(() {});
                                },
                              ),
                              IconButton(
                                icon: const Icon(Icons.cancel, color: Colors.red),
                                tooltip: 'رفض',
                                onPressed: () {
                                  store.denyPairing(r['id'] as String);
                                  setState(() {});
                                },
                              ),
                            ],
                          )
                        : null,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        SectionCard(
          title: 'الأجهزة المسجلة',
          subtitle: '${devices.length} جهاز — المنسق: ${store.isCoordinator ? "هذا الجهاز" : store.coordinatorDeviceId.substring(0, 8)}',
          child: devices.isEmpty
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Center(child: Text('لا توجد أجهزة مسجلة')),
                )
              : DataGrid<Device>(
                  columns: [
                    GridColumn(label: 'الجهاز', cell: (_, d) => Text(d.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                    GridColumn(label: 'المنصة', cell: (_, d) => Text(d.platform)),
                    GridColumn(label: 'الحالة', cell: (_, d) => FittedBox(
                      fit: BoxFit.scaleDown,
                      child: StatusChip(d.statusLabel, tone: d.isActive ? StatusTone.success : d.status == 'revoked' ? StatusTone.error : StatusTone.pending),
                    )),
                    GridColumn(label: 'الدور', cell: (_, d) => Text(d.role == 'coordinator' ? 'منسق' : 'نظير')),
                    GridColumn(label: 'آخر ظهور', cell: (_, d) => Text(d.lastSeen == null ? '—' : DateFmt.relative(d.lastSeen!))),
                    GridColumn(label: '', flex: 2, cell: (ctx, d) => _deviceActions(ctx, d, store, canEdit)),
                  ],
                  rows: devices,
                ),
        ),
        const SizedBox(height: 16),
        if (sync.discovered.isNotEmpty)
          SectionCard(
            title: 'أجهزة مكتشفة على الشبكة',
            subtitle: '${sync.discovered.length} جهاز متاح للاقتران',
            child: Column(
              children: [
                for (final p in sync.discovered)
                  ListTile(
                    leading: const Icon(Icons.devices_other_outlined),
                    title: Text(p.alias),
                    subtitle: Text('${p.host}:${p.port}'),
                    trailing: OutlinedButton(
                      onPressed: _syncBusy ? null : () => _syncPeer(sync, p.host, p.port),
                      child: const Text('مزامنة'),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _deviceActions(BuildContext context, Device d, ClinicStore store, bool canEdit) {
    if (!canEdit || !store.isOwner || d.isSelf) return const SizedBox.shrink();
    return Wrap(
      spacing: 4,
      children: [
        if (d.isActive && d.role != 'coordinator')
          IconButton(
            icon: const Icon(Icons.hub_outlined, size: 18),
            tooltip: 'تعيين منسقاً',
            onPressed: () {
              store.setCoordinator(d.id);
              setState(() {});
            },
          ),
        if (d.isActive)
          IconButton(
            icon: const Icon(Icons.block, size: 18, color: Colors.red),
            tooltip: 'إلغاء الثقة',
            onPressed: () => _revokeDevice(d),
          ),
      ],
    );
  }

  Future<void> _revokeDevice(Device d) async {
    final reason = await askReason(
      context,
      title: 'إلغاء ثقة الجهاز',
      label: 'سبب الإلغاء',
      message: 'سيتم منع "${d.name}" من المزامنة. أدخل السبب:',
      confirmLabel: 'إلغاء الثقة',
    );
    if (reason != null && reason.trim().length >= 5 && mounted) {
      try {
        AppScope.of(context).store.revokeDevice(d.id, reason);
        showSnack(context, 'تم إلغاء ثقة الجهاز');
        setState(() {});
      } catch (e) {
        if (mounted) showSnack(context, describeError(e), error: true);
      }
    }
  }

  Future<void> _syncAll(SyncService sync) async {
    setState(() => _syncBusy = true);
    try {
      final results = await sync.syncAll();
      if (mounted) {
        final pushed = results.fold<int>(0, (s, r) => s + r.pushed);
        final pulled = results.fold<int>(0, (s, r) => s + r.pulled);
        showSnack(context, 'تمت المزامنة: أُرسل $pushed، استُقبل $pulled');
      }
    } catch (e) {
      if (mounted) showSnack(context, describeError(e), error: true);
    } finally {
      if (mounted) setState(() => _syncBusy = false);
    }
  }

  Future<void> _syncPeer(SyncService sync, String host, int port) async {
    setState(() => _syncBusy = true);
    try {
      final r = await sync.syncNow(host, port);
      if (mounted) {
        if (r.ok) {
          showSnack(context, 'تمت المزامنة: أُرسل ${r.pushed}، استُقبل ${r.pulled}');
        } else if (r.pairingPending) {
          showSnack(context, 'الجهاز بحاجة لموافقة المالك على الاقتران');
        } else {
          showSnack(context, r.error, error: true);
        }
      }
    } catch (e) {
      if (mounted) showSnack(context, describeError(e), error: true);
    } finally {
      if (mounted) setState(() => _syncBusy = false);
    }
  }

  String _stateLabel(SyncConnectionState s) => switch (s) {
    SyncConnectionState.stopped => 'متوقف',
    SyncConnectionState.idle => 'خامل',
    SyncConnectionState.listening => 'يستمع',
    SyncConnectionState.connecting => 'يتصل...',
    SyncConnectionState.syncing => 'يزامن...',
    SyncConnectionState.offline => 'غير متصل',
    SyncConnectionState.error => 'خطأ',
  };

  StatusTone _stateTone(SyncConnectionState s) => switch (s) {
    SyncConnectionState.listening || SyncConnectionState.syncing => StatusTone.success,
    SyncConnectionState.connecting => StatusTone.info,
    SyncConnectionState.error => StatusTone.error,
    SyncConnectionState.offline => StatusTone.warning,
    _ => StatusTone.neutral,
  };
}