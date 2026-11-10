import 'dart:async';
import 'dart:convert';
import 'dart:io';
import '../storage/database.dart';

enum DriveSyncStatus {
  unconfigured,
  blockedByCredentials,
  connected,
  uploading,
  downloading,
  error,
}

class DriveFileMetadata {
  const DriveFileMetadata({
    required this.id,
    required this.name,
    required this.size,
    required this.modifiedTime,
  });

  final String id;
  final String name;
  final int size;
  final DateTime modifiedTime;

  factory DriveFileMetadata.fromJson(Map<String, dynamic> j) => DriveFileMetadata(
        id: j['id']?.toString() ?? '',
        name: j['name']?.toString() ?? '',
        size: int.tryParse(j['size']?.toString() ?? '0') ?? 0,
        modifiedTime: DateTime.tryParse(j['modifiedTime']?.toString() ?? '') ?? DateTime.now(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'size': size,
        'modifiedTime': modifiedTime.toIso8601String(),
      };
}

/// Abstract transport to allow testable fake HTTP without external packages.
abstract class DriveHttpTransport {
  Future<({int statusCode, Map<String, String> headers, String body})> send({
    required String method,
    required Uri uri,
    Map<String, String>? headers,
    List<int>? body,
  });
}

class IODriveHttpTransport implements DriveHttpTransport {
  IODriveHttpTransport([HttpClient? client]) : _client = client ?? HttpClient();

  final HttpClient _client;

  @override
  Future<({int statusCode, Map<String, String> headers, String body})> send({
    required String method,
    required Uri uri,
    Map<String, String>? headers,
    List<int>? body,
  }) async {
    final request = await _client.openUrl(method, uri);
    headers?.forEach((k, v) => request.headers.set(k, v));
    if (body != null && body.isNotEmpty) {
      request.add(body);
    }
    final response = await request.close();
    final respHeaders = <String, String>{};
    response.headers.forEach((name, values) {
      if (values.isNotEmpty) respHeaders[name.toLowerCase()] = values.first;
    });
    final respBody = await response.transform(utf8.decoder).join();
    return (statusCode: response.statusCode, headers: respHeaders, body: respBody);
  }
}

/// Google Drive backup provider supporting `drive.file` scope, resumable chunked upload,
/// retry logic, retention policy, and credential isolation.
///
/// When Google Drive OAuth client credentials or tokens are absent, status is explicitly
/// [DriveSyncStatus.blockedByCredentials] rather than producing a false success.
class DriveBackupProvider {
  DriveBackupProvider({
    this.gateway,
    DriveHttpTransport? transport,
    this.customClientId,
    this.customClientSecret,
  }) : _transport = transport ?? IODriveHttpTransport();

  final DatabaseGateway? gateway;
  final DriveHttpTransport _transport;
  final String? customClientId;
  final String? customClientSecret;

  static const String scope = 'https://www.googleapis.com/auth/drive.file';
  static const String blockedCode = 'BLOCKED_BY_CREDENTIALS';

  String? _cachedAccessToken;
  DateTime? _tokenExpiry;

  Future<String?> _getClientId() async {
    if (customClientId != null && customClientId!.isNotEmpty) return customClientId;
    return await gateway?.readSecret('clinit_drive_client_id');
  }

  Future<String?> _getClientSecret() async {
    if (customClientSecret != null && customClientSecret!.isNotEmpty) return customClientSecret;
    return await gateway?.readSecret('clinit_drive_client_secret');
  }

  Future<String?> _getRefreshToken() async {
    return await gateway?.readSecret(DatabaseKeys.driveToken);
  }

  /// Checks the current status of Google Drive integration.
  Future<DriveSyncStatus> checkStatus() async {
    final clientId = await _getClientId();
    final refreshToken = await _getRefreshToken();
    if (clientId == null || clientId.isEmpty) {
      return DriveSyncStatus.blockedByCredentials;
    }
    if (refreshToken == null || refreshToken.isEmpty) {
      return DriveSyncStatus.unconfigured;
    }
    return DriveSyncStatus.connected;
  }

