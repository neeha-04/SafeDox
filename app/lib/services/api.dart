import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:http/http.dart' as http;

class ApiError implements Exception {
  ApiError(this.message, [this.status]);
  final String message;
  final int? status;
  @override
  String toString() => message;
}

String cleanError(Object e) {
  if (e is ApiError) return e.message;
  return e.toString().replaceFirst('Exception: ', '');
}

class Api {
  Api(String base) : base = base.trim().replaceAll(RegExp(r'/+$'), '');
  final String base;

  Uri _u(String p) => Uri.parse('$base$p');
  static const _json = {'Content-Type': 'application/json'};

  Map<String, dynamic> _parse(http.Response r) {
    Map<String, dynamic> body;
    try {
      body = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      throw ApiError(
          r.statusCode == 404
              ? 'The server does not recognise this request (is the server address right?).'
              : 'Server error (${r.statusCode}). Please try again in a moment.',
          r.statusCode);
    }
    if (r.statusCode >= 400) throw ApiError((body['error'] ?? 'Request failed (${r.statusCode})').toString(), r.statusCode);
    return body;
  }

  Future<T> _guard<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on ApiError {
      rethrow;
    } on TimeoutException {
      throw ApiError('The server took too long to respond. If it was asleep it is waking up — try again in a few seconds.');
    } on SocketException {
      throw ApiError('No connection to the server. Check your internet and the server address.');
    } on HandshakeException {
      throw ApiError('Secure connection to the server failed.');
    } on http.ClientException {
      throw ApiError('No connection to the server. Check your internet and the server address.');
    } on FormatException {
      throw ApiError('The server address is not valid.');
    }
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body, {Duration t = const Duration(seconds: 60)}) =>
      _guard(() async => _parse(await http.post(_u(path), headers: _json, body: jsonEncode(body)).timeout(t)));

  Future<Map<String, dynamic>> _get(String path, {Duration t = const Duration(seconds: 60)}) =>
      _guard(() async => _parse(await http.get(_u(path)).timeout(t)));

  /// Wakes a sleeping server and checks the address is a SafeDox server.
  Future<Map<String, dynamic>> health() => _get('/api/health', t: const Duration(seconds: 90));

  Future<Map<String, dynamic>> login(String u, String p) => _post('/api/auth/login', {'username': u, 'password': p});

  Future<void> register(String u, String p, String address, String pub, String backup) async {
    await _post('/api/auth/register', {'username': u, 'password': p, 'address': address, 'public_key': pub, 'key_backup': backup});
  }

  Future<Map<String, dynamic>> rekey(String u, String p, String pub) => _post('/api/auth/rekey', {'username': u, 'password': p, 'public_key': pub});

  Future<void> saveBackup(String u, String p, String backup) async {
    await _post('/api/auth/backup', {'username': u, 'password': p, 'key_backup': backup});
  }

  Future<void> changePassword(String u, String oldP, String newP, String backup) async {
    await _post('/api/auth/change_password', {'username': u, 'old_password': oldP, 'new_password': newP, 'key_backup': backup});
  }

  Future<Map<String, dynamic>> user(String username) => _get('/api/user/${Uri.encodeComponent(username)}');

  Future<List<dynamic>> inbox(String address) async => (await _get('/api/inbox/$address'))['documents'] as List<dynamic>;

  Future<List<dynamic>> sent(String address) async => (await _get('/api/sent/$address'))['documents'] as List<dynamic>;

  /// Spends one view on-chain and returns ciphertext + wrapped key. Can take a while (blockchain write).
  Future<Map<String, dynamic>> access(int docId, String address) =>
      _post('/api/access', {'doc_id': docId, 'requester': address}, t: const Duration(minutes: 3));

  Future<void> revoke(int docId, String address) async {
    await _post('/api/revoke', {'doc_id': docId, 'requester': address}, t: const Duration(minutes: 2));
  }

  /// Receiver removes a document from their own inbox (chain record and sender's copy untouched).
  Future<void> deleteFromInbox(int docId, String address) async {
    await _post('/api/inbox/delete', {'doc_id': docId, 'requester': address});
  }

  Future<void> erase(int docId, String address) async {
    await _post('/api/erase', {'doc_id': docId, 'requester': address}, t: const Duration(minutes: 2));
  }

  Future<Map<String, dynamic>> upload({
    required Uint8List cipher,
    required Uint8List wrapped,
    required String sender,
    required String receiver,
    required int views,
    required String filename,
    required bool allowDownload,
    required int expiresIn,
  }) =>
      _guard(() async {
        final req = http.MultipartRequest('POST', _u('/api/upload'))
          ..fields['sender'] = sender
          ..fields['receiver'] = receiver
          ..fields['view_limit'] = '$views'
          ..fields['expires_in'] = '$expiresIn'
          ..fields['allow_download'] = allowDownload ? 'true' : 'false'
          ..fields['wrapped_key'] = base64.encode(wrapped)
          ..files.add(http.MultipartFile.fromBytes('ciphertext', cipher, filename: filename));
        final streamed = await req.send().timeout(const Duration(minutes: 4));
        return _parse(await http.Response.fromStream(streamed));
      });
}
