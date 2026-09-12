import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:web3dart/crypto.dart';
import 'package:web3dart/web3dart.dart';
import 'package:convert/convert.dart';

/// Module 1 — Key Management Module.
///
/// Generates a secp256k1 keypair on first launch (Algorithm 1, Steps 1-3).
/// The SAME keypair serves double duty: it's both the user's Ethereum
/// wallet key (for signing/identifying on-chain) and their ECC key for
/// ECIES document-key unwrapping — this is a deliberate simplification so
/// students don't need to juggle two separate key pairs. The private key
/// never leaves flutter_secure_storage (Android Keystore / iOS Keychain).
class KeyManagementService {
  static const _storage = FlutterSecureStorage();
  static const _privateKeyStorageKey = 'safedox_ecc_private_key_hex';

  /// Returns true if a key pair already exists on this device.
  Future<bool> hasExistingKeyPair() async {
    final existing = await _storage.read(key: _privateKeyStorageKey);
    return existing != null;
  }

  /// Algorithm 1, Steps 1-3: generate (or load) the on-device key pair.
  /// Returns (ethereumAddress, uncompressedPublicKeyHex) — the private key
  /// itself is never returned from this method.
  Future<(String address, String publicKeyHex)> initialiseKeys() async {
    final existingPk = await _storage.read(key: _privateKeyStorageKey);

    late EthPrivateKey credentials;
    if (existingPk != null) {
      credentials = EthPrivateKey.fromHex(existingPk);
    } else {
      credentials = EthPrivateKey.createRandom(Random.secure());
      await _storage.write(
        key: _privateKeyStorageKey,
        value: bytesToHex(credentials.privateKey, include0x: true),
      );
    }

    final address = credentials.address.hexEip55;

    // Uncompressed public key = 0x04 + 32-byte X + 32-byte Y (65 bytes total),
    // which is the format ECIES / eciespy expects.
    final pubKeyBytes = privateKeyToPublic(credentials.privateKeyInt);
    final uncompressed = Uint8List.fromList([0x04, ...pubKeyBytes]);
    final publicKeyHex = hex.encode(uncompressed);

    return (address, publicKeyHex);
  }

  /// Used only by CryptoService at the moment of decryption (Module 6).
  /// The returned BigInt is held in memory for the shortest time possible
  /// by the caller and never logged or persisted anywhere else.
  Future<BigInt> loadPrivateKeyForDecryption() async {
    final hexKey = await _storage.read(key: _privateKeyStorageKey);
    if (hexKey == null) {
      throw StateError('No key pair found — call initialiseKeys() first.');
    }
    return hexToInt(hexKey);
  }

  Future<void> wipeKeys() async {
    await _storage.delete(key: _privateKeyStorageKey);
  }
}
