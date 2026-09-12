// crypto_service.dart — SafeDox Phase 1: on-device encryption.
//
// Implements the same conceptual scheme as backend/encryption.py, but runs
// entirely on the sender's / receiver's phone (docs Section F, Layer 1:
// "All cryptographic operations for the user occur here"). The Flask
// backend only ever sees the ciphertext and wrapped key this file produces
// — it never has the private key or AES session key needed to read them.
//
// Scheme:
//   1. Every user generates an ECC (secp256k1) keypair once, on first
//      launch. Private key -> flutter_secure_storage (hardware keychain).
//      Public key -> registered with the backend so others can encrypt for us.
//   2. Every document gets a fresh random AES-256 key.
//   3. The AES key is wrapped via ECIES: ephemeral ECDH with the
//      receiver's public key -> HKDF-SHA256 -> AES-256-GCM.
//   4. The document itself is encrypted with AES-256-CBC + HMAC-SHA256
//      (encrypt-then-MAC), mirroring the "Fernet" scheme used server-side
//      for testing, giving both confidentiality and tamper-evidence.
//
// Because encryption and decryption both happen inside this same app
// (sender's phone encrypts, receiver's phone decrypts), this format only
// needs to be self-consistent — it does not need to byte-match Python's
// Fernet/eciespy formats, which exist server-side purely as a reference
// implementation for testing the scheme in isolation.

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';
import 'package:cryptography/cryptography.dart' as crypto;
import 'package:web3dart/web3dart.dart' as w3;

class SafeDoxCryptoException implements Exception {
  final String message;
  SafeDoxCryptoException(this.message);
  @override
  String toString() => 'SafeDoxCryptoException: $message';
}

class EccKeyPair {
  final String privateKeyHex;
  final String publicKeyHex; // uncompressed, 65 bytes -> 130 hex chars
  EccKeyPair(this.privateKeyHex, this.publicKeyHex);
}

class CryptoService {
  static final ECDomainParameters _domain = ECDomainParameters('secp256k1');
  static final SecureRandom _secureRandom = _seededSecureRandom();

  static SecureRandom _seededSecureRandom() {
    final rnd = FortunaRandom();
    final seedSource = Random.secure();
    final seed = Uint8List.fromList(
      List<int>.generate(32, (_) => seedSource.nextInt(256)),
    );
    rnd.seed(KeyParameter(seed));
    return rnd;
  }

  // -------------------------------------------------------------------
  // 1. ECC identity keypair (generated once per user)
  // -------------------------------------------------------------------

  /// Generates a fresh secp256k1 keypair for a new user identity.
  static EccKeyPair generateEccKeyPair() {
    final keyGen = ECKeyGenerator();
    keyGen.init(ParametersWithRandom(
      ECKeyGeneratorParameters(_domain),
      _secureRandom,
    ));
    final pair = keyGen.generateKeyPair();
    final priv = pair.privateKey as ECPrivateKey;
    final pub = pair.publicKey as ECPublicKey;

    final privHex = _bigIntToHex(priv.d!, 32);
    final pubHex = _hex(pub.Q!.getEncoded(false)); // uncompressed point

    return EccKeyPair(privHex, pubHex);
  }

  static ECPrivateKey _privateKeyFromHex(String hex) {
    final d = BigInt.parse(hex.startsWith('0x') ? hex.substring(2) : hex, radix: 16);
    return ECPrivateKey(d, _domain);
  }

  static ECPublicKey _publicKeyFromHex(String hex) {
    final bytes = _bytesFromHex(hex);
    final point = _domain.curve.decodePoint(bytes);
    return ECPublicKey(point, _domain);
  }

  /// Derives this identity's Ethereum-format address (0x + 20 bytes) from
  /// its secp256k1 private key, using the standard Ethereum derivation
  /// (Keccak-256 of the uncompressed public key, last 20 bytes). Since our
  /// ECC keys already use the same curve Ethereum does, this gives every
  /// SafeDox user a valid on-chain identity without needing a separate
  /// "wallet" concept, and without that address ever needing to hold real
  /// funds (the backend relayer pays all gas — see blockchain_service.py).
  static String deriveAddress(String privateKeyHex) {
    final clean = privateKeyHex.startsWith('0x') ? privateKeyHex.substring(2) : privateKeyHex;
    final ethKey = w3.EthPrivateKey.fromHex(clean);
    return ethKey.address.hexEip55;
  }

