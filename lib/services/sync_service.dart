import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';

import '../domain/canonical.dart';
import '../storage/clinic_store.dart';
import '../storage/database.dart';
import 'device_identity.dart';
import 'lan_discovery.dart';

enum SyncConnectionState {
  stopped,
  idle,
  listening,
  connecting,
  syncing,
  offline,
  error,
}

class PeerSyncState {
  PeerSyncState({
    required this.deviceId,
    required this.name,
    required this.host,
    required this.port,
    this.fingerprint = '',
  });
  final String deviceId;
  final String name;
  String host;
  int port;
  final String fingerprint;
  DateTime? lastSuccess;
  DateTime? lastAttempt;
  DateTime? nextRetry;
  String lastError = '';
  int failures = 0;
  int appliedOps = 0;
  int sentOps = 0;
  int conflicts = 0;
}

class SyncSessionResult {
  const SyncSessionResult({
    required this.peerDeviceId,
    required this.ok,
    this.pushed = 0,
    this.pulled = 0,
    this.conflicts = 0,
    this.attachmentsSent = 0,
    this.attachmentsReceived = 0,
    this.durationMs = 0,
    this.error = '',
    this.pairingPending = false,
  });

  final String peerDeviceId;
  final bool ok;
  final int pushed;
  final int pulled;
  final int conflicts;
  final int attachmentsSent;
  final int attachmentsReceived;
  final int durationMs;
  final String error;
  final bool pairingPending;
}

/// LAN replication transport: DNS-SD discovery, mutually authenticated handshake,
/// an AES-GCM channel with replay protection, delta push/pull with checkpoints and
/// resumable chunked attachments. No server process and no cloud dependency.
class SyncService extends ChangeNotifier {
  SyncService({
    required this.store,
    this.port = 47620,
    this.autoInterval = const Duration(seconds: 30),
    this.chunkSize = 262144,
    this.enableDiscovery = true,
    this.frameTimeout = const Duration(seconds: 30),
  }) : assert(frameTimeout > Duration.zero);

  static const int maxFrameBytes = 8 * 1024 * 1024;
  static const int batchLimit = 200;
  static const int maxPushRounds = 50;

  final ClinicStore store;
  final int port;
  final Duration? autoInterval;
  final int chunkSize;
  final bool enableDiscovery;
  final Duration frameTimeout;

  ServerSocket? _server;
  LanDiscovery? _discovery;
  Timer? _autoTimer;
  Timer? _debounceTimer;
  bool _clientBusy = false;
  bool _serverBusy = false;
  bool _running = false;
  int _boundPort = 0;
  SyncConnectionState _state = SyncConnectionState.stopped;
  String _lastError = '';
  DateTime? _lastSyncAt;
  final Map<String, PeerSyncState> _peers = {};
  final Map<String, String> _manualHosts = {};
  final Map<String, String> _confirmedFingerprints = {};
  String? _pairingCode;
  final StreamController<SyncSessionResult> _results =
      StreamController.broadcast();

  SyncConnectionState get state => _state;
  String get lastError => _lastError;
  DateTime? get lastSyncAt => _lastSyncAt;
  int get boundPort => _boundPort;
  bool get isRunning => _running;
  bool get isBusy => _clientBusy || _serverBusy;
  List<PeerSyncState> get peers =>
      _peers.values.toList()..sort((a, b) => a.name.compareTo(b.name));
  List<DiscoveredPeer> get discovered => _discovery?.current ?? const [];
  Stream<SyncSessionResult> get results => _results.stream;

  int get pendingCount =>
      store.database
              .query(
                "SELECT COUNT(*) AS c FROM outbox WHERE delivery_state IN ('pending','failed')",
              )
              .first['c']
          as int;
  int get conflictCount =>
      store.database
              .query(
                "SELECT COUNT(*) AS c FROM sync_conflicts WHERE status='open'",
              )
              .first['c']
          as int;
  Map<String, String> get manualHosts => Map.unmodifiable(_manualHosts);

  void _loadManualHosts() {
    try {
      final raw = store.getSetting('manual_sync_hosts');
      if (raw != null && raw.isNotEmpty) {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        for (final e in map.entries) {
          _manualHosts[e.key] = e.value.toString();
        }
      }
    } catch (_) {}
  }

  void _saveManualHosts() {
    try {
      store.setSetting('manual_sync_hosts', jsonEncode(_manualHosts));
    } catch (_) {}
  }

  /// Manual endpoint fallback when mDNS is unavailable (REQ-SYN-001).
  void addManualHost(String deviceId, String host, int port) {
    _manualHosts[deviceId] = '$host:$port';
    _saveManualHosts();
    notifyListeners();
  }

  void removeManualHost(String deviceId) {
    _manualHosts.remove(deviceId);
    _saveManualHosts();
    notifyListeners();
  }

  /// Connects directly to a host:port, handshakes, registers it, and initiates sync.
  Future<SyncSessionResult> connectDirect(String host, int port) async {
    final cleanHost = host.trim();
    final result = await syncWith(cleanHost, port);
    final peerId = result.peerDeviceId;
    final key = peerId.isNotEmpty ? peerId : 'host:$cleanHost:$port';
    _manualHosts[key] = '$cleanHost:$port';
    _saveManualHosts();
    notifyListeners();
    return result;
  }

  /// Diagnostic TCP ping to verify socket connectivity and round-trip time.
  Future<({bool ok, String message, int latencyMs})> pingPeer(
    String host,
    int port,
  ) async {
    final cleanHost = host.trim();
    final sw = Stopwatch()..start();
    try {
      final socket = await Socket.connect(
        cleanHost,
        port,
        timeout: const Duration(seconds: 4),
      );
      sw.stop();
      socket.destroy();
      return (
        ok: true,
        message:
            'تم الاتصال بالمنفذ بنجاح خلال ${sw.elapsedMilliseconds} مللي ثانية',
        latencyMs: sw.elapsedMilliseconds,
      );
    } on SocketException catch (e) {
      sw.stop();
      final err = e.osError?.message ?? e.message;
      return (
        ok: false,
        message:
            'تعذر الاتصال بـ $cleanHost:$port ($err). تأكد من اتصال الجهازين بنفس شبكة Wi-Fi وسماح جدار الحماية.',
        latencyMs: sw.elapsedMilliseconds,
      );
    } on TimeoutException {
      sw.stop();
      return (
        ok: false,
        message:
            'انتهت مهلة الاتصال بـ $cleanHost:$port. قد يكون الجهاز الآخر متوقفاً أو تحجبه إعدادات الشبكة/جدار الحماية.',
        latencyMs: sw.elapsedMilliseconds,
      );
    } catch (e) {
      sw.stop();
      return (
        ok: false,
        message: 'فشل الفحص: $e',
        latencyMs: sw.elapsedMilliseconds,
      );
    }
  }

