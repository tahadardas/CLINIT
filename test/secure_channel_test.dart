import 'dart:convert';
import 'package:clinit/services/device_identity.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SecureChannel', () {
    late SimpleKeyPair clientPair;
    late SimpleKeyPair serverPair;
    late List<int> clientPub;
    late List<int> serverPub;
    const transcript = '{"test":"handshake-v1"}';

    setUp(() async {
      clientPair = await X25519().newKeyPair();
      serverPair = await X25519().newKeyPair();
      clientPub = (await clientPair.extractPublicKey()).bytes;
      serverPub = (await serverPair.extractPublicKey()).bytes;
    });

    test('initiator and responder derive matching directional keys and communicate bidirectionally', () async {
      final clientChannel = await SecureChannel.derive(
        localEphemeral: clientPair,
        remotePublicBytes: serverPub,
        transcript: transcript,
        role: SecureChannelRole.initiator,
      );
      final serverChannel = await SecureChannel.derive(
        localEphemeral: serverPair,
        remotePublicBytes: clientPub,
        transcript: transcript,
        role: SecureChannelRole.responder,
      );

      // Client sends to server
      final clientMsg = {'action': 'ping', 'seq': 1};
      final clientEnvelope = await clientChannel.seal(clientMsg);
      final serverReceived = await serverChannel.open(clientEnvelope);
      expect(serverReceived, equals(clientMsg));

      // Server sends to client
      final serverMsg = {'action': 'pong', 'seq': 1};
      final serverEnvelope = await serverChannel.seal(serverMsg);
      final clientReceived = await clientChannel.open(serverEnvelope);
      expect(clientReceived, equals(serverMsg));

      expect(clientChannel.sendCounter, 1);
      expect(clientChannel.recvCounter, 1);
      expect(serverChannel.sendCounter, 1);
      expect(serverChannel.recvCounter, 1);
    });

    test('directional keys and nonces are strictly differentiated between send and receive', () async {
      final clientChannel = await SecureChannel.derive(
        localEphemeral: clientPair,
        remotePublicBytes: serverPub,
        transcript: transcript,
        role: SecureChannelRole.initiator,
      );
      final serverChannel = await SecureChannel.derive(
        localEphemeral: serverPair,
        remotePublicBytes: clientPub,
        transcript: transcript,
        role: SecureChannelRole.responder,
      );

      final clientSendKeyBytes = await clientChannel.sendKey.extractBytes();
      final clientRecvKeyBytes = await clientChannel.recvKey.extractBytes();
      final serverSendKeyBytes = await serverChannel.sendKey.extractBytes();
      final serverRecvKeyBytes = await serverChannel.recvKey.extractBytes();

      // On client, sendKey != recvKey
      expect(clientSendKeyBytes, isNot(equals(clientRecvKeyBytes)));
      // Client sendKey matches server recvKey
      expect(clientSendKeyBytes, equals(serverRecvKeyBytes));
      // Server sendKey matches client recvKey
      expect(serverSendKeyBytes, equals(clientRecvKeyBytes));

      // Check nonces
      final clientEnvelope = await clientChannel.seal({'test': 'nonce_check'});
      final clientNonce = base64Decode(clientEnvelope['n']!);
      expect(clientNonce[0], 0x01, reason: 'Initiator outgoing nonce must have direction prefix 0x01');

      final serverEnvelope = await serverChannel.seal({'test': 'nonce_check_srv'});
      final serverNonce = base64Decode(serverEnvelope['n']!);
      expect(serverNonce[0], 0x02, reason: 'Responder outgoing nonce must have direction prefix 0x02');
    });

    test('tampered ciphertext or auth tag triggers error and closes session immediately', () async {
      final clientChannel = await SecureChannel.derive(
        localEphemeral: clientPair,
        remotePublicBytes: serverPub,
        transcript: transcript,
        role: SecureChannelRole.initiator,
      );
      final serverChannel = await SecureChannel.derive(
        localEphemeral: serverPair,
        remotePublicBytes: clientPub,
        transcript: transcript,
        role: SecureChannelRole.responder,
      );

      final envelope = await clientChannel.seal({'sensitive': 'patient_data'});

      // Tamper ciphertext
      final tamperedCipher = base64Decode(envelope['c']!);
      tamperedCipher[0] ^= 0xFF;
      final tamperedEnvelope = {
        'n': envelope['n']!,
        'c': base64Encode(tamperedCipher),
        't': envelope['t']!,
      };

      await expectLater(
        () => serverChannel.open(tamperedEnvelope),
        throwsA(anything),
      );

      // Verify that server channel is permanently closed after error
      expect(serverChannel.isClosed, isTrue);

      // Further attempts to use serverChannel must fail
      await expectLater(
        () => serverChannel.seal({'data': 123}),
        throwsA(isA<StateError>()),
      );
    });

    test('replayed messages are rejected and close the channel', () async {
      final clientChannel = await SecureChannel.derive(
        localEphemeral: clientPair,
        remotePublicBytes: serverPub,
        transcript: transcript,
        role: SecureChannelRole.initiator,
      );
      final serverChannel = await SecureChannel.derive(
        localEphemeral: serverPair,
        remotePublicBytes: clientPub,
        transcript: transcript,
        role: SecureChannelRole.responder,
      );

      final env0 = await clientChannel.seal({'msg': 0});
      await serverChannel.open(env0);

      // Replaying env0 must throw StateError
      await expectLater(
        () => serverChannel.open(env0),
        throwsA(isA<StateError>()),
      );
      expect(serverChannel.isClosed, isTrue);
    });

    test('out of order counter messages are rejected and close the channel', () async {
      final clientChannel = await SecureChannel.derive(
        localEphemeral: clientPair,
        remotePublicBytes: serverPub,
        transcript: transcript,
        role: SecureChannelRole.initiator,
      );
      final serverChannel = await SecureChannel.derive(
        localEphemeral: serverPair,
        remotePublicBytes: clientPub,
        transcript: transcript,
        role: SecureChannelRole.responder,
      );

      final _ = await clientChannel.seal({'msg': 0});
      final env1 = await clientChannel.seal({'msg': 1});

      // Deliver env1 when env0 was expected
      await expectLater(
        () => serverChannel.open(env1),
        throwsA(isA<StateError>()),
      );
      expect(serverChannel.isClosed, isTrue);
    });

    test('role mismatch or wrong transcript fails authentication', () async {
      final client1 = await SecureChannel.derive(
        localEphemeral: clientPair,
        remotePublicBytes: serverPub,
        transcript: transcript,
        role: SecureChannelRole.initiator,
      );
      // Both configured as initiator (role confusion / downgrade)
      final client2 = await SecureChannel.derive(
        localEphemeral: serverPair,
        remotePublicBytes: clientPub,
        transcript: transcript,
        role: SecureChannelRole.initiator,
      );

      final env = await client1.seal({'hello': 'world'});
      await expectLater(
        () => client2.open(env),
        throwsA(anything),
      );
      expect(client2.isClosed, isTrue);
    });
  });
}
