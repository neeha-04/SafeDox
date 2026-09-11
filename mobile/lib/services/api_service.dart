// api_service.dart — REST client for the Flask backend (docs Section G:
// "http package — Standard, reliable HTTP client for Flutter-to-backend
// communication with Flask").
//
// Every call here sends/receives only ciphertext, wrapped keys, addresses,
// and metadata — never plaintext documents or private keys.

import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

class ApiException implements Exception {
  final String message;
  final int? statusCode;
  ApiException(this.message, {this.statusCode});
  @override
  String toString() => 'ApiException($statusCode): $message';
}

class SafeDoxDocument {
  final int docId;
  final String cid;
  final String sender;
  final String receiver;
  final int viewLimit;
  final int viewsRemaining;
  final bool revoked;
  final int timestamp;

  SafeDoxDocument({
    required this.docId,
    required this.cid,
    required this.sender,
    required this.receiver,
    required this.viewLimit,
    required this.viewsRemaining,
    required this.revoked,
    required this.timestamp,
  });

  factory SafeDoxDocument.fromJson(Map<String, dynamic> json) => SafeDoxDocument(
        docId: json['doc_id'] as int,
        cid: json['cid'] as String,
        sender: json['sender'] as String,
        receiver: json['receiver'] as String,
        viewLimit: json['view_limit'] as int,
        viewsRemaining: json['views_remaining'] as int,
        revoked: json['revoked'] as bool,
        timestamp: json['timestamp'] as int,
      );

  bool get isAccessible => !revoked && viewsRemaining > 0;
}

class ApiService {
  /// Base URL of the Flask backend. Change this to your deployed backend's
  /// URL, or http://10.0.2.2:5000 for the Android emulator talking to a
  /// backend running on your development machine's localhost.
  final String baseUrl;

  ApiService({this.baseUrl = 'http://10.0.2.2:5000'});

  Uri _uri(String path) => Uri.parse('$baseUrl$path');

  Never _throwFromResponse(http.Response response) {
    String message = response.body;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map && decoded['error'] != null) {
        message = decoded['error'].toString();
      }
    } catch (_) {
      // response wasn't JSON; fall back to raw body
    }
    throw ApiException(message, statusCode: response.statusCode);
  }

  Future<void> registerPublicKey({required String address, required String publicKey}) async {
    final response = await http.post(
      _uri('/api/register'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'address': address, 'public_key': publicKey}),
    );
    if (response.statusCode != 200) _throwFromResponse(response);
  }

  Future<String> getPublicKey(String address) async {
    final response = await http.get(_uri('/api/public_key/$address'));
    if (response.statusCode != 200) _throwFromResponse(response);
    return jsonDecode(response.body)['public_key'] as String;
  }

  /// Uploads already-encrypted document bytes + wrapped key. Returns the
  /// new document's on-chain doc_id and IPFS CID.
  Future<Map<String, dynamic>> uploadDocument({
    required Uint8List ciphertext,
    required Uint8List wrappedKey,
    required String sender,
    required String receiver,
    required int viewLimit,
    String filename = 'document.enc',
  }) async {
    final request = http.MultipartRequest('POST', _uri('/api/upload'))
      ..fields['sender'] = sender
      ..fields['receiver'] = receiver
      ..fields['view_limit'] = viewLimit.toString()
      ..fields['wrapped_key'] = base64Encode(wrappedKey)
      ..files.add(http.MultipartFile.fromBytes('ciphertext', ciphertext, filename: filename));

    final streamed = await request.send();
    final response = await http.Response.fromStream(streamed);
    if (response.statusCode != 200) _throwFromResponse(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<List<SafeDoxDocument>> getInbox(String address) async {
    final response = await http.get(_uri('/api/inbox/$address'));
    if (response.statusCode != 200) _throwFromResponse(response);
    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final docs = decoded['documents'] as List<dynamic>;
    return docs.map((d) => SafeDoxDocument.fromJson(d as Map<String, dynamic>)).toList();
  }

  /// Consumes ONE view: calls the smart contract, fetches + verifies the
  /// file from IPFS, and returns ciphertext + wrapped key for on-device
  /// decryption. Only call this when the user is actually opening the
  /// document — it permanently decrements the view counter.
  Future<Map<String, dynamic>> accessDocument({
    required int docId,
    required String requester,
  }) async {
    final response = await http.post(
      _uri('/api/access'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'doc_id': docId, 'requester': requester}),
    );
    if (response.statusCode != 200) _throwFromResponse(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<void> revokeDocument({required int docId, required String requester}) async {
    final response = await http.post(
      _uri('/api/revoke'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'doc_id': docId, 'requester': requester}),
    );
    if (response.statusCode != 200) _throwFromResponse(response);
  }
}