  Future<void> start() async {
    if (_running) return;
    if (!store.configured) {
      throw StateError('لا يمكن بدء المزامنة قبل إعداد العيادة');
    }
    _running = true;
    _lastError = '';
    _loadManualHosts();
    ServerSocket? server;
    for (var candidate = port; candidate < port + 10; candidate++) {
      try {
        server = await ServerSocket.bind(
          InternetAddress.anyIPv4,
          candidate,
          shared: false,
        );
        _boundPort = candidate;
        break;
      } on SocketException {
        continue;
      }
    }
    if (server == null) {
      _running = false;
      _setState(
        SyncConnectionState.error,
        error: 'منفذ المزامنة محجوز على هذا الجهاز',
      );
      throw StateError('تعذر فتح منفذ المزامنة');
    }
    _server = server;
    server.listen(
      _handleIncoming,
      onError: (Object error) {
        _lastError = 'خطأ في استقبال الاتصال';
        notifyListeners();
      },
    );

    if (store.syncEnabled) {
      if (enableDiscovery) {
        final discovery = LanDiscovery(
          deviceId: store.identity.deviceId,
          alias: store.clinicName,
          fingerprint: store.identity.fingerprint,
          protocolVersion: ClinicStore.protocolVersion,
          port: _boundPort,
        );
        try {
          await discovery.start();
          _discovery = discovery;
          discovery.peers.listen((found) {
            for (final peer in found) {
              _registerPeer(peer.deviceId, peer.alias, peer.host, peer.port);
            }
            notifyListeners();
          });
        } catch (_) {
          // Discovery is best effort; manual hosts and trusted-peer scans still work.
          _lastError = 'اكتشاف الشبكة غير متاح؛ استخدم العنوان اليدوي';
        }
      }
      final interval = autoInterval;
      if (interval != null) {
        _autoTimer = Timer.periodic(interval, (_) => syncAll());
      }
    }
    _setState(SyncConnectionState.listening);
  }

  Future<void> stop() async {
    _running = false;
    _autoTimer?.cancel();
    _autoTimer = null;
    _debounceTimer?.cancel();
    _debounceTimer = null;
    await _discovery?.stop();
    _discovery = null;
    await _server?.close();
    _server = null;
    _setState(SyncConnectionState.stopped);
  }

  /// Triggers an immediate sync after mutations with a short debounce to batch rapid changes (REQ-SYN-001).
  void triggerSyncDebounced([
    Duration delay = const Duration(milliseconds: 500),
  ]) {
    if (!_running) return;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(delay, () {
      if (_running && !isBusy) {
        syncAll();
      }
    });
  }

  void _setState(SyncConnectionState next, {String? error}) {
    _state = next;
    if (error != null) _lastError = error;
    notifyListeners();
  }

  void _registerPeer(
    String deviceId,
    String name,
    String host,
    int port, {
    String fingerprint = '',
  }) {
    if (deviceId == store.identity.deviceId) return;
    final existing = _peers[deviceId];
    if (existing != null) {
      existing.host = host;
      existing.port = port;
      if (fingerprint.isNotEmpty && existing.fingerprint.isEmpty) {
        _peers[deviceId] = PeerSyncState(
          deviceId: deviceId,
          name: name.isNotEmpty ? name : existing.name,
          host: host,
          port: port,
          fingerprint: fingerprint,
        );
      }
      return;
    }
    _peers[deviceId] = PeerSyncState(
      deviceId: deviceId,
      name: name,
      host: host,
      port: port,
      fingerprint: fingerprint,
    );
  }

  /// The new device shows this code to the owner, who matches it on the coordinator
  /// screen before approving. Trust is never derived from the mDNS name or IP.
  String get pairingCode =>
      _pairingCode ??= (100000 + Random.secure().nextInt(900000)).toString();

  /// Out-of-band verification of a device this clinic has never seen (docs/03 §2.6).
  void confirmFingerprint(String deviceId, String fingerprint) {
    _confirmedFingerprints[deviceId] = fingerprint;
    notifyListeners();
  }

  bool fingerprintConfirmed(String deviceId, String fingerprint) =>
      store.devicePublicKey(deviceId) != null ||
      (fingerprint.isNotEmpty &&
          _confirmedFingerprints[deviceId] == fingerprint);

  /// One pass over every known endpoint: discovered, manual, and last known trusted peers.
  Future<List<SyncSessionResult>> syncAll({bool force = false}) async {
    if (!_running || _clientBusy || !store.syncEnabled) return const [];
    if (force) {
      for (final p in _peers.values) {
        p.nextRetry = null;
        p.failures = 0;
      }
    }
    final targets = <String, List<Object>>{};
    for (final peer in discovered) {
      targets[peer.deviceId] = [peer.host, peer.port, peer.deviceId];
    }
    for (final entry in _manualHosts.entries) {
      final parts = entry.value.split(':');
      final pHost = parts[0];
      final pPort = int.tryParse(parts.length > 1 ? parts[1] : '') ?? port;
      final expectedId = entry.key.startsWith('host:') ? '' : entry.key;
      targets[entry.key] = [pHost, pPort, expectedId];
    }
    for (final row in store.database.query(
      "SELECT id,name,last_host,last_port FROM devices WHERE status='active' AND id!=?",
      [store.identity.deviceId],
    )) {
      final id = row['id'] as String;
      final host = row['last_host'] as String? ?? '';
      final peerPort = (row['last_port'] as num?)?.toInt() ?? 0;
      if (host.isNotEmpty && peerPort > 0 && !targets.containsKey(id)) {
        targets[id] = [host, peerPort, id];
      }
    }
    final out = <SyncSessionResult>[];
    for (final entry in targets.entries) {
      final peer = _peers[entry.key];
      if (!force &&
          peer != null &&
          peer.nextRetry != null &&
          DateTime.now().isBefore(peer.nextRetry!)) {
        continue;
      }
      final expected = entry.value.length > 2
          ? entry.value[2] as String
          : entry.key;
      out.add(
        await syncWith(
          entry.value[0] as String,
          (entry.value[1] as num).toInt(),
          expectedDeviceId: expected.isEmpty || expected.startsWith('host:')
              ? null
              : expected,
        ),
      );
    }
    if (out.any((r) => r.ok)) {
      _lastSyncAt = DateTime.now();
      _setState(SyncConnectionState.idle);
    } else if (out.isNotEmpty) {
      _setState(SyncConnectionState.offline);
    }
    notifyListeners();
    return out;
  }

  Future<SyncSessionResult> syncNow(String host, int port) =>
      syncWith(host, port);

