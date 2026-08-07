import 'dart:convert';
import 'dart:typed_data';

import 'package:convert/convert.dart';
import 'package:crypto/crypto.dart' as pkg_crypto;
import 'package:pointycastle/export.dart';

/// Module 6 — Decryption Module (on-device).
///
/// This is the mirror image of backend/encryption.py, reimplemented in Dart
/// so the receiver's phone — and ONLY the receiver's phone — can ever turn
/// ciphertext back into a readable document. The AES/ECIES formats below
/// must match the Python side byte-for-byte.
///
/// ⚠️ IMPORTANT — TEST THIS PAIRING BEFORE YOUR DEMO:
/// This mirrors eciespy's default wire format (secp256k1, uncompressed
/// 65-byte ephemeral key, AES-256-GCM, 16-byte nonce — see
/// backend/test_crypto_compat.py for a standalone round-trip check on the
/// Python side). Run backend/test_crypto_compat.py, then do one manual
/// share->access round trip through the app and confirm the decrypted file
/// matches the original byte-for-byte. If eciespy's installed version uses
/// different defaults (12-byte nonce, compressed keys, etc.), adjust the
/// constants marked below to match — they're centralised for exactly this
/// reason.
class CryptoService {
  // --- eciespy default wire-format constants (adjust here if needed) ---
  static const int _ephemeralKeyLength = 65; // uncompressed secp256k1 pubkey
  static const int _nonceLength = 16;
  static const int _tagLength = 16;

  final _domainParams = ECDomainParameters('secp256k1');

  /// Full pipeline: wrapped AES key (ECIES) -> raw Fernet key -> decrypt
  /// ciphertext -> original plaintext bytes.
  Uint8List decryptDocument({
    required Uint8List ciphertext,
    required Uint8List wrappedKey,
    required BigInt receiverPrivateKey,
  }) {
    final fernetKeyBytes = _eciesDecrypt(wrappedKey, receiverPrivateKey);
    // fernetKeyBytes are the base64url TEXT bytes produced by Python's
    // base64.urlsafe_b64encode(secrets.token_bytes(32)) — decode once more
    // to get the raw 32-byte Fernet key.
    final rawFernetKey = base64Url.decode(utf8.decode(fernetKeyBytes));
    return _fernetDecrypt(ciphertext, rawFernetKey);
  }

  // ---------------------------------------------------------------------
  // ECIES (secp256k1 + HKDF-SHA256 + AES-256-GCM)
  // ---------------------------------------------------------------------
  Uint8List _eciesDecrypt(Uint8List wrapped, BigInt privateKeyD) {
    final ephemeralPubBytes = wrapped.sublist(0, _ephemeralKeyLength);
    final nonce = wrapped.sublist(_ephemeralKeyLength, _ephemeralKeyLength + _nonceLength);
    final tag = wrapped.sublist(
      _ephemeralKeyLength + _nonceLength,
      _ephemeralKeyLength + _nonceLength + _tagLength,
    );
    final ciphertext = wrapped.sublist(_ephemeralKeyLength + _nonceLength + _tagLength);

    final ephemeralPoint = _domainParams.curve.decodePoint(ephemeralPubBytes)!;
    final sharedPoint = (ephemeralPoint * privateKeyD)!;
    final sharedPointBytes = sharedPoint.getEncoded(false); // uncompressed, 65 bytes

    // HKDF-SHA256, ikm = ephemeral_pubkey || shared_point, no salt/info.
    final ikm = Uint8List.fromList([...ephemeralPubBytes, ...sharedPointBytes]);
    final hkdf = HKDFKeyDerivator(SHA256Digest())
      ..init(HkdfParameters(ikm, 32));
    final derivedKey = Uint8List(32);
    hkdf.deriveKey(null, 0, derivedKey, 0);

    final gcm = GCMBlockCipher(AESEngine())
      ..init(false, AEADParameters(KeyParameter(derivedKey), _tagLength * 8, nonce, Uint8List(0)));

    final withTag = Uint8List.fromList([...ciphertext, ...tag]);
    return gcm.process(withTag);
  }

  // ---------------------------------------------------------------------
  // Fernet (AES-128-CBC + HMAC-SHA256), matching python `cryptography.fernet`
  // ---------------------------------------------------------------------
  Uint8List _fernetDecrypt(Uint8List fernetTokenBytesAsBase64Text, Uint8List rawKey32) {
    // ciphertext arrives as the raw bytes of the base64url TEXT that
    // Fernet.encrypt() produced.
    final tokenText = utf8.decode(fernetTokenBytesAsBase64Text);
    final token = base64Url.decode(base64.normalize(tokenText));

    final signingKey = rawKey32.sublist(0, 16);
    final encryptionKey = rawKey32.sublist(16, 32);

    final payload = token.sublist(0, token.length - 32);
    final signature = token.sublist(token.length - 32);

    final hmac = pkg_crypto.Hmac(pkg_crypto.sha256, signingKey);
    final expectedSig = hmac.convert(payload).bytes;
    if (!_constantTimeEquals(expectedSig, signature)) {
      throw StateError('Integrity check failed: Fernet HMAC signature mismatch '
          '(file may have been tampered with, or keys are out of sync).');
    }

    // payload = version(1) + timestamp(8) + iv(16) + ciphertext
    final iv = payload.sublist(9, 25);
    final cbcCiphertext = payload.sublist(25);

    final cbc = CBCBlockCipher(AESEngine())
      ..init(false, ParametersWithIV(KeyParameter(encryptionKey), iv));

    final decrypted = Uint8List(cbcCiphertext.length);
    var offset = 0;
    while (offset < cbcCiphertext.length) {
      offset += cbc.processBlock(cbcCiphertext, offset, decrypted, offset);
    }

    return _pkcs7Unpad(decrypted);
  }

  Uint8List _pkcs7Unpad(Uint8List data) {
    final padLength = data.last;
    return data.sublist(0, data.length - padLength);
  }

  bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var result = 0;
    for (var i = 0; i < a.length; i++) {
      result |= a[i] ^ b[i];
    }
    return result == 0;
  }
}