  // -------------------------------------------------------------------
  // 2 & 3. AES session key + ECIES wrapping
  // -------------------------------------------------------------------

  static Uint8List generateAesKey() {
    final rnd = Random.secure();
    return Uint8List.fromList(List<int>.generate(32, (_) => rnd.nextInt(256)));
  }

  /// Wraps [aesKey] so only the holder of [receiverPublicKeyHex]'s matching
  /// private key can recover it. Returns:
  ///   ephemeralPubKey(65 bytes) || nonce(12 bytes) || ciphertext+tag
  static Future<Uint8List> wrapAesKey(Uint8List aesKey, String receiverPublicKeyHex) async {
    final receiverPub = _publicKeyFromHex(receiverPublicKeyHex);

    // Fresh ephemeral keypair per wrap operation (standard ECIES practice —
    // never reuse the ephemeral key).
    final ephemeral = generateEccKeyPair();
    final ephemeralPriv = _privateKeyFromHex(ephemeral.privateKeyHex);
    final ephemeralPubBytes = _bytesFromHex(ephemeral.publicKeyHex);

    final sharedSecret = _ecdh(ephemeralPriv, receiverPub);
    final derivedKey = await _hkdf(sharedSecret);

    final aesGcm = crypto.AesGcm.with256bits();
    final nonce = aesGcm.newNonce();
    final secretBox = await aesGcm.encrypt(
      aesKey,
      secretKey: crypto.SecretKeyData(derivedKey),
      nonce: nonce,
    );

    final out = BytesBuilder();
    out.add(ephemeralPubBytes);
    out.add(nonce);
    out.add(secretBox.cipherText);
    out.add(secretBox.mac.bytes);
    return out.toBytes();
  }

  /// Reverses [wrapAesKey] using our own private key.
  static Future<Uint8List> unwrapAesKey(Uint8List wrapped, String ownPrivateKeyHex) async {
    if (wrapped.length < 65 + 12 + 16) {
      throw SafeDoxCryptoException('Wrapped key payload is too short / corrupted.');
    }
    final ephemeralPubBytes = wrapped.sublist(0, 65);
    final nonce = wrapped.sublist(65, 65 + 12);
    final rest = wrapped.sublist(65 + 12);
    final tag = rest.sublist(rest.length - 16);
    final cipherText = rest.sublist(0, rest.length - 16);

    final ephemeralPub = ECPublicKey(
      _domain.curve.decodePoint(ephemeralPubBytes),
      _domain,
    );
    final ownPriv = _privateKeyFromHex(ownPrivateKeyHex);

    final sharedSecret = _ecdh(ownPriv, ephemeralPub);
    final derivedKey = await _hkdf(sharedSecret);

    final aesGcm = crypto.AesGcm.with256bits();
    try {
      final plain = await aesGcm.decrypt(
        crypto.SecretBox(cipherText, nonce: nonce, mac: crypto.Mac(tag)),
        secretKey: crypto.SecretKeyData(derivedKey),
      );
      return Uint8List.fromList(plain);
    } on crypto.SecretBoxAuthenticationError {
      throw SafeDoxCryptoException(
          'Key unwrap failed authentication — wrong key or tampered payload.');
    }
  }

  static Uint8List _ecdh(ECPrivateKey myPriv, ECPublicKey theirPub) {
    final agreement = ECDHBasicAgreement();
    agreement.init(myPriv);
    final secret = agreement.calculateAgreement(theirPub);
    return _bigIntToBytes(secret, 32);
  }

  static Future<Uint8List> _hkdf(Uint8List sharedSecret) async {
    final hkdf = crypto.Hkdf(hmac: crypto.Hmac.sha256(), outputLength: 32);
    final derived = await hkdf.deriveKey(
      secretKey: crypto.SecretKeyData(sharedSecret),
      info: utf8.encode('SafeDox-ECIES-v1'),
    );
    return Uint8List.fromList(await derived.extractBytes());
  }

  // -------------------------------------------------------------------
  // 4. Document encryption — AES-256-CBC + HMAC-SHA256 (encrypt-then-MAC)
  // -------------------------------------------------------------------