  /// Connects to one peer and runs the full exchange. Never throws: failures are reported.
  Future<SyncSessionResult> syncWith(
    String host,
    int port, {
    String? expectedDeviceId,
  }) async {
    if (_clientBusy) {
      return SyncSessionResult(
        peerDeviceId: expectedDeviceId ?? '',
        ok: false,
        error: 'جلسة مزامنة أخرى جارية',
      );
    }
    _clientBusy = true;
    final started = DateTime.now();
    _setState(SyncConnectionState.connecting);
    Socket? socket;
    _PeerLink? link;
    var peerDeviceId = expectedDeviceId ?? '';
    var pushed = 0, pulled = 0, conflicts = 0, sentFiles = 0, receivedFiles = 0;
    try {
      socket = await Socket.connect(
        host,
        port,
        timeout: const Duration(seconds: 8),
      );
      socket.setOption(SocketOption.tcpNoDelay, true);
      link = await _clientHandshake(socket, expectedDeviceId: expectedDeviceId);
      peerDeviceId = link.peerDeviceId;
      final peer = _peers[peerDeviceId];
      if (peer != null) {
        peer.lastAttempt = DateTime.now();
        peer.host = host;
        peer.port = port;
      } else {
        _registerPeer(peerDeviceId, link.peerName, host, port);
      }
      _setState(SyncConnectionState.syncing);

      if (!link.trusted) {
        final answer = link.pairingResponse;
        final pending =
            answer?['type'] == 'pair_pending' &&
            (answer?['request_id'] as String? ?? '').isNotEmpty;
        store.recordSyncEvent(
          direction: 'out',
          deviceId: peerDeviceId,
          detail: pending ? 'pairing requested' : 'pairing refused',
        );
        return SyncSessionResult(
          peerDeviceId: peerDeviceId,
          ok: false,
          pairingPending: pending,
          error: pending
              ? 'بانتظار موافقة المالك على الاقتران'
              : answer?['reason'] as String? ?? 'رفض الجهاز طلب الاقتران',
          durationMs: DateTime.now().difference(started).inMilliseconds,
        );
      }

      if (link.bootstrap != null) {
        _installBootstrap(link.bootstrap!);
      }

      // 1. push local operations
      for (var round = 0; round < maxPushRounds; round++) {
        final batch = await store.pendingEnvelopes(
          peerDeviceId: peerDeviceId,
          limit: batchLimit,
        );
        if (batch.isEmpty) break;
        await link.send({'type': 'push', 'batch': batch});
        final answer = await link.next();
        if (answer == null || answer['type'] != 'push_result') {
          throw StateError('رد غير متوقع على دفع العمليات');
        }
        final results = (answer['results'] as List? ?? const [])
            .cast<Map<String, Object?>>();
        var advanced = false;
        for (final r in results) {
          final opId = r['op_id'] as String? ?? '';
          final outcome = r['outcome'] as String? ?? '';
          if (outcome == 'applied' || outcome == 'duplicate') {
            store.markOperationSent(opId);
            pushed++;
            advanced = true;
          } else if (outcome == 'conflict') {
            store.markOperationSent(opId);
            conflicts++;
            advanced = true;
          } else {
            store.markOperationSent(
              opId,
              error: r['reason'] as String? ?? 'rejected',
            );
          }
        }
        if (!advanced) break;
      }

      // 2. pull the peer's commit log from our checkpoint
      for (var round = 0; round < maxPushRounds; round++) {
        final cursor = store.peerInboundSequence(peerDeviceId);
        await link.send({
          'type': 'pull',
          'after_sequence': cursor,
          'limit': batchLimit,
        });
        final answer = await link.next();
        if (answer == null || answer['type'] != 'ops') {
          throw StateError('رد غير متوقع على طلب السجل');
        }
        final batch = (answer['batch'] as List? ?? const [])
            .cast<Map<String, Object?>>();
        if (batch.isEmpty) break;
        var highest = cursor;
        SyncApplyResult? rejected;
        for (final wire in batch) {
          final result = await store.receiveEnvelope(
            wire,
            transportDeviceId: peerDeviceId,
          );
          final sequence = (wire['_sequence'] as num?)?.toInt() ?? 0;
          if (result.outcome == SyncOutcome.rejected) {
            rejected = result;
            break;
          }
          if (sequence > highest) highest = sequence;
          if (result.outcome == SyncOutcome.conflict) conflicts++;
          if (result.outcome == SyncOutcome.applied) pulled++;
        }
        if (highest > cursor) {
          store.recordInboundSequence(peerDeviceId, highest);
          await link.send({'type': 'ack', 'up_to_sequence': highest});
        }
        if (rejected != null) {
          throw StateError(
            'رفضت عملية مزامنة ${rejected.opId}: ${rejected.reason}',
          );
        }
        if (batch.length < batchLimit) break;
      }

      // 3. offer attachments the peer lacks
      if (store.deviceClinicalAccess(peerDeviceId)) {
        await link.send({'type': 'inventory_request'});
        final answer = await link.next();
        final remoteHashes = ((answer?['hashes'] as List?) ?? const [])
            .map((e) => e.toString())
            .toSet();
        // Peers that report attachment ids are matched per record, so the same file attached
        // to a second patient is still replicated. Older peers fall back to the hash.
        final remoteIds = answer?['ids'] is List
            ? ((answer!['ids'] as List).map((e) => e.toString()).toSet())
            : null;
        for (final row in store.database.query(
          'SELECT * FROM attachments ORDER BY created_at',
        )) {
          final known = remoteIds != null
              ? remoteIds.contains(row['id'] as String)
              : remoteHashes.contains(row['sha256'] as String);
          if (known) continue;
          final sent = await _sendAttachment(link, row, peerDeviceId);
          if (!sent) {
            throw StateError('فشل نقل مرفق مطلوب؛ لم تكتمل مزامنة الملفات');
          }
          sentFiles++;
        }
      }

      // 4. receive attachments we lack
      final myHashes = store.database
          .query('SELECT sha256 FROM attachments')
          .map((r) => r['sha256'] as String)
          .toList();
      final myIds = store.database
          .query('SELECT id FROM attachments')
          .map((r) => r['id'] as String)
          .toList();
      await link.send({
        'type': 'reverse_offers',
        'hashes': myHashes,
        'ids': myIds,
      });
      while (true) {
        final message = await link.next();
        if (message == null) {
          throw StateError('انقطع الاتصال قبل اكتمال نقل المرفقات');
        }
        if (message['type'] == 'reverse_done') {
          if ((message['failed_count'] as num?)?.toInt() != 0) {
            throw StateError('فشل نقل مرفق مطلوب من الجهاز المقابل');
          }
          break;
        }
        if (await _receiveAttachmentMessage(link, message, peerDeviceId)) {
          receivedFiles++;
        }
      }

      await link.send({'type': 'bye'});
      store.database.execute(
        'UPDATE devices SET last_seen=?,last_host=?,last_port=? WHERE id=?',
        [store.now, host, port, peerDeviceId],
      );
      store.recordSyncEvent(
        direction: 'out',
        deviceId: peerDeviceId,
        detail:
            'session ok pushed=$pushed pulled=$pulled conflicts=$conflicts files=$sentFiles/$receivedFiles '
            'ms=${DateTime.now().difference(started).inMilliseconds}',
      );
      final peerState = _peers[peerDeviceId];
      if (peerState != null) {
        peerState.lastSuccess = DateTime.now();
        peerState.lastError = '';
        peerState.failures = 0;
        peerState.nextRetry = null;
        peerState.appliedOps += pulled;
        peerState.sentOps += pushed;
        peerState.conflicts += conflicts;
      }
      final result = SyncSessionResult(
        peerDeviceId: peerDeviceId,
        ok: true,
        pushed: pushed,
        pulled: pulled,
        conflicts: conflicts,
        attachmentsSent: sentFiles,
        attachmentsReceived: receivedFiles,
        durationMs: DateTime.now().difference(started).inMilliseconds,
      );
      _results.add(result);
      return result;
    } catch (error) {
      final message = _safeError(error);
      _lastError = message;
      final peerState = _peers[peerDeviceId];
      if (peerState != null) {
        peerState.failures++;
        peerState.lastError = message;
        peerState.lastAttempt = DateTime.now();
        final backoff = min(
          300,
          5 * pow(2, min(peerState.failures, 6)),
        ).toInt();
        peerState.nextRetry = DateTime.now().add(Duration(seconds: backoff));
      }
      store.recordSyncEvent(
        direction: 'out',
        deviceId: peerDeviceId,
        detail: 'session failed: $message',
      );
      final result = SyncSessionResult(
        peerDeviceId: peerDeviceId,
        ok: false,
        pushed: pushed,
        pulled: pulled,
        conflicts: conflicts,
        error: message,
        durationMs: DateTime.now().difference(started).inMilliseconds,
      );
      _results.add(result);
      _setState(SyncConnectionState.error, error: message);
      return result;
    } finally {
      await link?.close();
      socket?.destroy();
      _clientBusy = false;
      if (_running && _state != SyncConnectionState.error) {
        _setState(SyncConnectionState.listening);
      }
      notifyListeners();
    }
  }

