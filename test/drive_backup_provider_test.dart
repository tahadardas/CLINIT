import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:clinit/services/drive_backup_provider.dart';
import 'package:clinit/storage/database.dart';

class _FakeDatabaseGateway implements DatabaseGateway {
  final Map<String, String> _secrets = {};

  @override
  Future<String?> readSecret(String key) async => _secrets[key];

  @override
  Future<void> writeSecret(String key, String value) async => _secrets[key] = value;

  @override
  Future<String> supportDirectory() async => Directory.systemTemp.path;
}

class _FakeDriveTransport implements DriveHttpTransport {
  @override
  Future<({int statusCode, Map<String, String> headers, String body})> send({
    required String method,
    required Uri uri,
    Map<String, String>? headers,
    List<int>? body,
  }) async {
    // Token endpoint
    if (uri.host == 'oauth2.googleapis.com' && uri.path == '/token') {
      return (
        statusCode: 200,
        headers: {'content-type': 'application/json'},
        body: jsonEncode({'access_token': 'fake-token-123', 'expires_in': 3600}),
      );
    }

    // Resumable upload init
    if (uri.path == '/upload/drive/v3/files' && uri.queryParameters['uploadType'] == 'resumable') {
      return (
        statusCode: 200,
        headers: {'location': 'https://www.googleapis.com/upload/drive/v3/files?session=session-123'},
        body: '',
      );
    }

    // Chunk upload
    if (uri.path == '/upload/drive/v3/files' && uri.queryParameters['session'] == 'session-123') {
      return (
        statusCode: 200,
        headers: {'content-type': 'application/json'},
        body: jsonEncode({
          'id': 'drive-file-99',
          'name': 'test.clinicbak',
          'size': '10',
          'modifiedTime': '2026-11-10T12:00:00Z',
        }),
      );
    }

    // List files
    if (uri.path == '/drive/v3/files' && method == 'GET') {
      return (
        statusCode: 200,
        headers: {'content-type': 'application/json'},
        body: jsonEncode({
          'files': [
            {
              'id': 'drive-file-99',
              'name': 'test.clinicbak',
              'size': '10',
              'modifiedTime': '2026-11-10T12:00:00Z',
            }
          ]
        }),
      );
    }

    return (statusCode: 404, headers: <String, String>{}, body: 'Not found');
  }
}

void main() {
  group('DriveBackupProvider', () {
    test('reports blockedByCredentials when client_id is missing without pretending success', () async {
      final gateway = _FakeDatabaseGateway();
      final provider = DriveBackupProvider(gateway: gateway);

      final status = await provider.checkStatus();
      expect(status, DriveSyncStatus.blockedByCredentials);

      final tempFile = File('${Directory.systemTemp.path}/test_bk.clinicbak');
      await tempFile.writeAsString('test-bytes');
      addTearDown(() async {
        if (await tempFile.exists()) await tempFile.delete();
      });

      expect(
        () => provider.uploadResumable(archiveFile: tempFile, clinicId: 'clinic-1'),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains(DriveBackupProvider.blockedCode))),
      );

      expect(
        () => provider.listBackups(clinicId: 'clinic-1'),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains(DriveBackupProvider.blockedCode))),
      );
    });

    test('resumable upload and file list work with authenticated fake transport', () async {
      final gateway = _FakeDatabaseGateway();
      await gateway.writeSecret('clinit_drive_client_id', 'test-client-id');
      await gateway.writeSecret('clinit_drive_client_secret', 'test-secret');
      await gateway.writeSecret(DatabaseKeys.driveToken, 'refresh-token-xyz');

      final provider = DriveBackupProvider(gateway: gateway, transport: _FakeDriveTransport());

      final status = await provider.checkStatus();
      expect(status, DriveSyncStatus.connected);

      final tempFile = File('${Directory.systemTemp.path}/test_upload.clinicbak');
      await tempFile.writeAsBytes(List.generate(10, (i) => i));
      addTearDown(() async {
        if (await tempFile.exists()) await tempFile.delete();
      });

      final uploaded = await provider.uploadResumable(archiveFile: tempFile, clinicId: 'clinic-1');
      expect(uploaded.id, 'drive-file-99');
      expect(uploaded.name, 'test.clinicbak');

      final list = await provider.listBackups(clinicId: 'clinic-1');
      expect(list.length, 1);
      expect(list.first.id, 'drive-file-99');
    });
  });
}