  /// Encrypts [plaintext] with [aesKey]. Output format:
  ///   iv(16 bytes) || ciphertext || hmac(32 bytes)
  /// where hmac = HMAC-SHA256(macKey, iv || ciphertext).
  static Uint8List encryptDocument(Uint8List plaintext, Uint8List aesKey) {
    final encKey = _sha256(Uint8List.fromList([...aesKey, 0x01])); // domain-separated subkey
    final macKey = _sha256(Uint8List.fromList([...aesKey, 0x02]));

    final iv = Uint8List.fromList(
      List<int>.generate(16, (_) => Random.secure().nextInt(256)),
    );

    final cbc = CBCBlockCipher(AESEngine())
      ..init(true, ParametersWithIV(KeyParameter(encKey), iv));

    final padded = _pkcs7Pad(plaintext, 16);
    final cipherText = Uint8List(padded.length);
    for (var offset = 0; offset < padded.length; offset += 16) {
      cbc.processBlock(padded, offset, cipherText, offset);
    }

    final hmac = HMac(SHA256Digest(), 64)..init(KeyParameter(macKey));
    final toMac = Uint8List.fromList([...iv, ...cipherText]);
    final tag = Uint8List(32);
    hmac.update(toMac, 0, toMac.length);
    hmac.doFinal(tag, 0);

    return Uint8List.fromList([...iv, ...cipherText, ...tag]);
  }

  /// Reverses [encryptDocument]. Throws [SafeDoxCryptoException] if the
  /// HMAC doesn't verify — this is the tamper-detection check at the
  /// crypto layer (in addition to the CID check done against the blockchain).
  static Uint8List decryptDocument(Uint8List payload, Uint8List aesKey) {
    if (payload.length < 16 + 32) {
      throw SafeDoxCryptoException('Ciphertext payload is too short / corrupted.');
    }
    final encKey = _sha256(Uint8List.fromList([...aesKey, 0x01]));
    final macKey = _sha256(Uint8List.fromList([...aesKey, 0x02]));

    final iv = payload.sublist(0, 16);
    final tag = payload.sublist(payload.length - 32);
    final cipherText = payload.sublist(16, payload.length - 32);

    final hmac = HMac(SHA256Digest(), 64)..init(KeyParameter(macKey));
    final toMac = Uint8List.fromList([...iv, ...cipherText]);
    final expectedTag = Uint8List(32);
    hmac.update(toMac, 0, toMac.length);
    hmac.doFinal(expectedTag, 0);

    if (!_constantTimeEquals(tag, expectedTag)) {
      throw SafeDoxCryptoException(
          'HMAC verification failed — ciphertext was tampered with or the key is wrong.');
    }

    final cbc = CBCBlockCipher(AESEngine())
      ..init(false, ParametersWithIV(KeyParameter(encKey), iv));

    final decrypted = Uint8List(cipherText.length);
    for (var offset = 0; offset < cipherText.length; offset += 16) {
      cbc.processBlock(cipherText, offset, decrypted, offset);
    }

    return _pkcs7Unpad(decrypted);
  }

  // -------------------------------------------------------------------
  // Helpers
  // -------------------------------------------------------------------

  static Uint8List _sha256(Uint8List data) {
    final digest = SHA256Digest();
    return digest.process(data);
  }

  static Uint8List _pkcs7Pad(Uint8List data, int blockSize) {
    final padLen = blockSize - (data.length % blockSize);
    return Uint8List.fromList([...data, ...List.filled(padLen, padLen)]);
  }

  static Uint8List _pkcs7Unpad(Uint8List data) {
    if (data.isEmpty) return data;
    final padLen = data.last;
    if (padLen < 1 || padLen > 16 || padLen > data.length) {
      throw SafeDoxCryptoException('Invalid PKCS7 padding.');
    }
    return data.sublist(0, data.length - padLen);
  }

  static bool _constantTimeEquals(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  static String _hex(Uint8List bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  static Uint8List _bytesFromHex(String hex) {
    final clean = hex.startsWith('0x') ? hex.substring(2) : hex;
    final result = Uint8List(clean.length ~/ 2);
    for (var i = 0; i < result.length; i++) {
      result[i] = int.parse(clean.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return result;
  }

  static String _bigIntToHex(BigInt value, int byteLength) =>
      _hex(_bigIntToBytes(value, byteLength));

  static Uint8List _bigIntToBytes(BigInt value, int byteLength) {
    final bytes = Uint8List(byteLength);
    var v = value;
    for (var i = byteLength - 1; i >= 0; i--) {
      bytes[i] = (v & BigInt.from(0xff)).toInt();
      v = v >> 8;
    }
    return bytes;
  }
}
