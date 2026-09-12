import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as pkg_crypto;
import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/crypto_service.dart';
import '../services/key_management_service.dart';

/// Module 5 (Retrieval & Verification) + Module 6 (Decryption), combined
/// into one screen per Algorithm 3, Steps 5-9.
class DocumentViewerScreen extends StatefulWidget {
  final int documentId;
  const DocumentViewerScreen({super.key, required this.documentId});

  @override
  State<DocumentViewerScreen> createState() => _DocumentViewerScreenState();
}

class _DocumentViewerScreenState extends State<DocumentViewerScreen> {
  final _api = ApiService();
  final _keys = KeyManagementService();

  bool _loading = true;
  String? _error;
  Uint8List? _plaintext;

  @override
  void initState() {
    super.initState();
    _loadAndDecrypt();
  }

  Future<void> _loadAndDecrypt() async {
    try {
      // Step 4: on-chain accessDocument() check-and-decrement (server-relayed
      // in this build — see blockchain_service.py's simplification note).
      // Step 5: fetch encrypted payload from IPFS.
      final keys = await _keys.initialiseKeys();

      final result = await _api.accessDocument(
        docId: widget.documentId,
        requester: keys.$1,
      );

      final ciphertext = base64.decode(result['ciphertext_b64']);
      final wrappedKey = base64.decode(result['wrapped_key_b64']);

      // Step 6: recompute SHA-256 of the payload and compare against what
      // the backend independently computed server-side (equation iii).
      // In a fully trustless deployment this comparison should be done
      // against the CID stored on-chain directly from the raw IPFS bytes;
      // here we trust the backend's reported hash as a first integrity gate
      // and rely on Fernet's HMAC check (inside decryptDocument) as the
      // cryptographically authoritative tamper check.
      final recombined = _recombinePayloadForHashCheck(ciphertext, wrappedKey);
      final localHash = pkg_crypto.sha256.convert(recombined).toString();
      if (localHash != result['sha256_of_payload']) {
        throw StateError('Integrity check failed: payload hash mismatch. '
            'The file may have been tampered with in transit.');
      }

      // Step 7: load private key from secure storage (on-device only).
      final privateKey = await _keys.loadPrivateKeyForDecryption();

      final aesKey = await CryptoService.unwrapAesKey(
        wrappedKey,
  '     0x${privateKey.toRadixString(16).padLeft(64, '0')}',
      );

      final plaintext = CryptoService.decryptDocument(
        ciphertext,
        aesKey,
      );
      setState(() {
        _plaintext = plaintext;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Uint8List _recombinePayloadForHashCheck(Uint8List ciphertext, Uint8List wrappedKey) {
    // Mirrors backend/encryption.py's pack_payload(): 4-byte big-endian
    // length of wrapped_key, then wrapped_key, then ciphertext.
    final keyLen = wrappedKey.length;
    final lenBytes = Uint8List(4)
      ..[0] = (keyLen >> 24) & 0xFF
      ..[1] = (keyLen >> 16) & 0xFF
      ..[2] = (keyLen >> 8) & 0xFF
      ..[3] = keyLen & 0xFF;
    return Uint8List.fromList([...lenBytes, ...wrappedKey, ...ciphertext]);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Document #${widget.documentId}')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(_error!, style: const TextStyle(color: Colors.red)),
                )
              : Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Decrypted successfully. Plaintext is held only '
                          'in memory for this screen — nothing is written to disk.'),
                      const SizedBox(height: 16),
                      Text('Size: ${_plaintext?.length ?? 0} bytes'),
                      // Plug in a PDF/image viewer widget here (e.g. the
                      // `printing`/`pdfx` or `photo_view` packages) fed with
                      // `_plaintext`, depending on the document's mime type.
                    ],
                  ),
                ),
    );
  }
}