  String _safeError(Object error) {
    if (error is SocketException) {
      return 'تعذر الوصول إلى الجهاز عبر الشبكة: تحقق من اتصال Wi-Fi وجدار الحماية';
    }
    if (error is TimeoutException) {
      return 'انتهت مهلة الاتصال بالجهاز: تأكد من تشغيل التطبيق على الجهاز المقابل';
    }
    if (error is SecretBoxAuthenticationError) {
      return 'رسالة غير موثقة؛ تم إغلاق الجلسة لأسباب أمنية';
    }
    if (error is StateError) {
      final msg = error.message;
      if (msg.contains('رفضت عملية مزامنة')) {
        return 'توقفت المزامنة عند عملية واردة مرفوضة؛ لم تُحرّك نقطة التقدم وستُعاد المحاولة بعد معالجة السبب';
      }
      if (msg.contains('reject') || msg.contains('رفض')) {
        if (msg.contains('clinic')) {
          return 'رفض الجهاز الاتصال: معرّف العيادة غير متطابق بين الجهازين';
        }
        if (msg.contains('schema')) {
          return 'رفض الجهاز الاتصال: إصدار قاعدة البيانات غير متطابق؛ يرجى تحديث التطبيق';
        }
        if (msg.contains('protocol')) {
          return 'رفض الجهاز الاتصال: إصدار بروتوكول المزامنة غير متوافق';
        }
        if (msg.contains('signature')) {
          return 'رفض الجهاز الاتصال: توقيع هوية الجهاز غير صالح أو غير معتمد';
        }
        if (msg.contains('untrusted')) {
          return 'رفض الجهاز الاتصال: الجهاز غير معتمد بعد من قِبل مالك العيادة';
        }
        if (msg.contains('busy')) {
          return 'رفض الجهاز الاتصال: الجهاز الآخر مشغول بجلسة مزامنة حالياً';
        }
      }
      return msg;
    }
    return 'فشل المزامنة';
  }

  // ------------------------------------------------------------------ handshake

  Future<_PeerLink> _clientHandshake(
    Socket socket, {
    String? expectedDeviceId,
  }) async {
    final ephemeral = await X25519().newKeyPair();
    final xPublic = await ephemeral.extractPublicKey();
    final nonce = _randomBytes(16);
    final hello = <String, Object?>{
      'type': 'hello',
      'protocol_version': ClinicStore.protocolVersion,
      'min_protocol': ClinicStore.minimumProtocolVersion,
      'clinic_id': store.configured ? store.clinicId : '',
      'device_id': store.identity.deviceId,
      'device_name': store.identity.name,
      'platform': store.identity.platform,
      'public_key': store.identity.publicKey,
      'schema_version': ClinicDatabase.latestSchemaVersion,
      'policy_version': store.policyVersion,
      'coordinator_epoch': store.coordinatorEpoch,
      'x_public': base64Encode(xPublic.bytes),
      'nonce': base64Encode(nonce),
      'listen_port': _boundPort,
    };
    hello['signature'] = await store.identity.sign(
      utf8.encode(canonicalJson(hello)),
    );
    final link = _PeerLink(socket, readTimeout: frameTimeout);
    await link.sendRaw(hello);
    final ack = await link.nextRaw();
    if (ack == null) throw StateError('أغلق الجهاز الاتصال قبل المصافحة');
    if (ack['type'] == 'reject') {
      throw StateError('رفض الجهاز الاتصال: ${ack['reason']}');
    }
    if (ack['type'] != 'hello_ack') throw StateError('مصافحة غير صالحة');

    final peerId = ack['device_id'] as String? ?? '';
    if (peerId.isEmpty) throw StateError('هوية الجهاز المقابل مفقودة');
    if (expectedDeviceId != null &&
        expectedDeviceId.isNotEmpty &&
        expectedDeviceId != peerId) {
      throw StateError('هوية الجهاز لا تطابق العنوان المتوقع');
    }
    final ackUnsigned = Map<String, Object?>.from(ack)..remove('signature');
    final pinned =
        store.devicePublicKey(peerId) ?? ack['public_key'] as String? ?? '';
    if (pinned.isEmpty) throw StateError('المفتاح العام للجهاز المقابل مفقود');
    final valid = await DeviceIdentity.verify(
      publicKeyBase64: pinned,
      bytes: utf8.encode(canonicalJson(ackUnsigned)),
      signatureBase64: ack['signature'] as String? ?? '',
    );
    if (!valid) {
      throw StateError('توقيع الجهاز المقابل غير صالح؛ تم رفض الاتصال');
    }
    final peerFingerprint = DeviceIdentity.fingerprintFor(base64Decode(pinned));
    if (!fingerprintConfirmed(peerId, peerFingerprint)) {
      _registerPeer(
        peerId,
        ack['device_name'] as String? ?? '',
        socket.remoteAddress.address,
        (ack['listen_port'] as num?)?.toInt() ?? port,
        fingerprint: peerFingerprint,
      );
      throw StateError('يجب التحقق من بصمة الجهاز أولاً: $peerFingerprint');
    }
    final protocol = (ack['protocol_version'] as num?)?.toInt() ?? 0;
    final minimumProtocol = (ack['min_protocol'] as num?)?.toInt() ?? protocol;
    if (!_protocolRangesOverlap(minimumProtocol, protocol)) {
      throw StateError('إصدار بروتوكول غير متوافق');
    }
    final schema = (ack['schema_version'] as num?)?.toInt() ?? 0;
    if (schema != ClinicDatabase.latestSchemaVersion) {
      throw StateError(
        'إصدار قاعدة البيانات غير متطابق؛ حدّث التطبيق على الجهازين قبل المزامنة',
      );
    }
    final channel = await SecureChannel.derive(
      localEphemeral: ephemeral,
      remotePublicBytes: base64Decode(ack['x_public'] as String),
      transcript: canonicalJson({
        'client': hello..remove('signature'),
        'server': ackUnsigned,
      }),
      role: SecureChannelRole.initiator,
    );
    link.channel = channel;
    link.peerDeviceId = peerId;
    link.peerName = ack['device_name'] as String? ?? '';
    link.trusted = ack['trusted'] == true;

    if (!link.trusted) {
      // An untrusted device may only ask for pairing; it never opens a data session.
      await link.send({'type': 'pair_request', 'code': pairingCode});
      final answer = await link.next();
      if (answer == null) throw StateError('انقطعت الجلسة قبل رد الاقتران');
      if (answer['type'] == 'bootstrap') {
        // The owner approved while this handshake was in flight.
        link.bootstrap = answer;
        link.trusted = true;
        final ready = await link.next();
        if (ready == null || ready['type'] != 'session_ready') {
          throw StateError('لم يكتمل تمهيد الجهاز الجديد');
        }
      } else {
        link.pairingResponse = answer;
      }
      return link;
    }

    await link.send({
      'type': 'session_start',
      'needs_bootstrap': !store.configured,
    });
    final start = await link.next();
    if (start == null) throw StateError('انقطعت الجلسة بعد المصافحة');
    if (start['type'] == 'reject') {
      throw StateError('رفض الجهاز الجلسة: ${start['reason']}');
    }
    if (start['type'] == 'bootstrap') {
      link.bootstrap = start;
      final ready = await link.next();
      if (ready == null || ready['type'] != 'session_ready') {
        throw StateError('لم يكتمل تمهيد الجهاز الجديد');
      }
    } else if (start['type'] != 'session_ready') {
      throw StateError('رد غير متوقع على بدء الجلسة');
    }
    return link;
  }

