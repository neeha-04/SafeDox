import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:safedox_app/services/crypto.dart';
import 'vectors.dart';

void main() {
  test('opens a document produced by the web client scheme (Python reference vector)', () {
    final jwk = jsonDecode(vecPrivateJwk) as Map<String, dynamic>;
    final aes = unwrapKey(b64(vecWrappedB64), jwk);
    expect(b64e(aes), vecAesKeyB64);
    final plain = decryptDoc(b64(vecDocB64), aes);
    expect(utf8.decode(plain), vecPlain);
  });

  test('restores a key backup made by the web client scheme', () {
    final jwk = restoreKey([vecBackup, vecPassword]);
    expect(jwk['d'], (jsonDecode(vecPrivateJwk) as Map)['d']);
  });

  test('wrong password is rejected', () {
    expect(() => restoreKey([vecBackup, 'nope-nope-nope']), throwsException);
  });

  test('tampered document is rejected', () {
    final jwk = jsonDecode(vecPrivateJwk) as Map<String, dynamic>;
    final aes = unwrapKey(b64(vecWrappedB64), jwk);
    final bad = Uint8List.fromList(b64(vecDocB64))..[20] ^= 1;
    expect(() => decryptDoc(bad, aes), throwsException);
  });

  test('send -> receive round trip with a freshly generated identity', () {
    final id = generateIdentity(0);
    final jwk = Map<String, dynamic>.from(id['jwk'] as Map);
    final doc = Uint8List.fromList(List<int>.generate(100000, (i) => i % 251));
    final up = prepareUpload({'bytes': doc, 'pub': id['public_key']});
    final back = openDocument({'wrapped': b64e(up['wrapped'] as Uint8List), 'cipher': b64e(up['cipher'] as Uint8List), 'jwk': jwk});
    expect(back, doc);
  });

  test('new identity has the shape the web client expects', () {
    final id = generateIdentity(0);
    expect((id['address'] as String).length, 42);
    expect((id['public_key'] as String).startsWith('0x04'), isTrue);
    expect((id['public_key'] as String).length, 2 + 130);
    final jwk = id['jwk'] as Map;
    for (final k in ['x', 'y', 'd']) {
      expect(base64Url.normalize(jwk[k] as String).isNotEmpty, isTrue);
      expect(base64Url.decode(base64Url.normalize(jwk[k] as String)).length, 32);
    }
  });

  test('key backup round trip (small iteration count for speed)', () {
    final id = generateIdentity(0);
    final backup = makeBackup([jsonEncode(id['jwk']), 'a-long-password', '1000']);
    final jwk = restoreKey([backup, 'a-long-password']);
    expect(jwk['d'], (id['jwk'] as Map)['d']);
  });
}
