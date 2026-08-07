import 'package:flutter/foundation.dart';

/// Mirrors the "UserSession" in-application data structure described in
/// section 5.4 of the report. The ECC private key is deliberately NOT
/// stored here — it stays in flutter_secure_storage and is only pulled
/// into memory for the instant a decrypt operation needs it.
class Session extends ChangeNotifier {
  String? ethereumAddress;
  String? eccPublicKeyPem;
  bool keysInitialised = false;

  void setInitialised(String address, String publicKeyPem) {
    ethereumAddress = address;
    eccPublicKeyPem = publicKeyPem;
    keysInitialised = true;
    notifyListeners();
  }
}