  Future<void> _handleIncoming(Socket socket) async {
    socket.setOption(SocketOption.tcpNoDelay, true);
    final link = _PeerLink(socket, readTimeout: frameTimeout);
    String peerDeviceId = '';
    var ownsServerSession = false;
    try {
      if (_serverBusy) {
        await link.sendRaw({'type': 'reject', 'reason': 'busy'});
        return;
      }
      _serverBusy = true;
      ownsServerSession = true;
      final hello = await link.nextRaw();
      if (hello == null || hello['type'] != 'hello') {
        await link.sendRaw({'type': 'reject', 'reason': 'handshake'});
        return;
      }
      peerDeviceId = hello['device_id'] as String? ?? '';
      if (peerDeviceId.isEmpty || peerDeviceId == store.identity.deviceId) {
        await link.sendRaw({'type': 'reject', 'reason': 'identity'});
        return;
      }
      final peerMaximumProtocol =
          (hello['protocol_version'] as num?)?.toInt() ?? 0;
      final peerMinimumProtocol =
          (hello['min_protocol'] as num?)?.toInt() ?? peerMaximumProtocol;
      if (!_protocolRangesOverlap(peerMinimumProtocol, peerMaximumProtocol)) {
        store.recordSyncEvent(
          direction: 'in',
          deviceId: peerDeviceId,
          detail: 'handshake rejected: protocol',
        );
        await link.sendRaw({'type': 'reject', 'reason': 'protocol'});
        return;
      }
      final helloClinic = hello['clinic_id'] as String? ?? '';
      if (helloClinic.isNotEmpty && helloClinic != store.clinicId) {
        await link.sendRaw({'type': 'reject', 'reason': 'clinic'});
        return;
      }
      if (((hello['schema_version'] as num?)?.toInt() ?? 0) !=
          ClinicDatabase.latestSchemaVersion) {
        store.recordSyncEvent(
          direction: 'in',
          deviceId: peerDeviceId,
          detail: 'handshake rejected: schema',
        );
        await link.sendRaw({'type': 'reject', 'reason': 'schema'});
        return;
      }
      final known = store.devicePublicKey(peerDeviceId);
      final pinned = known ?? hello['public_key'] as String? ?? '';
      final helloUnsigned = Map<String, Object?>.from(hello)
        ..remove('signature');
      final valid = pinned.isEmpty
          ? false
          : await DeviceIdentity.verify(
              publicKeyBase64: pinned,
              bytes: utf8.encode(canonicalJson(helloUnsigned)),
              signatureBase64: hello['signature'] as String? ?? '',
            );
      if (!valid) {
        store.recordSyncEvent(
          direction: 'in',
          deviceId: peerDeviceId,
          detail: 'handshake rejected: signature',
        );
        await link.sendRaw({'type': 'reject', 'reason': 'signature'});
        return;
      }
      final trusted = store.isDeviceTrusted(peerDeviceId);
      final peerPort = (hello['listen_port'] as num?)?.toInt() ?? 0;
      if (trusted) {
        _registerPeer(
          peerDeviceId,
          hello['device_name'] as String? ?? '',
          socket.remoteAddress.address,
          peerPort > 0 ? peerPort : port,
          fingerprint: DeviceIdentity.fingerprintFor(base64Decode(pinned)),
        );
        store.database.execute(
          'UPDATE devices SET last_seen=?,last_host=?,last_port=? WHERE id=?',
          [store.now, socket.remoteAddress.address, peerPort, peerDeviceId],
        );
      }

      final ephemeral = await X25519().newKeyPair();
      final xPublic = await ephemeral.extractPublicKey();
      final ack = <String, Object?>{
        'type': 'hello_ack',
        'protocol_version': ClinicStore.protocolVersion,
        'min_protocol': ClinicStore.minimumProtocolVersion,
        'clinic_id': store.clinicId,
        'device_id': store.identity.deviceId,
        'device_name': store.identity.name,
        'platform': store.identity.platform,
        'public_key': store.identity.publicKey,
        'schema_version': ClinicDatabase.latestSchemaVersion,
        'policy_version': store.policyVersion,
        'coordinator_epoch': store.coordinatorEpoch,
        'trusted': trusted,
        'fingerprint': store.identity.fingerprint,
        'listen_port': _boundPort,
        'x_public': base64Encode(xPublic.bytes),
        'nonce': base64Encode(_randomBytes(16)),
      };
      ack['signature'] = await store.identity.sign(
        utf8.encode(canonicalJson(ack)),
      );
      await link.sendRaw(ack);
      link.channel = await SecureChannel.derive(
        localEphemeral: ephemeral,
        remotePublicBytes: base64Decode(hello['x_public'] as String),
        transcript: canonicalJson({
          'client': helloUnsigned,
          'server': ack..remove('signature'),
        }),
        role: SecureChannelRole.responder,
      );
      link.peerDeviceId = peerDeviceId;
      link.peerName = hello['device_name'] as String? ?? '';
      link.trusted = trusted;

      final start = await link.next();
      if (start == null) return;
      if (start['type'] == 'pair_request') {
        if (!await _handlePairRequest(link, hello, start)) return;
        _setState(SyncConnectionState.syncing);
        await _serveSession(link, peerDeviceId);
        return;
      }
      if (start['type'] != 'session_start') {
        await link.send({'type': 'reject', 'reason': 'session'});
        return;
      }
      if (!trusted) {
        await link.send({'type': 'reject', 'reason': 'untrusted'});
        return;
      }
      if (!store.syncEnabled) {
        await link.send({'type': 'reject', 'reason': 'sync_disabled'});
        return;
      }
      if (start['needs_bootstrap'] == true) {
        await link.send(_bootstrapPayload(peerDeviceId));
      }
      await link.send({'type': 'session_ready'});
      _serverBusy = true;
      _setState(SyncConnectionState.syncing);
      await _serveSession(link, peerDeviceId);
    } catch (error) {
      store.recordSyncEvent(
        direction: 'in',
        deviceId: peerDeviceId,
        detail: 'session failed: ${_safeError(error)}',
      );
    } finally {
      if (ownsServerSession) {
        _serverBusy = false;
      }
      await link.close();
      socket.destroy();
      if (_running && ownsServerSession) {
        _setState(SyncConnectionState.listening);
      }
      notifyListeners();
    }
  }

