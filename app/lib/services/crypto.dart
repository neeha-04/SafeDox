// Byte-for-byte compatible with the web app's web/crypto.js:
//   wrapped key = ephemeralPub(65, P-256) || iv(12) || AES-GCM(key)   [ECDH -> HKDF-SHA256 "SafeDox-ECIES-web-v1"]
//   document    = iv(12) || AES-256-GCM(ct+tag)
//   key backup  = JSON {v, iter, salt, iv, ct}; PBKDF2-SHA256 -> AES-GCM -> private key JWK
// Heavy functions take/return plain Maps/Lists so they can run in a background isolate via compute().
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:pointycastle/export.dart';

final ECDomainParameters _curve = ECDomainParameters('secp256r1');
const String _hkdfInfo = 'SafeDox-ECIES-web-v1';
const int kBackupIterations = 310000;

Uint8List b64(String s) => base64.decode(s);
String b64e(List<int> b) => base64.encode(b);
Uint8List _b64u(String s) => base64Url.decode(base64Url.normalize(s));
String _b64uEnc(List<int> b) => base64Url.encode(b).replaceAll('=', '');

SecureRandom _rng() {
  final r = FortunaRandom();
  final s = Random.secure();
  r.seed(KeyParameter(Uint8List.fromList(List<int>.generate(32, (_) => s.nextInt(256)))));
  return r;
}

Uint8List randomBytes(int n) => _rng().nextBytes(n);

BigInt _big(List<int> b) {
  var r = BigInt.zero;
  for (final x in b) {
    r = (r << 8) | BigInt.from(x);
  }
  return r;
}

Uint8List _fixed32(BigInt n) {
  final out = Uint8List(32);
  for (var i = 31; i >= 0; i--) {
    out[i] = (n & BigInt.from(255)).toInt();
    n >>= 8;
  }
  return out;
}

String _hex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

Uint8List _unhex(String h) {
  final c = h.startsWith('0x') ? h.substring(2) : h;
  if (c.length.isOdd) throw Exception('Bad public key.');
  final out = Uint8List(c.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(c.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

Uint8List _gcm(bool enc, Uint8List key, Uint8List iv, Uint8List data) {
  final c = GCMBlockCipher(AESEngine())..init(enc, AEADParameters(KeyParameter(key), 128, iv, Uint8List(0)));
  return c.process(data); // on decrypt: throws if the authentication tag is wrong
}

Uint8List _hkdf(Uint8List shared) {
  final h = HKDFKeyDerivator(SHA256Digest())..init(HkdfParameters(shared, 32, null, Uint8List.fromList(utf8.encode(_hkdfInfo))));
  final k = Uint8List(32);
  h.deriveKey(null, 0, k, 0);
  return k;
}

// ------------------------------------------------------------------ identity

/// Creates a new identity: P-256 key pair + random 0x address.
/// Returns {address, public_key (0x04..), jwk}. Run with compute().
Map<String, dynamic> generateIdentity(int _) {
  final gen = ECKeyGenerator()..init(ParametersWithRandom(ECKeyGeneratorParameters(_curve), _rng()));
  final pair = gen.generateKeyPair();
  final priv = pair.privateKey as ECPrivateKey;
  final pub = pair.publicKey as ECPublicKey;
  final q = pub.Q!;
  return {
    'address': '0x${_hex(randomBytes(20))}',
    'public_key': '0x${_hex(q.getEncoded(false))}',
    'jwk': {
      'kty': 'EC',
      'crv': 'P-256',
      'x': _b64uEnc(_fixed32(q.x!.toBigInteger()!)),
      'y': _b64uEnc(_fixed32(q.y!.toBigInteger()!)),
      'd': _b64uEnc(_fixed32(priv.d!)),
      'ext': true,
      'key_ops': ['deriveBits'],
    },
  };
}

// ------------------------------------------------------------------ key backup

/// args: [jwkJson, password, iterations(optional, as string)] -> backup JSON string. Run with compute().
String makeBackup(List<String> args) {
  final iter = args.length > 2 ? int.parse(args[2]) : kBackupIterations;
  final salt = randomBytes(16), iv = randomBytes(12);
  final kd = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))..init(Pbkdf2Parameters(salt, iter, 32));
  final key = kd.process(Uint8List.fromList(utf8.encode(args[1])));
  final ct = _gcm(true, key, iv, Uint8List.fromList(utf8.encode(args[0])));
  return jsonEncode({'v': 1, 'iter': iter, 'salt': b64e(salt), 'iv': b64e(iv), 'ct': b64e(ct)});
}

/// args: [backupJson, password] -> private key JWK. Run with compute().
Map<String, dynamic> restoreKey(List<String> args) {
  final Map<String, dynamic> b;
  try {
    b = jsonDecode(args[0]) as Map<String, dynamic>;
  } catch (_) {
    throw Exception('Your key backup is unreadable.');
  }
  final kd = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))..init(Pbkdf2Parameters(b64(b['salt'] as String), b['iter'] as int, 32));
  final key = kd.process(Uint8List.fromList(utf8.encode(args[1])));
  try {
    return jsonDecode(utf8.decode(_gcm(false, key, b64(b['iv'] as String), b64(b['ct'] as String)))) as Map<String, dynamic>;
  } catch (_) {
    throw Exception('Could not restore your key. Check the password.');
  }
}

