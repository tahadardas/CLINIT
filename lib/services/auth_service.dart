import 'dart:convert';
import 'dart:math';
import 'package:cryptography/cryptography.dart';

class PasswordService {
  static String randomSalt() {
    final rng=Random.secure();
    return base64UrlEncode(List<int>.generate(24,(_)=>rng.nextInt(256)));
  }
  static Future<String> derive(String password,String salt) async {
    final kdf=Pbkdf2(macAlgorithm:Hmac.sha256(), iterations:210000, bits:256);
    final key=await kdf.deriveKey(secretKey:SecretKey(utf8.encode(password)),nonce:base64Url.decode(salt));
    final bytes=await key.extractBytes();
    return base64UrlEncode(bytes);
  }
  static bool same(String a,String b) {
    if(a.length!=b.length)return false;
    var x=0;for(var i=0;i<a.length;i++){x|=a.codeUnitAt(i)^b.codeUnitAt(i);}return x==0;
  }
}