  bool _protocolRangesOverlap(int peerMinimum, int peerMaximum) {
    if (peerMinimum <= 0 || peerMaximum < peerMinimum) return false;
    return peerMaximum >= ClinicStore.minimumProtocolVersion &&
        ClinicStore.protocolVersion >= peerMinimum;
  }

  /// Returns true when the device may continue into a data session.
  Future<bool> _handlePairRequest(
    _PeerLink link,
    Map<String, Object?> hello,
    Map<String, Object?> message,
  ) async {
    final deviceId = hello['device_id'] as String;
    if (store.isDeviceTrusted(deviceId)) {
      await link.send(_bootstrapPayload(deviceId));
      await link.send({'type': 'session_ready'});
      return true;
    }
    final code = (message['code'] as String?) ?? '';
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      await link.send({
        'type': 'pair_pending',
        'reason': 'رمز الاقتران غير صالح',
      });
      return false;
    }
    try {
      final request = store.createPairingRequest(
        deviceId: deviceId,
        name: hello['device_name'] as String? ?? 'جهاز جديد',
        platform: hello['platform'] as String? ?? 'other',
        publicKey: hello['public_key'] as String,
        xPublicKey: hello['x_public'] as String? ?? '',
        fingerprint: DeviceIdentity.fingerprintFor(
          base64Decode(hello['public_key'] as String),
        ),
        code: code,
      );
      await link.send({
        'type': 'pair_pending',
        'request_id': request['id'],
        'expires_at': request['expires_at'],
        'coordinator_fingerprint': store.identity.fingerprint,
      });
    } on StateError catch (error) {
      await link.send({'type': 'pair_pending', 'reason': error.message});
    }
    return false;
  }

  /// Clinic identity, accounts and public trust data for an approved device.
  /// Sent only inside the encrypted channel, never over plaintext TCP.
  Map<String, Object?> _bootstrapPayload(String deviceId) {
    final settings = store.database.query(
      "SELECT k,v FROM settings WHERE k NOT LIKE 'license_%'",
    );
    final users = store.database.query(
      'SELECT id,name,role,pass_hash,pass_salt,pass_iterations,specialty,active,created_at FROM users WHERE active=1',
    );
    final devices = store.database.query(
      "SELECT id,name,platform,public_key,x_public_key,fingerprint,status,role,clinical_access,joined_at,approved_by "
      "FROM devices WHERE status='active'",
    );
    return {
      'type': 'bootstrap',
      'settings': settings,
      'users': users,
      'devices': devices,
      'coordinator_device_id': store.coordinatorDeviceId,
      'coordinator_epoch': store.coordinatorEpoch,
      'schema_version': ClinicDatabase.latestSchemaVersion,
    };
  }

  void _installBootstrap(Map<String, Object?> payload) {
    if (store.configured) return;
    final settings = (payload['settings'] as List? ?? const [])
        .cast<Map<String, Object?>>();
    final users = (payload['users'] as List? ?? const [])
        .cast<Map<String, Object?>>();
    final devices = (payload['devices'] as List? ?? const [])
        .cast<Map<String, Object?>>();
    store.database.transaction(() {
      for (final row in settings) {
        store.database.execute(
          'INSERT INTO settings(k,v) VALUES(?,?) ON CONFLICT(k) DO UPDATE SET v=excluded.v',
          [row['k'], row['v']],
        );
      }
      for (final row in users) {
        final columns = row.keys.toList();
        store.database.execute(
          'INSERT OR REPLACE INTO users(${columns.join(',')}) VALUES(${List.filled(columns.length, '?').join(',')})',
          row.values.toList(),
        );
      }
      for (final row in devices) {
        final columns = row.keys.toList();
        store.database.execute(
          'INSERT OR REPLACE INTO devices(${columns.join(',')}) VALUES(${List.filled(columns.length, '?').join(',')})',
          row.values.toList(),
        );
      }
      store.database.execute(
        "UPDATE settings SET v='1' WHERE k='sync_enabled'",
      );
      store.audit(
        'sync.bootstrap',
        store.identity.deviceId,
        details: 'clinic identity received from coordinator',
      );
    });
    store.updated();
  }

  // ------------------------------------------------------------------ serving

  Future<void> _serveSession(_PeerLink link, String peerDeviceId) async {
    var sentFiles = 0;
    var receivedFiles = 0;
    while (true) {
      final message = await link.next();
      if (message == null) break;
      switch (message['type'] as String? ?? '') {
        case 'push':
          final batch = (message['batch'] as List? ?? const [])
              .cast<Map<String, Object?>>();
          final results = <Map<String, Object?>>[];
          for (final wire in batch) {
            final result = await store.receiveEnvelope(
              wire,
              transportDeviceId: peerDeviceId,
            );
            results.add({
              'op_id': result.opId,
              'outcome': result.outcome.name,
              'reason': result.reason,
            });
          }
          await link.send({'type': 'push_result', 'results': results});
        case 'pull':
          final after = (message['after_sequence'] as num?)?.toInt();
          final limit = (message['limit'] as num?)?.toInt() ?? batchLimit;
          final batch = await store.replayLog(
            peerDeviceId: peerDeviceId,
            afterSequence: after,
            limit: limit.clamp(1, batchLimit),
          );
          await link.send({
            'type': 'ops',
            'batch': batch,
            'head_sequence': store.logHeadSequence,
          });
        case 'ack':
          store.acknowledgePeer(
            peerDeviceId,
            (message['up_to_sequence'] as num?)?.toInt() ?? 0,
          );
        case 'inventory_request':
          final allowed = store.deviceClinicalAccess(peerDeviceId);
          await link.send({
            'type': 'inventory',
            'hashes': allowed
                ? store.database
                      .query('SELECT sha256 FROM attachments')
                      .map((r) => r['sha256'])
                      .toList()
                : const <String>[],
            'ids': allowed
                ? store.database
                      .query('SELECT id FROM attachments')
                      .map((r) => r['id'])
                      .toList()
                : const <String>[],
          });
        case 'attachment_offer':
        case 'chunk':
        case 'attachment_done':
          if (await _receiveAttachmentMessage(link, message, peerDeviceId)) {
            receivedFiles++;
          }
        case 'reverse_offers':
          var failedFiles = 0;
          final have = ((message['hashes'] as List?) ?? const [])
              .map((e) => e.toString())
              .toSet();
          final haveIds = message['ids'] is List
              ? (message['ids'] as List).map((e) => e.toString()).toSet()
              : null;
          if (store.deviceClinicalAccess(peerDeviceId)) {
            for (final row in store.database.query(
              'SELECT * FROM attachments ORDER BY created_at',
            )) {
              final known = haveIds != null
                  ? haveIds.contains(row['id'] as String)
                  : have.contains(row['sha256'] as String);
              if (known) continue;
              if (await _sendAttachment(link, row, peerDeviceId)) {
                sentFiles++;
              } else {
                failedFiles++;
              }
            }
          }
          await link.send({'type': 'reverse_done', 'failed_count': failedFiles});
        case 'bye':
          store.recordSyncEvent(
            direction: 'in',
            deviceId: peerDeviceId,
            detail: 'session served files=$sentFiles/$receivedFiles',
          );
          return;
        default:
          await link.send({'type': 'reject', 'reason': 'message_type'});
          return;
      }
    }
  }

  // ------------------------------------------------------------------ attachments

  Future<bool> _sendAttachment(
    _PeerLink link,
    Map<String, Object?> row,
    String peerDeviceId,
  ) async {
    final id = row['id'] as String;
    final sha = row['sha256'] as String;
    final size = (row['size_bytes'] as num).toInt();
    final transferId = store.startTransfer(
      attachmentId: id,
      peerDeviceId: peerDeviceId,
      direction: 'out',
      totalBytes: size,
      sha256: sha,
      chunkSize: chunkSize,
    );
    List<int> bytes;
    try {
      bytes = await store.readAttachmentBytes(id);
    } catch (_) {
      store.updateTransfer(
        transferId,
        state: 'failed',
        error: 'الملف غير قابل للقراءة',
      );
      return false;
    }
    store.updateTransfer(transferId, state: 'transferring');
    await link.send({
      'type': 'attachment_offer',
      'id': id,
      'patient_id': row['patient_id'],
      'filename': row['filename'],
      'mime': row['mime'],
      'category': row['category'],
      'sha256': sha,
      'size_bytes': size,
      'chunk_size': chunkSize,
      'created_by': row['created_by'],
      'created_at': row['created_at'],
    });
    final answer = await link.next();
    if (answer == null) throw StateError('انقطع الاتصال أثناء نقل المرفق');
    if (answer['type'] == 'attachment_reject') {
      store.updateTransfer(
        transferId,
        state: 'paused',
        error: answer['reason'] as String? ?? 'مرفوض',
      );
      return false;
    }
    if (answer['type'] != 'attachment_accept') {
      throw StateError('رد غير متوقع على عرض المرفق');
    }
    var offset = (answer['offset'] as num?)?.toInt() ?? 0;
    if (offset < 0 || offset > bytes.length) offset = 0;
    var index = offset ~/ chunkSize;
    while (offset < bytes.length) {
      final end = min(offset + chunkSize, bytes.length);
      final slice = bytes.sublist(offset, end);
      final digest = await Sha256().hash(slice);
      await link.send({
        'type': 'chunk',
        'id': id,
        'index': index,
        'offset': offset,
        'sha256': hexEncode(digest.bytes),
        'data': base64Encode(slice),
      });
      offset = end;
      index++;
      store.updateTransfer(transferId, transferredBytes: offset);
    }
    await link.send({
      'type': 'attachment_done',
      'id': id,
      'sha256': sha,
      'size_bytes': bytes.length,
    });
    final verified = await link.next();
    if (verified == null || verified['type'] != 'attachment_verified') {
      store.updateTransfer(
        transferId,
        state: 'failed',
        error: 'لم يتحقق الطرف الآخر من البصمة',
      );
      return false;
    }
    store.updateTransfer(
      transferId,
      transferredBytes: bytes.length,
      state: 'verified',
    );
    return true;
  }

  /// Handles one inbound attachment message. Returns true when a file was completed.
  Future<bool> _receiveAttachmentMessage(
    _PeerLink link,
    Map<String, Object?> message,
    String peerDeviceId,
  ) async {
    final type = message['type'] as String? ?? '';
    final id = message['id'] as String? ?? '';
    if (id.isEmpty) return false;
    if (!_mayReceiveClinical) {
      if (type == 'attachment_offer') {
        await link.send({
          'type': 'attachment_reject',
          'id': id,
          'reason': 'هذا الجهاز غير مرخص له بالبيانات السريرية',
        });
      }
      return false;
    }
    final dir = await store.attachmentDirectory();
    final staging = Directory('$dir${Platform.pathSeparator}incoming');
    if (!await staging.exists()) await staging.create(recursive: true);
    final part = File('${staging.path}${Platform.pathSeparator}$id.part');

    if (type == 'attachment_offer') {
      if (!const {'clinical', 'administrative'}.contains(message['category'])) {
        await link.send({'type': 'attachment_reject', 'id': id, 'reason': 'تصنيف مرفق غير صالح'});
        return false;
      }
      final patientId = message['patient_id'] as String? ?? '';
      if (store.database.query('SELECT id FROM patients WHERE id=?', [
        patientId,
      ]).isEmpty) {
        await link.send({
          'type': 'attachment_reject',
          'id': id,
          'reason': 'سجل المريض لم يصل بعد',
        });
        return false;
      }
      if (store.database.query('SELECT id FROM attachments WHERE id=?', [
        id,
      ]).isNotEmpty) {
        await link.send({'type': 'attachment_verified', 'id': id});
        return false;
      }
      final size = (message['size_bytes'] as num?)?.toInt() ?? 0;
      if (size <= 0 || size > 25 * 1024 * 1024) {
        await link.send({
          'type': 'attachment_reject',
          'id': id,
          'reason': 'حجم المرفق غير مقبول',
        });
        return false;
      }
      final transferId = store.startTransfer(
        attachmentId: id,
        peerDeviceId: peerDeviceId,
        direction: 'in',
        totalBytes: size,
        sha256: message['sha256'] as String? ?? '',
        chunkSize: (message['chunk_size'] as num?)?.toInt() ?? chunkSize,
      );
      var offset = await part.exists() ? await part.length() : 0;
      if (offset > size) {
        // Stale/oversized partial file from an earlier offer: restart cleanly.
        await part.delete();
        offset = 0;
      }
      store.setTransferMeta(
        transferId,
        jsonEncode({...message, 'transfer_id': transferId}),
      );
      store.updateTransfer(
        transferId,
        transferredBytes: offset,
        state: 'transferring',
      );
      await link.send({
        'type': 'attachment_accept',
        'id': id,
        'offset': offset,
      });
      return false;
    }

    final metaRaw = store.transferMeta(id);
    if (metaRaw == null) {
      if (type == 'chunk') {
        await link.send({
          'type': 'attachment_reject',
          'id': id,
          'reason': 'عرض مرفق مفقود',
        });
      }
      return false;
    }
    final meta = jsonDecode(metaRaw) as Map<String, Object?>;
    final transferId = meta['transfer_id'] as String;
    final expectedSize = (meta['size_bytes'] as num).toInt();

    if (type == 'chunk') {
      final offset = (message['offset'] as num?)?.toInt() ?? -1;
      final data = base64Decode(message['data'] as String? ?? '');
      final current = await part.exists() ? await part.length() : 0;
      if (offset != current) {
        store.updateTransfer(
          transferId,
          state: 'paused',
          error: 'ترتيب الأجزاء غير مطابق',
        );
        await link.send({
          'type': 'attachment_reject',
          'id': id,
          'reason': 'ترتيب الأجزاء غير مطابق',
        });
        return false;
      }
      final digest = await Sha256().hash(data);
      if (hexEncode(digest.bytes) != message['sha256']) {
        store.updateTransfer(
          transferId,
          state: 'failed',
          error: 'بصمة الجزء غير مطابقة',
        );
        await link.send({
          'type': 'attachment_reject',
          'id': id,
          'reason': 'بصمة الجزء غير مطابقة',
        });
        return false;
      }
      if (current + data.length > expectedSize) {
        store.updateTransfer(
          transferId,
          state: 'failed',
          error: 'حجم أكبر من المعلن',
        );
        await link.send({
          'type': 'attachment_reject',
          'id': id,
          'reason': 'حجم أكبر من المعلن',
        });
        return false;
      }
      await part.writeAsBytes(data, mode: FileMode.append, flush: true);
      store.updateTransfer(transferId, transferredBytes: current + data.length);
      return false;
    }

    if (type == 'attachment_done') {
      final bytes = await part.exists()
          ? await part.readAsBytes()
          : Uint8List(0);
      final digest = await Sha256().hash(bytes);
      final sha = hexEncode(digest.bytes);
      if (bytes.length != expectedSize || sha != (meta['sha256'] as String)) {
        store.updateTransfer(
          transferId,
          state: 'failed',
          error: 'بصمة الملف النهائية غير مطابقة',
        );
        await part.delete();
        await link.send({
          'type': 'attachment_reject',
          'id': id,
          'reason': 'بصمة الملف النهائية غير مطابقة',
        });
        return false;
      }
      final ref = '$sha.enc';
      final target = File('$dir${Platform.pathSeparator}$ref');
      // Write to a temp file and rename: a crash must never leave a truncated
      // `<sha>.enc` that a later transfer would treat as already present.
      if (!await target.exists() || await target.length() < 28) {
        final box = await AesGcm.with256bits().encrypt(
          bytes,
          secretKey: SecretKey(hexDecode(store.database.keyHex)),
        );
        final tmp = File(
          '${target.path}.${DateTime.now().microsecondsSinceEpoch}.tmp',
        );
        await tmp.writeAsBytes([
          ...box.nonce,
          ...box.mac.bytes,
          ...box.cipherText,
        ], flush: true);
        await tmp.rename(target.path);
      }
      store.database.transaction(() {
        store.database.execute(
          'INSERT OR REPLACE INTO attachments(id,patient_id,filename,mime,sha256,size_bytes,storage_ref,created_by,created_at,category) '
          'VALUES(?,?,?,?,?,?,?,?,?,?)',
          [
            id,
            meta['patient_id'],
            meta['filename'],
            meta['mime'],
            sha,
            bytes.length,
            ref,
            meta['created_by'],
            meta['created_at'],
            meta['category'],
          ],
        );
        store.audit(
          'attachment.sync',
          id,
          details: 'from=$peerDeviceId bytes=${bytes.length}',
        );
      });
      await part.delete();
      store.updateTransfer(
        transferId,
        transferredBytes: bytes.length,
        state: 'verified',
      );
      store.updated();
      await link.send({'type': 'attachment_verified', 'id': id});
      return true;
    }
    return false;
  }

  bool get _mayReceiveClinical {
    final rows = store.database.query(
      'SELECT clinical_access FROM devices WHERE id=?',
      [store.identity.deviceId],
    );
    return rows.isEmpty ? true : rows.first['clinical_access'] == 1;
  }

  static List<int> _randomBytes(int length) {
    final rng = Random.secure();
    return List<int>.generate(length, (_) => rng.nextInt(256));
  }
}

