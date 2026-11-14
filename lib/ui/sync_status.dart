import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app.dart';
import '../domain/rules.dart';
import '../services/lan_discovery.dart';
import '../services/sync_service.dart';
import '../storage/clinic_store.dart';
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
    final store = controller.store;
    final t = context.tokens;
    final info = describe(sync.state);
    final pending = sync.pendingCount;
    final conflicts = sync.conflictCount;
    final enabled = store.syncEnabled;
    final loneDevice = !store.hasRemotePeers;

    final chip = StatusChip(
      enabled ? info.label : 'المزامنة معطلة',
      tone: enabled ? info.tone : StatusTone.neutral,
      icon: enabled ? info.icon : Icons.sync_disabled_outlined,
      compact: compact,
    );

    final tooltipMsg = !enabled
        ? 'المزامنة معطلة'
        : loneDevice && pending > 0
            ? 'البيانات محفوظة بالكامل محلياً ($pending عملية). في انتظار ربط جهاز آخر لنقلها إليه.'
            : sync.lastSyncAt == null
                ? 'لم تتم مزامنة بعد — انقر لعرض تشخيص الشبكة والأجهزة'
                : 'آخر مزامنة: ${DateFmt.relative(sync.lastSyncAt!)} — انقر للتفاصيل';

    return Tooltip(
      message: tooltipMsg,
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
                StatusChip(
                  loneDevice ? '$pending بانتظار جهاز' : '$pending معلق',
                  tone: loneDevice ? StatusTone.info : StatusTone.pending,
                  icon: loneDevice ? Icons.devices_outlined : Icons.pending_actions_outlined,
                  compact: true,
                ),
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

  Future<void> _syncNow() async {
    final controller = AppScope.read(context);
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      if (!controller.sync.isRunning) await controller.sync.start();
      final results = await controller.sync.syncAll(force: true);
      if (!mounted) return;
      final ok = results.where((r) => r.ok).length;
      final pulled = results.fold<int>(0, (s, r) => s + r.pulled);
      final pushed = results.fold<int>(0, (s, r) => s + r.pushed);
      setState(() => _message = results.isEmpty
          ? 'لا توجد أجهزة متصلة للمزامنة معها حالياً'
          : 'اكتملت $ok جلسة من أصل ${results.length} — وارد $pulled، صادر $pushed');
    } catch (error) {
      if (mounted) setState(() => _message = describeError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openDirectConnect() async {
    final controller = AppScope.read(context);
    await showDialog<void>(
      context: context,
      builder: (ctx) => _DirectConnectDialog(sync: controller.sync),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final sync = controller.sync;
    final store = controller.store;
    final t = context.tokens;
    final info = SyncStatus.describe(sync.state);
    final loneDevice = !store.hasRemotePeers;
    final requests = store.pairingRequests;

    return AlertDialog(
      title: Row(
        children: [
          Icon(info.icon, color: t.primary),
          const SizedBox(width: 8),
          const Expanded(child: Text('حالة المزامنة والشبكة')),
          IconButton(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close),
            tooltip: 'إغلاق',
          ),
        ],
      ),
      content: SizedBox(
        width: dialogWidth(context, max: 620),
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
                  StatusChip(loneDevice ? 'جهاز وحيد (محلي)' : 'شبكة متعددة الأجهزة', tone: loneDevice ? StatusTone.neutral : StatusTone.success),
                  StatusChip('${sync.pendingCount} عملية معلقة', tone: sync.pendingCount == 0 ? StatusTone.success : loneDevice ? StatusTone.info : StatusTone.pending),
                  if (sync.conflictCount > 0)
                    StatusChip('${sync.conflictCount} تعارض مفتوح', tone: StatusTone.error),
                ],
              ),
              const SizedBox(height: 14),

              // Local device IP info card
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: t.card,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: t.inkMuted.withValues(alpha: 0.2)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.router_outlined, size: 18, color: t.primary),
                        const SizedBox(width: 6),
                        Text('عنوان هذا الجهاز للاتصال بالشبكة', style: Theme.of(context).textTheme.titleSmall),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (_lanAddresses.isEmpty)
                      Text('جارٍ تحديد عناوين IP المحلية...', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: t.inkMuted))
                    else
                      for (final addr in _lanAddresses)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            children: [
                              SelectableText(
                                '${addr.address}:${sync.boundPort > 0 ? sync.boundPort : 47620}',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontFamily: 'monospace'),
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                icon: const Icon(Icons.copy, size: 16),
                                tooltip: 'نسخ العنوان',
                                onPressed: () {
                                  Clipboard.setData(ClipboardData(text: '${addr.address}:${sync.boundPort > 0 ? sync.boundPort : 47620}'));
                                  showSnack(context, 'تم نسخ عنوان الجهاز');
                                },
                              ),
                            ],
                          ),
                        ),
                    const SizedBox(height: 4),
                    Text(
                      'أدخل هذا العنوان في شاشة "انضمام لعيادة" على الهاتف أو الجهاز الآخر للربط المباشر.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: t.inkMuted),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 12),
              if (sync.lastError.isNotEmpty) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: t.errorSoft, borderRadius: BorderRadius.circular(10)),
                  child: Text(sync.lastError, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: t.error)),
                ),
                const SizedBox(height: 12),
              ],

              // Pending operations explanation
              if (sync.pendingCount > 0 && loneDevice) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: t.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: t.primary.withValues(alpha: 0.2)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.shield_outlined, size: 20, color: t.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'جميع العمليات الـ (${sync.pendingCount}) محفوظة ومؤكدة بالكامل على هذا الجهاز. هي فقط بانتظار ربط أجهزة عيادة أخرى ليتم نقلها تلقائياً إليها.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],

              // Pending pairing requests banner
              if (requests.isNotEmpty) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: t.warningSoft,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: t.warning.withValues(alpha: 0.4)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.phonelink_ring_outlined, color: t.warning, size: 20),
                          const SizedBox(width: 8),
                          Text('طلبات اقتران بانتظار الموافقة (${requests.length})', style: const TextStyle(fontWeight: FontWeight.bold)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      for (final r in requests)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text('${r['name']} (${r['platform']})'),
                          subtitle: Text('الرمز: ${r['code']} — البصمة: ${r['fingerprint']}'),
                          trailing: store.isOwner
                              ? Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(Icons.check_circle, color: Colors.green),
                                      tooltip: 'اعتماد الجهاز',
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
                const SizedBox(height: 12),
              ],

              // Connected / Known Peers
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('أجهزة العيادة المتصلة والمحفوظة', style: Theme.of(context).textTheme.titleSmall),
                  TextButton.icon(
                    onPressed: _openDirectConnect,
                    icon: const Icon(Icons.add_link, size: 16),
                    label: const Text('اتصال بـ IP يدوي'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (sync.peers.isEmpty && sync.discovered.isEmpty && sync.manualHosts.isEmpty)
                Text('لم يتم تسجيل أجهزة أخرى بعد. استخدم "اتصال بـ IP يدوي" للربط المباشر.', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: t.inkMuted))
              else ...[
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
                                    ? (peer.lastError.isEmpty ? 'لم تتم المزامنة بعد' : peer.lastError)
                                    : 'آخر مزامنة ${DateFmt.relative(peer.lastSuccess!)} · وارد ${peer.appliedOps} · صادر ${peer.sentOps}',
                                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: peer.lastError.isEmpty ? t.inkMuted : t.error),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],

              if (_message != null) ...[
                const SizedBox(height: 12),
                Text(_message!, style: TextStyle(color: t.primary, fontWeight: FontWeight.w600, fontSize: 13)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        OutlinedButton.icon(
          onPressed: _openDirectConnect,
          icon: const Icon(Icons.add_link, size: 16),
          label: const Text('اتصال مباشر بـ IP'),
        ),
        FilledButton.icon(
          onPressed: _busy || !store.syncEnabled ? null : _syncNow,
          icon: _busy
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.sync),
          label: const Text('مزامنة الكل الآن'),
        ),
      ],
    );
  }
}

