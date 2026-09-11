// identity_provider.dart
//
// App-wide state for "who am I": the current user's ECC keys + derived
// address, loaded from secure storage on launch (or generated fresh on
// first run) and registered with the backend so others can find our
// public key.

import 'package:flutter/foundation.dart';

import '../services/api_service.dart';
import '../services/crypto_service.dart';
import '../services/secure_storage_service.dart';

class IdentityProvider extends ChangeNotifier {
  final ApiService api;

  IdentityProvider({required this.api});

  String? privateKeyHex;
  String? publicKeyHex;
  String? address;
  bool isLoading = true;
  String? error;

  bool get hasIdentity => address != null;

  /// Loads an existing identity from secure storage, or generates and
  /// persists a brand new one on first launch, then registers the public
  /// key with the backend.
  Future<void> bootstrap() async {
    isLoading = true;
    notifyListeners();

    try {
      final hasExisting = await SecureStorageService.hasIdentity();

      if (hasExisting) {
        privateKeyHex = await SecureStorageService.getPrivateKey();
        publicKeyHex = await SecureStorageService.getPublicKey();
        address = await SecureStorageService.getAddress();
      } else {
        final keyPair = CryptoService.generateEccKeyPair();
        final derivedAddress = CryptoService.deriveAddress(keyPair.privateKeyHex);

        await SecureStorageService.saveIdentity(
          privateKeyHex: keyPair.privateKeyHex,
          publicKeyHex: keyPair.publicKeyHex,
          address: derivedAddress,
        );

        privateKeyHex = keyPair.privateKeyHex;
        publicKeyHex = keyPair.publicKeyHex;
        address = derivedAddress;
      }

      // Always (re-)register — cheap, idempotent, and covers the case
      // where the backend's local DB was reset but the phone kept its keys.
      await api.registerPublicKey(address: address!, publicKey: publicKeyHex!);

      error = null;
    } catch (e) {
      error = e.toString();
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }
}
