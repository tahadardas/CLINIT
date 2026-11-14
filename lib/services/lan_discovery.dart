/// DNS-SD discovery for CLINIT. Only `service_type`, `protocol_version`, `clinic_alias`
/// and the endpoint are published — never patient names, record counts or secrets
/// (docs/03 §2). A discovered name is a hint, not trust: the transport authenticates
/// the device key afterwards.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

const String kServiceType = '_clinit._tcp.local';
const int kMdnsPort = 5353;
const String kMdnsGroup = '224.0.0.251';

class DiscoveredPeer {
  const DiscoveredPeer({
    required this.deviceId,
    required this.alias,
    required this.fingerprint,
    required this.protocolVersion,
    required this.host,
    required this.port,
    required this.seenAt,
  });

  final String deviceId;
  final String alias;
  final String fingerprint;
  final int protocolVersion;
  final String host;
  final int port;
  final DateTime seenAt;
}

// ---------------------------------------------------------------------- wire format

int _typeOf(String name) => switch (name) {
      'A' => 1,
      'PTR' => 12,
      'TXT' => 16,
      'SRV' => 33,
      _ => 0,
    };

void _writeName(BytesBuilder out, String name) {
  for (final label in name.split('.')) {
    if (label.isEmpty) continue;
    final bytes = utf8.encode(label);
    if (bytes.length > 63) throw ArgumentError('label DNS طويل جداً');
    out.addByte(bytes.length);
    out.add(bytes);
  }
  out.addByte(0);
}

void _writeU16(BytesBuilder out, int value) {
  out.addByte((value >> 8) & 0xff);
  out.addByte(value & 0xff);
}

void _writeU32(BytesBuilder out, int value) {
  for (var i = 3; i >= 0; i--) {
    out.addByte((value >> (8 * i)) & 0xff);
  }
}

void _writeRdata(BytesBuilder out, List<int> rdata) {
  _writeU16(out, rdata.length);
  out.add(rdata);
}

List<int> _txtRdata(Map<String, String> txt) {
  final out = BytesBuilder();
  for (final e in txt.entries) {
    final bytes = utf8.encode('${e.key}=${e.value}');
    if (bytes.length > 255) continue;
    out.addByte(bytes.length);
    out.add(bytes);
  }
  if (out.isEmpty) out.addByte(0);
  return out.takeBytes();
}

List<int> _srvRdata(int port, String target) {
  final out = BytesBuilder();
  _writeU16(out, 0);
  _writeU16(out, 0);
  _writeU16(out, port);
  _writeName(out, target);
  return out.takeBytes();
}

/// PTR query for the CLINIT service. `id` is 0 as required for multicast queries.
Uint8List buildQuery({String service = kServiceType}) {
  final out = BytesBuilder();
  _writeU16(out, 0);
  _writeU16(out, 0x0000);
  _writeU16(out, 1);
  _writeU16(out, 0);
  _writeU16(out, 0);
  _writeU16(out, 0);
  _writeName(out, service);
  _writeU16(out, _typeOf('PTR'));
  _writeU16(out, 0x8001); // unicast-response bit + IN
  return out.takeBytes();
}

/// Full answer set: PTR + SRV + TXT + A, so one packet is enough for a browser.
Uint8List buildAnnouncement({
  required String deviceId,
  required String alias,
  required String fingerprint,
  required int protocolVersion,
  required int port,
  required InternetAddress address,
  bool response = true,
  int ttl = 120,
}) {
  final instance = '$deviceId.$kServiceType';
  final host = '$deviceId.local';
  final out = BytesBuilder();
  _writeU16(out, 0);
  _writeU16(out, response ? 0x8400 : 0x0000);
  _writeU16(out, 0);
  _writeU16(out, 4);
  _writeU16(out, 0);
  _writeU16(out, 0);

  void record(String name, String type, List<int> rdata) {
    _writeName(out, name);
    _writeU16(out, _typeOf(type));
    _writeU16(out, type == 'TXT' ? 0x8001 : 0x0001);
    _writeU32(out, ttl);
    _writeRdata(out, rdata);
  }

  final ptr = BytesBuilder();
  _writeName(ptr, instance);
  record(kServiceType, 'PTR', ptr.takeBytes());
  record(instance, 'SRV', _srvRdata(port, host));
  record(instance, 'TXT', _txtRdata({
    'pv': '$protocolVersion',
    'alias': alias,
    'fp': fingerprint,
  }));
  record(host, 'A', address.rawAddress);
  return out.takeBytes();
}