class _DirectConnectDialog extends StatefulWidget {
  const _DirectConnectDialog({required this.sync});
  final SyncService sync;

  @override
  State<_DirectConnectDialog> createState() => _DirectConnectDialogState();
}

class _DirectConnectDialogState extends State<_DirectConnectDialog> {
  final _host = TextEditingController();
  final _port = TextEditingController(text: '47620');
  bool _testing = false;
  bool _connecting = false;
  String? _feedback;
  bool _isSuccess = false;

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    super.dispose();
  }

  Future<void> _ping() async {
    final host = _host.text.trim();
    final port = int.tryParse(_port.text.trim()) ?? 47620;
    if (host.isEmpty) {
      setState(() {
        _feedback = 'يرجى إدخال عنوان IP الخاص بالجهاز الآخر';
        _isSuccess = false;
      });
      return;
    }
    setState(() {
      _testing = true;
      _feedback = null;
    });
    final res = await widget.sync.pingPeer(host, port);
    if (!mounted) return;
    setState(() {
      _testing = false;
      _feedback = res.message;
      _isSuccess = res.ok;
    });
  }

  Future<void> _connect() async {
    final host = _host.text.trim();
    final port = int.tryParse(_port.text.trim()) ?? 47620;
    if (host.isEmpty) {
      setState(() {
        _feedback = 'يرجى إدخال عنوان IP الخاص بالجهاز الآخر';
        _isSuccess = false;
      });
      return;
    }
    setState(() {
      _connecting = true;
      _feedback = null;
    });
    final res = await widget.sync.connectDirect(host, port);
    if (!mounted) return;
    setState(() {
      _connecting = false;
      if (res.ok) {
        _feedback = 'تمت المزامنة بنجاح وحفظ الجهاز! أُرسل ${res.pushed}، استُقبل ${res.pulled}';
        _isSuccess = true;
      } else if (res.pairingPending) {
        _feedback = 'أُرسل طلب الاقتران بنجاح! اطلب من مالك العيادة الموافقة عليه في شاشة الأجهزة.';
        _isSuccess = true;
      } else {
        _feedback = res.error.isEmpty ? 'فشل الاتصال بالجهاز' : res.error;
        _isSuccess = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final manualHosts = widget.sync.manualHosts;

    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.lan_outlined),
          SizedBox(width: 8),
          Text('اتصال مباشر بعنوان IP'),
        ],
      ),
      content: SizedBox(
        width: dialogWidth(context, max: 480),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('أدخل عنوان IP ومنفذ الجهاز الآخر على نفس شبكة Wi-Fi للمزامنة المباشرة:'),
              const SizedBox(height: 12),
              SmartTextField(
                label: 'عنوان IP',
                controller: _host,
                hint: 'مثال: 192.168.1.100',
                required: true,
              ),
              const SizedBox(height: 8),
              SmartTextField(
                label: 'المنفذ (Port)',
                controller: _port,
                hint: '47620',
                required: true,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: _testing || _connecting ? null : _ping,
                    icon: _testing
                        ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.network_ping, size: 16),
                    label: const Text('فحص الوصول'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _testing || _connecting ? null : _connect,
                    icon: _connecting
                        ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.sync, size: 16),
                    label: const Text('اتصال ومزامنة'),
                  ),
                ],
              ),
              if (_feedback != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _isSuccess ? t.successSoft : t.errorSoft,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: (_isSuccess ? t.success : t.error).withValues(alpha: 0.3)),
                  ),
                  child: Text(
                    _feedback!,
                    style: TextStyle(
                      color: _isSuccess ? t.success : t.error,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              if (manualHosts.isNotEmpty) ...[
                const SizedBox(height: 16),
                const Divider(),
                const SizedBox(height: 8),
                Text('عناوين محفوظة سابقاً:', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 6),
                for (final e in manualHosts.entries)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.laptop_chromebook, size: 18),
                    title: Text(e.value),
                    subtitle: Text(e.key.startsWith('host:') ? 'اتصال يدوي' : 'جهاز: ${e.key}'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.sync, size: 18),
                          tooltip: 'مزامنة',
                          onPressed: () {
                            final parts = e.value.split(':');
                            _host.text = parts[0];
                            if (parts.length > 1) _port.text = parts[1];
                            _connect();
                          },
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                          tooltip: 'إزالة',
                          onPressed: () {
                            widget.sync.removeManualHost(e.key);
                            setState(() {});
                          },
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إغلاق')),
      ],
    );
  }
}