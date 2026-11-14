import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:clinit/services/lan_discovery.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _u16(int v) => Uint8List.fromList([(v >> 8) & 0xff, v & 0xff]);

void _name(BytesBuilder out, String name) {
  for (final label in name.split('.')) {
    if (label.isEmpty) continue;
    final bytes = utf8.encode(label);
    out.addByte(bytes.length);
    out.add(bytes);
  }
  out.addByte(0);
}

void main() {
  const deviceId = 'device-0002';
  const alias = 'عيادة الاختبار';
  const fingerprint = 'A1B2 C3D4 E5F6 0718';

  Uint8List announcement({int ttl = 120, int port = 47620}) => buildAnnouncement(
        deviceId: deviceId,
        alias: alias,
        fingerprint: fingerprint,
        protocolVersion: 1,
        port: port,
        address: InternetAddress('192.168.1.40'),
        ttl: ttl,
      );

  test('a browse query asks for the CLINIT PTR and is not a response', () {
    final packet = parseDnsPacket(buildQuery());
    expect(packet.isResponse, isFalse);
    expect(packet.questions, [kServiceType]);
    expect(packet.answers, isEmpty);
  });

  test('an announcement reassembles into one reachable peer', () {
    final packet = parseDnsPacket(announcement());
    expect(packet.isResponse, isTrue);
    expect(packet.answers.map((r) => r.type), [12, 33, 16, 1]);
    final assembler = PeerAssembler()..add(packet);
    final peers = assembler.ready();
    expect(peers, hasLength(1));
    expect(peers.single.deviceId, deviceId);
    expect(peers.single.alias, alias);
    expect(peers.single.fingerprint, fingerprint);
    expect(peers.single.protocolVersion, 1);
    expect(peers.single.host, '192.168.1.40');
    expect(peers.single.port, 47620);
  });

  test('discovery publishes no patient data and no secrets', () {
    final packet = parseDnsPacket(announcement());
    final txt = packet.answers.firstWhere((r) => r.type == 16);
    expect(parseTxt(txt.rdata).keys.toSet(), {'pv', 'alias', 'fp'});
    final wire = utf8.decode(announcement(), allowMalformed: true);
    for (final forbidden in ['patient', 'mrn', 'invoice', 'password', 'key=', 'clinic_id']) {
      expect(wire.contains(forbidden), isFalse, reason: 'يجب ألا ينشر الاكتشاف $forbidden');
    }
  });

  test('records split across packets still produce a peer', () {
    final full = parseDnsPacket(announcement());
    final assembler = PeerAssembler();
    for (final record in full.answers) {
      assembler.add(_singleRecordPacket(record));
      if (record.type != 1) expect(assembler.ready(), isEmpty);
    }
    expect(assembler.ready().single.deviceId, deviceId);
    expect(assembler.ready().single.port, 47620);
  });

  test('an address learned before the SRV record is still applied', () {
    final full = parseDnsPacket(announcement());
    final assembler = PeerAssembler();
    final ordered = [
      ...full.answers.where((r) => r.type == 1),
      ...full.answers.where((r) => r.type != 1),
    ];
    for (final record in ordered) {
      assembler.add(_singleRecordPacket(record));
    }
    expect(assembler.ready().single.host, '192.168.1.40');
  });

  test('a goodbye with ttl=0 removes the peer immediately', () {
    final assembler = PeerAssembler()..add(parseDnsPacket(announcement()));
    expect(assembler.ready(), hasLength(1));
    assembler.add(parseDnsPacket(announcement(ttl: 0)));
    expect(assembler.ready(), isEmpty);
  });

  test('an announcement stops being advertised once its TTL passes', () async {
    final assembler = PeerAssembler()..add(parseDnsPacket(announcement(ttl: 1)));
    expect(assembler.ready(), hasLength(1));
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    expect(assembler.ready(), isEmpty);
  });

  test('forget drops a peer that stopped answering', () {
    final assembler = PeerAssembler()..add(parseDnsPacket(announcement()));
    assembler.forget(deviceId);
    expect(assembler.ready(), isEmpty);
  });

  test('compressed names are followed without losing the record cursor', () {
    final out = BytesBuilder()
      ..add(_u16(0))
      ..add(_u16(0x8400))
      ..add(_u16(1))
      ..add(_u16(1))
      ..add(_u16(0))
      ..add(_u16(0));
    _name(out, kServiceType); // starts at offset 12
    out
      ..add(_u16(12))
      ..add(_u16(1));
    out
      ..addByte(0xc0)
      ..addByte(12)
      ..add(_u16(12))
      ..add(_u16(1))
      ..add(Uint8List.fromList([0, 0, 0, 120]));
    final rdata = BytesBuilder();
    _name(rdata, '$deviceId.$kServiceType');
    final body = rdata.takeBytes();
    out
      ..add(_u16(body.length))
      ..add(body);
    final packet = parseDnsPacket(out.takeBytes());
    expect(packet.questions, [kServiceType]);
    expect(packet.answers, hasLength(1));
    expect(packet.answers.single.name, kServiceType);
    final assembler = PeerAssembler()..add(packet);
    expect(assembler.ready(), isEmpty); // PTR alone is not enough to connect
  });

  test('malformed packets are rejected instead of crashing the listener', () {
    expect(() => parseDnsPacket([0, 1, 2]), throwsFormatException);
    expect(() => parseDnsPacket(Uint8List(11)), throwsFormatException);
    final looping = BytesBuilder()
      ..add(_u16(0))
      ..add(_u16(0x8400))
      ..add(_u16(1))
      ..add(_u16(0))
      ..add(_u16(0))
      ..add(_u16(0))
      ..addByte(0xc0)
      ..addByte(12)
      ..add(_u16(12))
      ..add(_u16(1));
    expect(() => parseDnsPacket(looping.takeBytes()), throwsFormatException);
  });

  test('primaryLanAddress and allLanAddresses return valid IPv4 addresses', () async {
    final primary = await primaryLanAddress();
    expect(primary, isNotNull);
    expect(primary.type, InternetAddressType.IPv4);
    expect(primary.address, isNotEmpty);

    final all = await allLanAddresses();
    expect(all, isA<List<InternetAddress>>());
    for (final addr in all) {
      expect(addr.type, InternetAddressType.IPv4);
      expect(addr.isLoopback, isFalse);
    }
  });
}

DnsPacket _singleRecordPacket(DnsRecord record) {
  final out = BytesBuilder()
    ..add(_u16(0))
    ..add(_u16(0x8400))
    ..add(_u16(0))
    ..add(_u16(1))
    ..add(_u16(0))
    ..add(_u16(0));
  _name(out, record.name);
  out
    ..add(_u16(record.type))
    ..add(_u16(1))
    ..add(Uint8List.fromList([(record.ttl >> 24) & 0xff, (record.ttl >> 16) & 0xff, (record.ttl >> 8) & 0xff, record.ttl & 0xff]))
    ..add(_u16(record.rdata.length))
    ..add(record.rdata);
  return parseDnsPacket(out.takeBytes());
}