/// One connection: length-prefixed JSON frames, sealed once the channel is derived.
class _PeerLink {
  _PeerLink(Socket socket, {required Duration readTimeout})
    : _socket = socket,
      _readTimeout = readTimeout,
      _iterator = StreamIterator<Map<String, Object?>>(_frameStream(socket));

  final Socket _socket;
  final Duration _readTimeout;
  final StreamIterator<Map<String, Object?>> _iterator;
  SecureChannel? channel;
  String peerDeviceId = '';
  String peerName = '';
  bool trusted = false;
  Map<String, Object?>? bootstrap;
  Map<String, Object?>? pairingResponse;
  bool _closed = false;

  Future<Map<String, Object?>?> nextRaw() async =>
      await _iterator.moveNext().timeout(_readTimeout)
      ? _iterator.current
      : null;

  Future<Map<String, Object?>?> next() async {
    final raw = await nextRaw();
    if (raw == null) return null;
    final current = channel;
    return current == null ? raw : await current.open(raw);
  }

  Future<void> sendRaw(Map<String, Object?> message) =>
      _write(_socket, message);

  Future<void> send(Map<String, Object?> message) async {
    final current = channel;
    await _write(
      _socket,
      current == null ? message : await current.seal(message),
    );
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    channel?.close();
    await _iterator.cancel();
    _socket.destroy();
  }