class DnsRecord {
  const DnsRecord(this.name, this.type, this.rdata, this.ttl, this.rdataOffset);
  final String name;
  final int type;
  final Uint8List rdata;
  final int ttl;
  final int rdataOffset;
}

class DnsPacket {
  const DnsPacket({required this.isResponse, required this.questions, required this.answers, required this.bytes});
  final bool isResponse;
  final List<String> questions;
  final List<DnsRecord> answers;
  final Uint8List bytes;
}

String _nameAt(Uint8List bytes, int start) {
  final reader = _Reader(bytes);
  reader.offset = start;
  return reader.name();
}

class _Reader {
  _Reader(this.bytes);
  final Uint8List bytes;
  int offset = 0;

  bool get done => offset >= bytes.length;
  int u8() => bytes[offset++];
  int u16() {
    final v = (bytes[offset] << 8) | bytes[offset + 1];
    offset += 2;
    return v;
  }

  int u32() {
    var v = 0;
    for (var i = 0; i < 4; i++) {
      v = (v << 8) | bytes[offset++];
    }
    return v;
  }

  Uint8List take(int length) {
    if (offset + length > bytes.length) throw const FormatException('حزمة DNS مقطوعة');
    final out = Uint8List.sublistView(bytes, offset, offset + length);
    offset += length;
    return out;
  }

  String name() {
    final labels = <String>[];
    var cursor = offset;
    var resume = -1;
    var jumps = 0;
    while (true) {
      if (cursor >= bytes.length) throw const FormatException('اسم DNS غير مكتمل');
      final len = bytes[cursor];
      if (len == 0) {
        cursor++;
        if (resume < 0) resume = cursor;
        break;
      }
      if (len & 0xc0 == 0xc0) {
        if (cursor + 1 >= bytes.length) throw const FormatException('مؤشر DNS غير صالح');
        final pointer = ((len & 0x3f) << 8) | bytes[cursor + 1];
        if (resume < 0) resume = cursor + 2;
        cursor = pointer;
        if (++jumps > 16) throw const FormatException('حلقة في ضغط أسماء DNS');
        continue;
      }
      cursor++;
      if (cursor + len > bytes.length) throw const FormatException('label DNS مقطوع');
      labels.add(utf8.decode(bytes.sublist(cursor, cursor + len), allowMalformed: true));
      cursor += len;
    }
    offset = resume;
    return labels.join('.');
  }
}

/// Parses a query or an answer. Malformed packets throw [FormatException] and are dropped.
DnsPacket parseDnsPacket(List<int> raw) {
  final bytes = raw is Uint8List ? raw : Uint8List.fromList(raw);
  if (bytes.length < 12) throw const FormatException('ترويسة DNS قصيرة');
  final r = _Reader(bytes);
  r.u16();
  final flags = r.u16();
  final qd = r.u16();
  final an = r.u16();
  final ns = r.u16();
  final ar = r.u16();
  final questions = <String>[];
  for (var i = 0; i < qd; i++) {
    final name = r.name();
    r.u16();
    r.u16();
    questions.add(name);
  }
  final answers = <DnsRecord>[];
  for (var i = 0; i < an + ns + ar; i++) {
    if (r.done) break;
    final name = r.name();
    final type = r.u16();
    r.u16();
    final ttl = r.u32();
    final length = r.u16();
    final rdataOffset = r.offset;
    answers.add(DnsRecord(name, type, r.take(length), ttl, rdataOffset));
  }
  return DnsPacket(isResponse: flags & 0x8000 != 0, questions: questions, answers: answers, bytes: bytes);
}

