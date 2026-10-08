import 'dart:convert';
import 'package:http/http.dart' as http;

class Api {
  Api(this.base);
  final String base;

  Map<String, dynamic> _json(http.Response r) {
    Map<String, dynamic> body;
    try { body = jsonDecode(r.body) as Map<String, dynamic>; }
    catch (_) { throw Exception('Server error (${r.statusCode}). Try again in a moment.'); }
    if (r.statusCode >= 400) throw Exception(body['error'] ?? 'Request failed (${r.statusCode})');
    return body;
  }

  Future<Map<String, dynamic>> login(String u, String p) async => _json(await http
      .post(Uri.parse('$base/api/auth/login'), headers: {'Content-Type': 'application/json'}, body: jsonEncode({'username': u, 'password': p}))
      .timeout(const Duration(seconds: 30)));

  Future<List<dynamic>> inbox(String address) async =>
      _json(await http.get(Uri.parse('$base/api/inbox/$address')).timeout(const Duration(seconds: 40)))['documents'] as List<dynamic>;

  /// Spends one view on-chain and returns ciphertext + wrapped key.
  Future<Map<String, dynamic>> access(int docId, String address) async => _json(await http
      .post(Uri.parse('$base/api/access'), headers: {'Content-Type': 'application/json'}, body: jsonEncode({'doc_id': docId, 'requester': address}))
      .timeout(const Duration(minutes: 2)));
}
