// view_document_screen.dart — Phase 3 + 1 receiver-side flow:
//   1. call /api/access (smart contract decrements the view counter here —
//      this is irreversible the moment the user reaches this screen and
//      confirms, matching the "opens only N times" guarantee)
//   2. backend has already verified the downloaded bytes' CID against the
//      on-chain CID (tamper check) before returning them
//   3. unwrap the AES key with our private key, decrypt the document
//   4. display it — nothing decrypted ever touches disk

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/document_model.dart';
import '../providers/identity_provider.dart';
import '../services/api_service.dart';
import '../services/crypto_service.dart';

class ViewDocumentScreen extends StatefulWidget {
  final DocumentEntry entry;
  const ViewDocumentScreen({super.key, required this.entry});

  @override
  State<ViewDocumentScreen> createState() => _ViewDocumentScreenState();
}

enum _ViewStage { confirming, loading, decrypted, error }

class _ViewDocumentScreenState extends State<ViewDocumentScreen> {
  _ViewStage _stage = _ViewStage.confirming;
  String? _errorMessage;
  Uint8List? _decryptedBytes;
  String? _filename;
  int? _viewsRemaining;

  Future<void> _confirmAndOpen() async {
    setState(() => _stage = _ViewStage.loading);

    final identity = context.read<IdentityProvider>();
    final api = context.read<ApiService>();

    try {
      // This call decrements the on-chain view counter. There is no undo.
      final result = await api.accessDocument(
        docId: widget.entry.docId,
        requester: identity.address!,
      );

      final ciphertext = base64Decode(result['ciphertext_b64'] as String);
      final wrappedKey = base64Decode(result['wrapped_key_b64'] as String);

      final aesKey = await CryptoService.unwrapAesKey(wrappedKey, identity.privateKeyHex!);
      final plaintext = CryptoService.decryptDocument(ciphertext, aesKey);

      setState(() {
        _decryptedBytes = plaintext;
        _filename = result['filename'] as String?;
        _viewsRemaining = result['views_remaining'] as int?;
        _stage = _ViewStage.decrypted;
      });
    } catch (e) {
      setState(() {
        _errorMessage = e.toString();
        _stage = _ViewStage.error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Document #${widget.entry.docId}')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    switch (_stage) {
      case _ViewStage.confirming:
        return _ConfirmView(entry: widget.entry, onConfirm: _confirmAndOpen);
      case _ViewStage.loading:
        return const Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('Verifying access, downloading & decrypting...'),
            ],
          ),
        );
      case _ViewStage.decrypted:
        return _DecryptedView(
          bytes: _decryptedBytes!,
          filename: _filename ?? 'document',
          viewsRemaining: _viewsRemaining,
        );
      case _ViewStage.error:
        return _ErrorView(message: _errorMessage!);
    }
  }
}

class _ConfirmView extends StatelessWidget {
  final DocumentEntry entry;
  final VoidCallback onConfirm;
  const _ConfirmView({required this.entry, required this.onConfirm});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.visibility_outlined, size: 56, color: Colors.orange),
          const SizedBox(height: 16),
          Text(
            'This document has ${entry.viewsRemaining} of ${entry.viewLimit} views left.',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          const Text(
            'Opening it now will use one view, permanently and irreversibly, '
            'as enforced by the smart contract.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey),
          ),
          const SizedBox(height: 28),
          FilledButton.icon(
            onPressed: onConfirm,
            icon: const Icon(Icons.lock_open),
            label: const Text('Use 1 view & open document'),
          ),
        ],
      ),
    );
  }
}

class _DecryptedView extends StatelessWidget {
  final Uint8List bytes;
  final String filename;
  final int? viewsRemaining;
  const _DecryptedView({required this.bytes, required this.filename, this.viewsRemaining});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          color: Colors.green.withValues(alpha: 0.08),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                const Icon(Icons.verified_outlined, color: Colors.green),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Integrity verified — CID matched on-chain record. '
                    '${viewsRemaining != null ? "$viewsRemaining views remaining." : ""}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(filename, style: Theme.of(context).textTheme.titleMedium),
        Text('${(bytes.length / 1024).toStringAsFixed(1)} KB decrypted',
            style: const TextStyle(color: Colors.grey, fontSize: 12)),
        const SizedBox(height: 16),
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              border: Border.all(color: Colors.grey.shade300),
              borderRadius: BorderRadius.circular(8),
            ),
            padding: const EdgeInsets.all(16),
            child: const Center(
              child: Text(
                'Preview rendering depends on file type (PDF/image viewer '
                'plugin can be wired in here). The decrypted bytes are held '
                'only in memory for this screen and are never written to disk.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ErrorView extends StatelessWidget {
  final String message;
  const _ErrorView({required this.message});

  @override
  Widget build(BuildContext context) {
    final isTamperAlert = message.contains('TAMPER DETECTED');
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            isTamperAlert ? Icons.gpp_bad_outlined : Icons.error_outline,
            size: 56,
            color: Colors.redAccent,
          ),
          const SizedBox(height: 16),
          Text(
            isTamperAlert ? 'Tamper detected — access blocked' : 'Could not open document',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey)),
          ),
        ],
      ),
    );
  }
}
