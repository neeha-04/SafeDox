import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../models/document_entry.dart';

/// Thin REST client for the Flask backend endpoints defined in backend/app.py.
///
/// Change [baseUrl] to point at wherever you're running the Flask server:
///  - Android emulator talking to a Flask server on your own machine: http://10.0.2.2:5000
///  - Physical device on the same Wi-Fi as your laptop: http://<your-laptop-LAN-IP>:5000
///  - Deployed backend (Render/Railway/etc.): https://your-app.onrender.com
class ApiService {
  final String baseUrl;
  ApiService({this.baseUrl = 'http://10.0.2.2:5000'});

  Future<void> register(String ethereumAddress, String publicKeyHex) async {
    final res = await http.post(
      Uri.parse('$baseUrl/register'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'ethereum_address': ethereumAddress,
        'public_key_hex': publicKeyHex,
      }),
    );
    if (res.statusCode >= 300) {
      throw Exception('Registration failed: ${res.body}');
    }
  }

  Future<Map<String, dynamic>> shareDocument({
    required Uint8List fileBytes,
    required String fileName,
    required String senderAddress,
    required String receiverAddress,
    required int viewLimit,
  }) async {
    final request = http.MultipartRequest('POST', Uri.parse('$baseUrl/share'))
      ..fields['sender_address'] = senderAddress
      ..fields['receiver_address'] = receiverAddress
      ..fields['view_limit'] = viewLimit.toString()
      ..files.add(http.MultipartFile.fromBytes('file', fileBytes, filename: fileName));

    final streamed = await request.send();
    final res = await http.Response.fromStream(streamed);
    if (res.statusCode >= 300) {
      throw Exception('Share failed: ${res.body}');
    }
    return jsonDecode(res.body);
  }

  Future<List<DocumentEntry>> listReceivedDocuments(String receiverAddress) async {
    final res = await http.get(Uri.parse('$baseUrl/list-documents/$receiverAddress'));
    if (res.statusCode >= 300) {
      throw Exception('Failed to list documents: ${res.body}');
    }
    final List data = jsonDecode(res.body);
    return data.map((e) => DocumentEntry.fromJson(e)).toList();
  }

  Future<List<DocumentEntry>> listSentDocuments(String senderAddress) async {
    final res = await http.get(Uri.parse('$baseUrl/sent-documents/$senderAddress'));
    if (res.statusCode >= 300) {
      throw Exception('Failed to list sent documents: ${res.body}');
    }
    final List data = jsonDecode(res.body);
    return data.map((e) => DocumentEntry.fromJson(e)).toList();
  }

  /// Returns ciphertext + wrapped key (still encrypted) — decryption happens
  /// on-device in CryptoService, never here.
  Future<Map<String, dynamic>> accessDocument(int documentId) async {
    final res = await http.post(Uri.parse('$baseUrl/access-document/$documentId'));
    if (res.statusCode >= 300) {
      throw Exception('Access denied: ${res.body}');
    }
    return jsonDecode(res.body);
  }

  Future<void> revoke(int documentId, {bool unpinFromIpfs = false}) async {
    final res = await http.post(
      Uri.parse('$baseUrl/revoke/$documentId'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'unpin_from_ipfs': unpinFromIpfs}),
    );
    if (res.statusCode >= 300) {
      throw Exception('Revoke failed: ${res.body}');
    }
  }
}
