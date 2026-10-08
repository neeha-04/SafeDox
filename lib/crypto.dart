// Byte-for-byte compatible with the web app's crypto.js (verified against its real output):
//  wrapped key  = ephemeralPub(65, P-256) || iv(12) || AES-GCM(ct+tag)   [ECDH -> HKDF-SHA256 "SafeDox-ECIES-web-v1"]
//  document     = iv(12) || AES-256-GCM(ct+tag)
//  key backup   = JSON {iter, salt, iv, ct}; PBKDF2-SHA256 -> AES-GCM -> private key JWK
import 'dart:convert';
import 'dart:typed_data';
import 'package:pointycastle/export.dart';

final _curve = ECDomainParameters('secp256r1');
Uint8List b64(String s) => base64.decode(s);
Uint8List _b64u(String s) => base64Url.decode(base64Url.normalize(s));

BigInt _big(Uint8List b) {
  var r = BigInt.zero;
  for (final x in b) { r = (r << 8) | BigInt.from(x); }
  return r;
}

Uint8List _fixed32(BigInt n) {
  final out = Uint8List(32);
  for (var i = 31; i >= 0; i--) { out[i] = (n & BigInt.from(255)).toInt(); n >>= BigInt.from(8); }
  return out;
}

Uint8List _gcmDecrypt(Uint8List key, Uint8List iv, Uint8List data) {
  final c = GCMBlockCipher(AESEngine())..init(false, AEADParameters(KeyParameter(key), 128, iv, Uint8List(0)));
  return c.process(data); // throws if the authentication tag is wrong
}

Uint8List unwrapKey(Uint8List w, Map<String, dynamic> jwk) {
  if (w.length < 65 + 12 + 16) throw Exception('Wrapped key is corrupted.');
  try {
    final eph = _curve.curve.decodePoint(w.sublist(0, 65))!;
    final agree = ECDHBasicAgreement()..init(ECPrivateKey(_big(_b64u(jwk['d'] as String)), _curve));
    final shared = _fixed32(agree.calculateAgreement(ECPublicKey(eph, _curve)));
    final hkdf = HKDFKeyDerivator(SHA256Digest())
      ..init(HkdfParameters(shared, 32, null, Uint8List.fromList(utf8.encode('SafeDox-ECIES-web-v1'))));
    final k = Uint8List(32);
    hkdf.deriveKey(null, 0, k, 0);
    return _gcmDecrypt(k, w.sublist(65, 77), w.sublist(77));
  } catch (_) {
    throw Exception('This document was locked with a different key than the one on this phone.');
  }
}

Uint8List decryptDoc(Uint8List payload, Uint8List aesKey) {
  if (payload.length < 28) throw Exception('Document is corrupted.');
  try {
    return _gcmDecrypt(aesKey, payload.sublist(0, 12), payload.sublist(12));
  } catch (_) {
    throw Exception('Tamper detected: the document failed its integrity check.');
  }
}

/// Runs in a background isolate (compute) so the UI never freezes.
Uint8List openDocument(Map<String, dynamic> a) {
  final aes = unwrapKey(b64(a['wrapped'] as String), a['jwk'] as Map<String, dynamic>);
  return decryptDoc(b64(a['cipher'] as String), aes);
}

Map<String, dynamic> restoreKey(List<String> args) {
  final b = jsonDecode(args[0]) as Map<String, dynamic>;
  final kd = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
    ..init(Pbkdf2Parameters(b64(b['salt'] as String), b['iter'] as int, 32));
  final key = kd.process(Uint8List.fromList(utf8.encode(args[1])));
  try {
    return jsonDecode(utf8.decode(_gcmDecrypt(key, b64(b['iv'] as String), b64(b['ct'] as String)))) as Map<String, dynamic>;
  } catch (_) {
    throw Exception('Could not restore your key. Check the password.');
  }
}
