// secure_storage_service.dart
//
// Wraps flutter_secure_storage (docs Section G/H, Step 1.1) so the ECC
// private key lives only in the device's hardware-backed keychain
// (Android Keystore / iOS Keychain) and is never written to plain files,
// SharedPreferences, or transmitted anywhere.

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SecureStorageService {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  static const _kPrivateKey = 'safedox_ecc_private_key';
  static const _kPublicKey = 'safedox_ecc_public_key';
  static const _kAddress = 'safedox_wallet_address';

  static Future<void> saveIdentity({
    required String privateKeyHex,
    required String publicKeyHex,
    required String address,
  }) async {
    await _storage.write(key: _kPrivateKey, value: privateKeyHex);
    await _storage.write(key: _kPublicKey, value: publicKeyHex);
    await _storage.write(key: _kAddress, value: address);
  }

  static Future<String?> getPrivateKey() => _storage.read(key: _kPrivateKey);
  static Future<String?> getPublicKey() => _storage.read(key: _kPublicKey);
  static Future<String?> getAddress() => _storage.read(key: _kAddress);

  static Future<bool> hasIdentity() async {
    final key = await getPrivateKey();
    return key != null && key.isNotEmpty;
  }

  /// Wipes the local identity. Does NOT affect anything already recorded
  /// on-chain or pinned to IPFS — this only clears this device's local keys.
  static Future<void> clearIdentity() async {
    await _storage.delete(key: _kPrivateKey);
    await _storage.delete(key: _kPublicKey);
    await _storage.delete(key: _kAddress);
  }
}