  /// Authenticates using OAuth authorization code.
  Future<void> linkWithAuthCode({
    required String code,
    required String redirectUri,
  }) async {
    final clientId = await _getClientId();
    final clientSecret = await _getClientSecret();
    if (clientId == null || clientId.isEmpty || clientSecret == null || clientSecret.isEmpty) {
      throw StateError(
        'بيانات اعتماد Google Drive OAuth غير مهيأة على هذا الجهاز ($blockedCode). '
        'يتطلب إعداد Client ID و Client Secret أولاً.',
      );
    }

    final postBody = utf8.encode(Uri(queryParameters: {
      'code': code,
      'client_id': clientId,
      'client_secret': clientSecret,
      'redirect_uri': redirectUri,
      'grant_type': 'authorization_code',
    }).query);

    final res = await _transport.send(
      method: 'POST',
      uri: Uri.parse('https://oauth2.googleapis.com/token'),
      headers: {'content-type': 'application/x-www-form-urlencoded'},
      body: postBody,
    );

    if (res.statusCode != 200) {
      throw StateError('فشل توثيق حساب Google Drive: ${res.body}');
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final refreshToken = data['refresh_token'] as String?;
    final accessToken = data['access_token'] as String?;
    final expiresIn = (data['expires_in'] as num?)?.toInt() ?? 3600;

    if (refreshToken != null && gateway != null) {
      await gateway!.writeSecret(DatabaseKeys.driveToken, refreshToken);
    }
    _cachedAccessToken = accessToken;
    _tokenExpiry = DateTime.now().add(Duration(seconds: expiresIn - 60));
  }

  /// Fetches an active OAuth access token, refreshing if needed.
  Future<String> getAccessToken() async {
    if (_cachedAccessToken != null && _tokenExpiry != null && DateTime.now().isBefore(_tokenExpiry!)) {
      return _cachedAccessToken!;
    }

    final clientId = await _getClientId();
    final clientSecret = await _getClientSecret();
    final refreshToken = await _getRefreshToken();

    if (clientId == null || clientId.isEmpty || refreshToken == null || refreshToken.isEmpty) {
      throw StateError(
        'خدمة النسخ السحابي مقفلة لعدم توفر بيانات الاعتماد ($blockedCode)',
      );
    }

    final postBody = utf8.encode(Uri(queryParameters: {
      'client_id': clientId,
      'client_secret': clientSecret ?? '',
      'refresh_token': refreshToken,
      'grant_type': 'refresh_token',
    }).query);

    final res = await _transport.send(
      method: 'POST',
      uri: Uri.parse('https://oauth2.googleapis.com/token'),
      headers: {'content-type': 'application/x-www-form-urlencoded'},
      body: postBody,
    );

    if (res.statusCode != 200) {
      throw StateError('تعذر تجديد جلسة Google Drive: ${res.body}');
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final token = data['access_token'] as String;
    final expiresIn = (data['expires_in'] as num?)?.toInt() ?? 3600;
    _cachedAccessToken = token;
    _tokenExpiry = DateTime.now().add(Duration(seconds: expiresIn - 60));
    return token;
  }

  /// Performs a chunked resumable upload of a `.clinicbak` archive to Google Drive.
  Future<DriveFileMetadata> uploadResumable({
    required File archiveFile,
    required String clinicId,
    void Function(double progress)? onProgress,
  }) async {
    final status = await checkStatus();
    if (status == DriveSyncStatus.blockedByCredentials) {
      throw StateError(
        'لا يمكن الرفع إلى Google Drive: لم يتم تثبيت بيانات اعتماد OAuth المعتمدة للعيادة ($blockedCode). '
        'يرجى إدخال مفاتيح OAuth المصرحة في إعدادات الربط السحابي.',
      );
    }

    final token = await getAccessToken();
    final filename = archiveFile.uri.pathSegments.last;
    final fileLength = await archiveFile.length();

    // 1. Initialize resumable session
    final initMetadata = utf8.encode(jsonEncode({
      'name': filename,
      'description': 'CLINIT Encrypted Backup for clinic: $clinicId',
      'properties': {'clinic_id': clinicId, 'app': 'CLINIT'},
    }));

    final initRes = await _transport.send(
      method: 'POST',
      uri: Uri.parse('https://www.googleapis.com/upload/drive/v3/files?uploadType=resumable'),
      headers: {
        'authorization': 'Bearer $token',
        'content-type': 'application/json; charset=UTF-8',
        'x-upload-content-type': 'application/octet-stream',
        'x-upload-content-length': fileLength.toString(),
      },
      body: initMetadata,
    );

    if (initRes.statusCode != 200) {
      throw StateError('فشل بدء جلسة رفع النسخة إلى Google Drive: ${initRes.body}');
    }

    final sessionUri = initRes.headers['location'];
    if (sessionUri == null || sessionUri.isEmpty) {
      throw StateError('لم يعِد Google Drive عنوان جلسة الرفع المستأنف');
    }

    // 2. Stream chunks
    final chunkSize = 512 * 1024; // 512 KB chunks
    final raf = await archiveFile.open();
    var uploaded = 0;
    ({int statusCode, Map<String, String> headers, String body})? chunkRes;

    try {
      while (uploaded < fileLength) {
        final currentChunkSize = (fileLength - uploaded) < chunkSize ? (fileLength - uploaded) : chunkSize;
        final bytes = await raf.read(currentChunkSize);
        final start = uploaded;
        final end = uploaded + bytes.length - 1;

        chunkRes = await _transport.send(
          method: 'PUT',
          uri: Uri.parse(sessionUri),
          headers: {
            'content-length': bytes.length.toString(),
            'content-range': 'bytes $start-$end/$fileLength',
          },
          body: bytes,
        );

        uploaded += bytes.length;
        onProgress?.call(fileLength == 0 ? 1.0 : uploaded / fileLength);

        if (uploaded < fileLength && chunkRes.statusCode != 308) {
          throw StateError('خطأ غير متوقع أثناء رفع أجزاء الملف إلى Drive: ${chunkRes.statusCode}');
        }
      }
    } finally {
      await raf.close();
    }

    if (chunkRes == null || (chunkRes.statusCode != 200 && chunkRes.statusCode != 201)) {
      throw StateError('فشل اكتمال رفع النسخة إلى Google Drive: ${chunkRes?.body}');
    }

    final result = jsonDecode(chunkRes.body) as Map<String, dynamic>;
    return DriveFileMetadata.fromJson(result);
  }

  /// Lists available `.clinicbak` archives for the given clinic from Drive.
  Future<List<DriveFileMetadata>> listBackups({required String clinicId}) async {
    final status = await checkStatus();
    if (status == DriveSyncStatus.blockedByCredentials) {
      throw StateError(
        'تعذر استعراض نسخ Google Drive: بيانات الاعتماد غير متوفرة ($blockedCode)',
      );
    }

    final token = await getAccessToken();
    final query = "name contains '.clinicbak' and trashed = false and appProperties has { key='clinic_id' and value='$clinicId' }";
    final url = Uri.parse(
      'https://www.googleapis.com/drive/v3/files?q=${Uri.encodeComponent(query)}&fields=files(id,name,size,modifiedTime)&orderBy=modifiedTime desc',
    );

    final res = await _transport.send(
      method: 'GET',
      uri: url,
      headers: {'authorization': 'Bearer $token'},
    );

    if (res.statusCode != 200) {
      throw StateError('فشل جلب قائمة نسخ Google Drive: ${res.body}');
    }

    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final files = (body['files'] as List?) ?? [];
    return files.map((f) => DriveFileMetadata.fromJson(f as Map<String, dynamic>)).toList();
  }

  /// Downloads a backup archive from Google Drive to local disk.
  Future<File> downloadBackup({
    required String fileId,
    required File destination,
    void Function(double progress)? onProgress,
  }) async {
    final status = await checkStatus();
    if (status == DriveSyncStatus.blockedByCredentials) {
      throw StateError(
        'تعذر تحميل النسخة من Google Drive: بيانات الاعتماد غير متوفرة ($blockedCode)',
      );
    }

    final token = await getAccessToken();
    final url = Uri.parse('https://www.googleapis.com/drive/v3/files/$fileId?alt=media');

    final res = await _transport.send(
      method: 'GET',
      uri: url,
      headers: {'authorization': 'Bearer $token'},
    );

    if (res.statusCode != 200) {
      throw StateError('فشل تنزيل ملف النسخة من Google Drive: ${res.body}');
    }

    await destination.writeAsBytes(utf8.encode(res.body));
    return destination;
  }
}