// ------------------------------------------------------------------ key wrapping

Uint8List wrapKey(Uint8List aesKey, String receiverPublicHex) {
  ECPoint? point;
  try {
    point = _curve.curve.decodePoint(_unhex(receiverPublicHex));
  } catch (_) {
    point = null;
  }
  if (point == null) throw Exception('The receiver\'s public key is invalid.');
  final gen = ECKeyGenerator()..init(ParametersWithRandom(ECKeyGeneratorParameters(_curve), _rng()));
  final eph = gen.generateKeyPair();
  final ephPriv = eph.privateKey as ECPrivateKey;
  final ephPub = (eph.publicKey as ECPublicKey).Q!.getEncoded(false);
  final agree = ECDHBasicAgreement()..init(ephPriv);
  final shared = _fixed32(agree.calculateAgreement(ECPublicKey(point, _curve)));
  final iv = randomBytes(12);
  final ct = _gcm(true, _hkdf(shared), iv, aesKey);
  return Uint8List.fromList([...ephPub, ...iv, ...ct]);
}

Uint8List unwrapKey(Uint8List w, Map<String, dynamic> jwk) {
  if (w.length < 65 + 12 + 16) throw Exception('Wrapped key is corrupted.');
  try {
    final eph = _curve.curve.decodePoint(w.sublist(0, 65))!;
    final agree = ECDHBasicAgreement()..init(ECPrivateKey(_big(_b64u(jwk['d'] as String)), _curve));
    final shared = _fixed32(agree.calculateAgreement(ECPublicKey(eph, _curve)));
    return _gcm(false, _hkdf(shared), w.sublist(65, 77), w.sublist(77));
  } catch (_) {
    throw Exception('This document was locked with a different key than the one on this phone.');
  }
}

// ------------------------------------------------------------------ documents

Uint8List encryptDoc(Uint8List plain, Uint8List aesKey) {
  final iv = randomBytes(12);
  return Uint8List.fromList([...iv, ..._gcm(true, aesKey, iv, plain)]);
}

Uint8List decryptDoc(Uint8List payload, Uint8List aesKey) {
  if (payload.length < 28) throw Exception('Document is corrupted.');
  try {
    return _gcm(false, aesKey, payload.sublist(0, 12), payload.sublist(12));
  } catch (_) {
    throw Exception('Tamper detected: the document failed its integrity check.');
  }
}

/// Sender side. args: {bytes: Uint8List, pub: String}. Returns {cipher, wrapped} (raw bytes). Run with compute().
Map<String, dynamic> prepareUpload(Map<String, dynamic> a) {
  final aes = randomBytes(32);
  return {
    'cipher': encryptDoc(a['bytes'] as Uint8List, aes),
    'wrapped': wrapKey(aes, a['pub'] as String),
  };
}

/// Receiver side. args: {wrapped: b64, cipher: b64, jwk: Map}. Run with compute().
Uint8List openDocument(Map<String, dynamic> a) {
  final aes = unwrapKey(b64(a['wrapped'] as String), a['jwk'] as Map<String, dynamic>);
  return decryptDoc(b64(a['cipher'] as String), aes);
}