  static Future<void> _write(
    Socket socket,
    Map<String, Object?> message,
  ) async {
    final bytes = utf8.encode(jsonEncode(message));
    if (bytes.length > SyncService.maxFrameBytes) {
      throw StateError('حجم الرسالة يتجاوز الحد المسموح');
    }
    final header = ByteData(4)..setUint32(0, bytes.length);
    socket.add(header.buffer.asUint8List());
    socket.add(bytes);
    await socket.flush();
  }

  static Stream<Map<String, Object?>> _frameStream(Socket socket) async* {
    var pending = Uint8List(0);
    await for (final chunk in socket) {
      pending = Uint8List.fromList([...pending, ...chunk]);
      var offset = 0;
      while (pending.length - offset >= 4) {
        final length = ByteData.sublistView(
          pending,
          offset,
          offset + 4,
        ).getUint32(0);
        if (length == 0 || length > SyncService.maxFrameBytes) {
          throw StateError('إطار غير صالح الحجم');
        }
        if (pending.length - offset - 4 < length) break;
        final body = Uint8List.sublistView(
          pending,
          offset + 4,
          offset + 4 + length,
        );
        offset += 4 + length;
        final decoded = jsonDecode(utf8.decode(body));
        if (decoded is! Map<String, Object?>) {
          throw StateError('إطار ليس كائن JSON');
        }
        yield decoded;
      }
      if (offset > 0) pending = Uint8List.sublistView(pending, offset);
    }
  }
}
