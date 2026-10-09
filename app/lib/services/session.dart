import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'api.dart';

/// Who is logged in. The private key (JWK) lives only in the device's encrypted storage.
class Session {
  static const _store = FlutterSecureStorage(aOptions: AndroidOptions(encryptedSharedPreferences: true));
  static final ValueNotifier<bool> loggedIn = ValueNotifier<bool>(false);

  static Api? _api;
  static Api get api => _api!;
  static String username = '', address = '', server = '', publicKey = '';
  static Map<String, dynamic> jwk = {};

  static void start({required String server, required String username, required String address, required String publicKey, required Map<String, dynamic> jwk}) {
    Session.server = server;
    Session.username = username;
    Session.address = address;
    Session.publicKey = publicKey;
    Session.jwk = jwk;
    _api = Api(server);
  }

  static Future<void> save() => _store.write(
      key: 'session', value: jsonEncode({'u': username, 'a': address, 's': server, 'p': publicKey, 'k': jwk}));

  /// Restores a saved login. Returns false if there is none (or it is damaged).
  static Future<bool> load() async {
    try {
      final s = await _store.read(key: 'session');
      if (s == null) return false;
      final m = jsonDecode(s) as Map<String, dynamic>;
      start(
          server: m['s'] as String,
          username: m['u'] as String,
          address: m['a'] as String,
          publicKey: (m['p'] ?? '') as String,
          jwk: Map<String, dynamic>.from(m['k'] as Map));
      loggedIn.value = true;
      return true;
    } catch (_) {
      await _store.deleteAll();
      return false;
    }
  }

  static Future<void> logout() async {
    await _store.delete(key: 'session');
    loggedIn.value = false;
  }

  /// Remembers the last server typed on the login screen.
  static Future<String?> lastServer() => _store.read(key: 'server');
  static Future<void> rememberServer(String s) => _store.write(key: 'server', value: s);
}

/// Offline copies ("Download to app"): still encrypted on disk, readable only with the key above.
class Offline {
  static Future<Directory> _dir() async {
    final d = Directory('${(await getApplicationDocumentsDirectory()).path}/dl');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static Future<File> _file(int id) async => File('${(await _dir()).path}/dl_${Session.address}_$id.json');

  static Future<void> save(Map<String, dynamic> m) async => (await _file(m['doc_id'] as int)).writeAsString(jsonEncode(m));

  static Future<void> delete(int id) async {
    final f = await _file(id);
    if (await f.exists()) await f.delete();
  }

  /// All saved copies for the current user; expired ones are removed.
  static Future<List<Map<String, dynamic>>> list() async {
    final out = <Map<String, dynamic>>[];
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final prefix = 'dl_${Session.address}_';
    for (final f in (await _dir()).listSync().whereType<File>()) {
      final name = f.path.split(Platform.pathSeparator).last;
      if (!name.startsWith(prefix)) continue;
      try {
        final m = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        if (m['deadline'] != null && now > (m['deadline'] as int)) {
          await f.delete();
          continue;
        }
        out.add(m);
      } catch (_) {
        await f.delete();
      }
    }
    out.sort((a, b) => ((b['saved_at'] ?? 0) as int).compareTo((a['saved_at'] ?? 0) as int));
    return out;
  }

  static Future<void> deleteAll() async {
    final prefix = 'dl_${Session.address}_';
    for (final f in (await _dir()).listSync().whereType<File>()) {
      if (f.path.split(Platform.pathSeparator).last.startsWith(prefix)) await f.delete();
    }
  }
}