Map<String, String> parseTxt(Uint8List rdata) {
  final out = <String, String>{};
  var i = 0;
  while (i < rdata.length) {
    final len = rdata[i++];
    if (i + len > rdata.length) break;
    final entry = utf8.decode(rdata.sublist(i, i + len), allowMalformed: true);
    i += len;
    final eq = entry.indexOf('=');
    if (eq > 0) out[entry.substring(0, eq)] = entry.substring(eq + 1);
  }
  return out;
}

/// Reassembles SRV/TXT/A answers that may arrive in separate packets, and drops
/// instances whose TTL expired or that sent a goodbye (ttl=0).
class PeerAssembler {
  final Map<String, Map<String, Object>> _partial = {};
  final Map<String, DateTime> _expiry = {};
  final Map<String, String> _hosts = {};

  void add(DnsPacket packet) {
    final now = DateTime.now();
    for (final record in packet.answers) {
      final name = record.name;
      final expires = record.ttl == 0 ? null : now.add(Duration(seconds: record.ttl));
      switch (record.type) {
        case 12: // PTR
          final target = _nameAt(packet.bytes, record.rdataOffset);
          if (!target.endsWith('.$kServiceType')) continue;
          _touch(target, expires);
          if (expires != null) _partial.putIfAbsent(target, () => {})['instance'] = target;
        case 33: // SRV
          if (!name.endsWith('.$kServiceType')) continue;
          _touch(name, expires);
          if (expires == null) continue;
          final port = (record.rdata[4] << 8) | record.rdata[5];
          final target = _nameAt(packet.bytes, record.rdataOffset + 6);
          final entry = _partial.putIfAbsent(name, () => {});
          entry['port'] = port;
          entry['target'] = target;
        case 16: // TXT
          if (!name.endsWith('.$kServiceType')) continue;
          _touch(name, expires);
          if (expires == null) continue;
          final entry = _partial.putIfAbsent(name, () => {});
          entry['txt'] = parseTxt(record.rdata);
        case 1: // A
          if (record.rdata.length != 4) continue;
          final address = InternetAddress.fromRawAddress(record.rdata).address;
          if (expires == null) {
            _hosts.remove(name);
          } else {
            _hosts[name] = address;
          }
          for (final e in _partial.values) {
            if (e['target'] != name) continue;
            if (expires == null) {
              e.remove('address');
            } else {
              e['address'] = address;
            }
          }
      }
    }
    for (final e in _partial.values) {
      final target = e['target'] as String?;
      final known = target == null ? null : _hosts[target];
      if (e['address'] == null && known != null) e['address'] = known;
    }
  }

  void _touch(String instance, DateTime? expires) {
    if (expires == null) {
      _partial.remove(instance);
      _expiry.remove(instance);
    } else {
      _expiry[instance] = expires;
    }
  }

  List<DiscoveredPeer> ready() {
    final now = DateTime.now();
    _expiry.removeWhere((name, at) {
      if (at.isAfter(now)) return false;
      _partial.remove(name);
      return true;
    });
    final out = <DiscoveredPeer>[];
    for (final e in _partial.values) {
      final instance = e['instance'] as String?;
      final port = e['port'] as int?;
      final address = e['address'] as String?;
      final txt = e['txt'] as Map<String, String>?;
      if (instance == null || port == null || address == null || txt == null) continue;
      final deviceId = instance.substring(0, instance.length - kServiceType.length - 1);
      if (deviceId.isEmpty) continue;
      out.add(DiscoveredPeer(
        deviceId: deviceId,
        alias: txt['alias'] ?? '',
        fingerprint: txt['fp'] ?? '',
        protocolVersion: int.tryParse(txt['pv'] ?? '') ?? 0,
        host: address,
        port: port,
        seenAt: DateTime.now(),
      ));
    }
    return out;
  }

  void forget(String deviceId) {
    _partial.remove('$deviceId.$kServiceType');
    _expiry.remove('$deviceId.$kServiceType');
  }
}

// ---------------------------------------------------------------------- sockets

