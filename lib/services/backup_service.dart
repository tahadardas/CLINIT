import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:path_provider/path_provider.dart';
import '../storage/clinic_store.dart';

/// Experimental local encrypted snapshot format CLINITBK1.
/// No Google Drive integration / no automated disaster recovery until independently validated.
class BackupService {
  BackupService(this.store);
  final ClinicStore store;
  static final _rng=Random.secure();
  static Uint8List randomBytes(int length)=>Uint8List.fromList(List.generate(length,(_)=>_rng.nextInt(256)));
  Future<String> createEncryptedSnapshot(String passphrase) async {
    store.require('backup','create');
    if(passphrase.length<12)throw ArgumentError('عبارة الاسترداد أقصر من 12 حرفاً');
    final root=await getApplicationSupportDirectory();
    final temp=File('${root.path}${Platform.pathSeparator}snapshot_${DateTime.now().microsecondsSinceEpoch}.sqlite');
    try{
      // Native SQLite VACUUM INTO is a consistent snapshot of this connection.
      // The temporary copy inherits engine-specific encryption; do not export it.
      final escaped=temp.path.replaceAll("'","''");
      store.db.execute("VACUUM INTO '$escaped'");
      if(!await temp.exists())throw StateError('فشل إنشاء لقطة قاعدة البيانات');
      final length=await temp.length();
      if(length>20*1024*1024)throw StateError('النسخ الأكبر من 20MB تحتاج محرك بث تدريجي قبل اعتمادها');
      final dbBytes=await temp.readAsBytes();
      // Reject an unexpectedly plaintext SQLite snapshot (SQLite header signature).
      if (dbBytes.length>=16 && ascii.decode(dbBytes.sublist(0,15),allowInvalid:true)=='SQLite format 3') {
        throw StateError('تم إيقاف النسخ: اللقطة المؤقتة غير مشفرة');
      }
      final content=utf8.encode(jsonEncode({
        'format':1,'createdAt':DateTime.now().toUtc().toIso8601String(),
        'cipher':'sqlcipher','keyHex':store.dbKey,'database':base64Encode(dbBytes),
      }));
      final compressed=ZLibEncoder(level:6).convert(content);
      final salt=randomBytes(16);
      final derived=await Pbkdf2(macAlgorithm:Hmac.sha256(),iterations:250000,bits:256)
        .deriveKey(secretKey:SecretKey(utf8.encode(passphrase)),nonce:salt);
      final box=await AesGcm.with256bits().encrypt(compressed,secretKey:derived);
      final payload=Uint8List.fromList([
        ...ascii.encode('CLINITBK1'),...salt,...box.nonce,...box.mac.bytes,...box.cipherText,
      ]);
      final dir=Directory('${root.path}${Platform.pathSeparator}backups');
      await dir.create(recursive:true);
      final file=File('${dir.path}${Platform.pathSeparator}CLINIT_${DateTime.now().toUtc().toIso8601String().replaceAll(':','-')}.clinicbak');
      await file.writeAsBytes(payload,flush:true);
      return file.path;
    }finally{
      try{if(await temp.exists())await temp.delete();}catch(_){/* document temp cleanup risk */}
    }
  }
}
