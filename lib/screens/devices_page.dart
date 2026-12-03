import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app.dart';
import '../domain/models.dart';
import '../domain/rules.dart';
import '../services/lan_discovery.dart';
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
  List<InternetAddress> _lanAddresses = const [];

  @override
  void initState() {
    super.initState();
    _loadAddresses();
  }

  Future<void> _loadAddresses() async {
    final list = await allLanAddresses();
    if (mounted) setState(() => _lanAddresses = list);
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final controller = AppScope.read(context);
    final sync = controller.sync;
    final devices = store.devices;
    final requests = store.pairingRequests;
    final canEdit = store.can('licensing', 'edit');
    final theme = Theme.of(context);
    final manualHosts = sync.manualHosts;

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        SectionCard(
          title: 'حالة المزامنة والشبكة المحلية',
          subtitle: 'اتصال مباشر مشفر بين الأجهزة دون الحاجة لسيرفر مركزي أو إنترنت',
          actions: [
            if (canEdit) ...[
              OutlinedButton.icon(
                onPressed: () => _showDirectConnectDialog(sync),
                icon: const Icon(Icons.add_link, size: 18),
                label: const Text('اتصال بـ IP يدوي'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _syncBusy ? null : () => _syncAll(sync),
                icon: const Icon(Icons.sync, size: 18),
                label: const Text('مزامنة الكل الآن'),
              ),
            ],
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
              // Local network address card
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: theme.dividerColor.withValues(alpha: 0.4)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.wifi_tethering, size: 18),
                        SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'عنوان هذا الجهاز على شبكة العيادة (Wi-Fi/LAN):',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (_lanAddresses.isEmpty)
                      const Text('جارٍ فحص عناوين IP المحلية...')
                    else
                      for (final addr in _lanAddresses)
                        Row(
                          children: [
                            SelectableText(
                              '${addr.address}:${sync.boundPort > 0 ? sync.boundPort : 47620}',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontFamily: 'monospace', fontSize: 14),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              icon: const Icon(Icons.copy, size: 16),
                              tooltip: 'نسخ العنوان',
                              onPressed: () {
                                Clipboard.setData(ClipboardData(text: '${addr.address}:${sync.boundPort > 0 ? sync.boundPort : 47620}'));
                                showSnack(context, 'تم نسخ عنوان IP');
                              },
                            ),
                          ],
                        ),
                    const SizedBox(height: 4),
                    Text(
                      'أدخل هذا العنوان في شاشة "انضمام لعيادة" على الهاتف أو الجهاز الآخر للربط المباشر إذا لم يكتشفه الراوتر تلقائياً.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (sync.lastError.isNotEmpty)
                Text(sync.lastError, style: TextStyle(color: theme.colorScheme.error, fontSize: 12)),
              if (canEdit) ...[
                const SizedBox(height: 8),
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
              Text('رمز الاقتران الحالي: ${sync.pairingCode}', style: theme.textTheme.titleSmall),
              Text('يظهر هذا الرمز على الجهاز الجديد عند طلب الاقتران ليطابقه المالك قبل الاعتماد', style: theme.textTheme.bodySmall),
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
        if (manualHosts.isNotEmpty) ...[
          SectionCard(
            title: 'عناوين مخصصة محفوظة (اتصال مباشر)',
            subtitle: '${manualHosts.length} عنوان محفوظ للمزامنة الدورية المباشرة',
            child: Column(
              children: [
                for (final e in manualHosts.entries)
                  ListTile(
                    leading: const Icon(Icons.lan_outlined),
                    title: Text(e.value),
                    subtitle: Text(e.key.startsWith('host:') ? 'عنوان يدوي' : 'الجهاز: ${e.key}'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        OutlinedButton(
                          onPressed: _syncBusy ? null : () {
                            final parts = e.value.split(':');
                            final port = int.tryParse(parts.length > 1 ? parts[1] : '') ?? 47620;
                            _syncPeer(sync, parts[0], port);
                          },
                          child: const Text('مزامنة'),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, color: Colors.red, size: 18),
                          tooltip: 'إزالة من المحفوظات',
                          onPressed: () {
                            sync.removeManualHost(e.key);
                            setState(() {});
                          },
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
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

  Future<void> _showDirectConnectDialog(SyncService sync) async {
    final host = TextEditingController();
    final port = TextEditingController(text: '47620');
    bool testing = false;
    bool connecting = false;
    String? feedback;
    bool isSuccess = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.lan_outlined),
              SizedBox(width: 8),
              Text('اتصال مباشر بعنوان IP'),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('أدخل عنوان IP ومنفذ الجهاز الآخر على شبكة العيادة للمزامنة المباشرة:'),
                const SizedBox(height: 12),
                TextField(
                  controller: host,
                  decoration: const InputDecoration(
                    labelText: 'عنوان IP',
                    hintText: '192.168.1.100',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: port,
                  decoration: const InputDecoration(
                    labelText: 'المنفذ',
                    hintText: '47620',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: testing || connecting ? null : () async {
                        final h = host.text.trim();
                        final p = int.tryParse(port.text.trim()) ?? 47620;
                        if (h.isEmpty) return;
                        setDlgState(() { testing = true; feedback = null; });
                        final res = await sync.pingPeer(h, p);
                        setDlgState(() {
                          testing = false;
                          feedback = res.message;
                          isSuccess = res.ok;
                        });
                      },
                      icon: testing
                          ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.network_ping, size: 16),
                      label: const Text('فحص الوصول'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: testing || connecting ? null : () async {
                        final h = host.text.trim();
                        final p = int.tryParse(port.text.trim()) ?? 47620;
                        if (h.isEmpty) return;
                        setDlgState(() { connecting = true; feedback = null; });
                        final res = await sync.connectDirect(h, p);
                        setDlgState(() {
                          connecting = false;
                          if (res.ok) {
                            feedback = 'تمت المزامنة بنجاح وحفظ الجهاز! وارد ${res.pulled}، صادر ${res.pushed}';
                            isSuccess = true;
                          } else if (res.pairingPending) {
                            feedback = 'أُرسل طلب الاقتران! اعتمده الآن من قائمة طلبات الاقتران بالأسفل.';
                            isSuccess = true;
                          } else {
                            feedback = res.error;
                            isSuccess = false;
                          }
                        });
                        setState(() {});
                      },
                      icon: connecting
                          ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.sync, size: 16),
                      label: const Text('اتصال ومزامنة'),
                    ),
                  ],
                ),
                if (feedback != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: isSuccess ? Colors.green.withValues(alpha: 0.1) : Colors.red.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: (isSuccess ? Colors.green : Colors.red).withValues(alpha: 0.3)),
                    ),
                    child: Text(
                      feedback!,
                      style: TextStyle(
                        color: isSuccess ? Colors.green.shade800 : Colors.red.shade800,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')),
          ],
        ),
      ),
    );
    if (mounted) setState(() {});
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
      final results = await sync.syncAll(force: true);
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