/// Evaluates and sorts all usable local IPv4 addresses.
/// Excludes virtual interfaces (WSL, Hyper-V, Docker, VMware, VirtualBox, Bluetooth)
/// and gives highest priority to Wi-Fi/wireless and physical Ethernet.
Future<List<InternetAddress>> allLanAddresses() async {
  final out = <InternetAddress>[];
  try {
    final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4, includeLoopback: false);
    
    interfaces.sort((a, b) => _scoreInterface(b.name).compareTo(_scoreInterface(a.name)));

    for (final iface in interfaces) {
      if (_scoreInterface(iface.name) < -50) continue; // skip virtual adapters entirely
      for (final addr in iface.addresses) {
        if (!addr.isLoopback && addr.address != '0.0.0.0' && !addr.address.startsWith('127.')) {
          out.add(addr);
        }
      }
    }
    
    // If all adapters were filtered out, fall back to any non-loopback
    if (out.isEmpty) {
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback && addr.address != '0.0.0.0') {
            out.add(addr);
          }
        }
      }
    }
  } catch (_) {}
  return out;
}

int _scoreInterface(String name) {
  final lower = name.toLowerCase();
  if (lower.contains('vethernet') ||
      lower.contains('wsl') ||
      lower.contains('virtual') ||
      lower.contains('vmware') ||
      lower.contains('docker') ||
      lower.contains('hyper-v') ||
      lower.contains('bluetooth') ||
      lower.contains('pseudo') ||
      lower.contains('teredo') ||
      lower.contains('npcap') ||
      lower.contains('tap') ||
      lower.contains('tun') ||
      lower.contains('tailscale') ||
      lower.contains('zerotier')) {
    return -100;
  }
  if (lower.contains('wi-fi') || lower.contains('wifi') || lower.contains('wireless') || lower.contains('wlan')) {
    return 100;
  }
  if (lower.contains('ethernet') || lower.contains('eth') || lower.contains('en0') || lower.contains('en1') || lower.contains('lan')) {
    return 80;
  }
  return 10;
}

Future<InternetAddress> primaryLanAddress() async {
  final addrs = await allLanAddresses();
  if (addrs.isNotEmpty) return addrs.first;
  return InternetAddress.loopbackIPv4;
}

/// Advertises this device and browses for others. Broadcast is used alongside multicast
/// because Android blocks multicast reception without a Wi-Fi multicast lock.
class LanDiscovery {
  LanDiscovery({
    required this.deviceId,
    required this.alias,
    required this.fingerprint,
    required this.protocolVersion,
    required this.port,
    this.announceSelf = true,
  });

  final String deviceId;
  final String alias;
  final String fingerprint;
  final int protocolVersion;
  final int port;

  /// A device that has not joined a clinic yet browses without advertising: an
  /// empty database must never look like a clinic peers can bootstrap from.
  final bool announceSelf;

  RawDatagramSocket? _socket;
  Timer? _announceTimer;
  Timer? _browseTimer;
  final PeerAssembler _assembler = PeerAssembler();
  final StreamController<List<DiscoveredPeer>> _controller = StreamController.broadcast();
  InternetAddress? _address;
  bool _running = false;

  bool get isRunning => _running;
  Stream<List<DiscoveredPeer>> get peers => _controller.stream;
  List<DiscoveredPeer> get current => _assembler.ready();

  Future<void> start() async {
    if (_running) return;
    _address = await primaryLanAddress();
    RawDatagramSocket socket;
    try {
      socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        kMdnsPort,
        reuseAddress: true,
        reusePort: !Platform.isWindows,
      );
    } catch (_) {
      // Fallback to ephemeral port if 5353 is restricted or locked by another service.
      socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        0,
        reuseAddress: true,
        reusePort: !Platform.isWindows,
      );
    }
    socket.broadcastEnabled = true;
    try {
      socket.joinMulticast(InternetAddress(kMdnsGroup));
    } catch (_) {
      // Multicast may be unavailable (Android lock, restricted LAN); broadcast still works.
    }
    socket.readEventsEnabled = true;
    socket.listen(_onEvent, onError: (Object _) {}, cancelOnError: false);
    _socket = socket;
    _running = true;
    if (announceSelf) {
      _announce();
      _announceTimer = Timer.periodic(const Duration(seconds: 30), (_) => _announce());
    }
    _browseTimer = Timer.periodic(const Duration(seconds: 10), (_) => browse());
    await browse();
  }

  void _onEvent(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    final datagram = _socket?.receive();
    if (datagram == null) return;
    try {
      final packet = parseDnsPacket(datagram.data);
      if (packet.isResponse) {
        final before = _assembler.ready().length;
        _assembler.add(packet);
        final after = _assembler.ready();
        if (after.length != before || after.isNotEmpty) _controller.add(after);
      } else if (announceSelf && packet.questions.any((q) => q == kServiceType)) {
        _announce(unicastTo: datagram.address, port: datagram.port);
      }
    } on FormatException {
      // Not a DNS packet, or malformed: ignore without logging payload bytes.
    } catch (_) {}
  }

  void _announce({InternetAddress? unicastTo, int? port}) async {
    final socket = _socket;
    final address = _address;
    if (socket == null) return;
    if (unicastTo != null && port != null && address != null) {
      final packet = buildAnnouncement(
        deviceId: deviceId,
        alias: alias,
        fingerprint: fingerprint,
        protocolVersion: protocolVersion,
        port: this.port,
        address: address,
      );
      try {
        socket.send(packet, unicastTo, port);
      } catch (_) {}
      return;
    }
    final targets = await allLanAddresses();
    final list = targets.isNotEmpty ? targets : [address ?? InternetAddress.loopbackIPv4];
    for (final addr in list) {
      final packet = buildAnnouncement(
        deviceId: deviceId,
        alias: alias,
        fingerprint: fingerprint,
        protocolVersion: protocolVersion,
        port: this.port,
        address: addr,
      );
      try {
        socket.send(packet, InternetAddress(kMdnsGroup), kMdnsPort);
      } catch (_) {}
      final broadcast = _broadcastFor(addr);
      if (broadcast != null) {
        try {
          socket.send(packet, broadcast, kMdnsPort);
        } catch (_) {}
      }
      try {
        socket.send(packet, InternetAddress('255.255.255.255'), kMdnsPort);
      } catch (_) {}
    }
  }

  /// Directed broadcast for the interface subnet, used as the Android-safe fallback.
  InternetAddress? _broadcastFor(InternetAddress address) {
    final parts = address.address.split('.');
    if (parts.length != 4) return null;
    return InternetAddress('${parts[0]}.${parts[1]}.${parts[2]}.255');
  }

  Future<List<DiscoveredPeer>> browse({Duration timeout = const Duration(seconds: 2)}) async {
    final socket = _socket;
    if (socket == null) return current;
    final query = buildQuery();
    try {
      socket.send(query, InternetAddress(kMdnsGroup), kMdnsPort);
    } catch (_) {}
    final targets = await allLanAddresses();
    final list = targets.isNotEmpty ? targets : [_address ?? InternetAddress.loopbackIPv4];
    for (final addr in list) {
      final broadcast = _broadcastFor(addr);
      if (broadcast != null) {
        try {
          socket.send(query, broadcast, kMdnsPort);
        } catch (_) {}
      }
    }
    try {
      socket.send(query, InternetAddress('255.255.255.255'), kMdnsPort);
    } catch (_) {}
    await Future<void>.delayed(timeout);
    final found = current.where((p) => p.deviceId != deviceId).toList();
    _controller.add(found);
    return found;
  }

  Future<void> stop() async {
    _running = false;
    _announceTimer?.cancel();
    _browseTimer?.cancel();
    _announceTimer = null;
    _browseTimer = null;
    final socket = _socket;
    _socket = null;
    if (socket != null) {
      if (announceSelf) {
        try {
          socket.send(
            buildAnnouncement(
              deviceId: deviceId,
              alias: alias,
              fingerprint: fingerprint,
              protocolVersion: protocolVersion,
              port: port,
              address: _address ?? InternetAddress.loopbackIPv4,
              ttl: 0,
            ),
            InternetAddress(kMdnsGroup),
            kMdnsPort,
          );
        } catch (_) {}
      }
      socket.close();
    }
    await _controller.close();
  }
}