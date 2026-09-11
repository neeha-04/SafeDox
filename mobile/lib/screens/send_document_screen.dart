// send_document_screen.dart — Phase 1 + 2 + 3 sender-side flow, all on-device:
//   1. pick a file
//   2. look up receiver's public key from the backend
//   3. generate AES key, encrypt file, wrap AES key with receiver's public key
//   4. upload ciphertext + wrapped key (Flask -> IPFS -> smart contract)
//
// Plaintext and the raw AES key never leave this screen's memory.

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/identity_provider.dart';
import '../services/api_service.dart';
import '../services/crypto_service.dart';

class SendDocumentScreen extends StatefulWidget {
  const SendDocumentScreen({super.key});

  @override
  State<SendDocumentScreen> createState() => _SendDocumentScreenState();
}

enum _SendStage { idle, pickingKey, encrypting, uploading, done, error }

class _SendDocumentScreenState extends State<SendDocumentScreen> {
  final _receiverController = TextEditingController();
  int _viewLimit = 3;
  PlatformFile? _pickedFile;
  Uint8List? _pickedBytes;

  _SendStage _stage = _SendStage.idle;
  String? _errorMessage;
  Map<String, dynamic>? _result;

  Future<void> _pickFile() async {
    final result = await FilePicker.platform.pickFiles(withData: true);
    if (result == null || result.files.isEmpty) return;
    setState(() {
      _pickedFile = result.files.first;
      _pickedBytes = result.files.first.bytes;
    });
  }

  Future<void> _sendDocument() async {
    final receiverAddress = _receiverController.text.trim();
    if (receiverAddress.isEmpty || !receiverAddress.startsWith('0x')) {
      _showSnack('Enter a valid receiver address (starts with 0x).');
      return;
    }
    if (_pickedBytes == null) {
      _showSnack('Pick a document first.');
      return;
    }

    final identity = context.read<IdentityProvider>();
    final api = context.read<ApiService>();

    setState(() {
      _stage = _SendStage.pickingKey;
      _errorMessage = null;
    });

    try {
      // Step 1: look up receiver's ECC public key
      final receiverPublicKey = await api.getPublicKey(receiverAddress);

      // Step 2: generate a fresh AES-256 session key for THIS document
      setState(() => _stage = _SendStage.encrypting);
      final aesKey = CryptoService.generateAesKey();

      // Step 3: wrap the AES key with the receiver's public key (ECIES)
      final wrappedKey = await CryptoService.wrapAesKey(aesKey, receiverPublicKey);

      // Step 4: encrypt the document itself — only ciphertext leaves the device
      final ciphertext = CryptoService.encryptDocument(_pickedBytes!, aesKey);

      // Step 5: upload ciphertext + wrapped key (backend relays to IPFS + chain)
      setState(() => _stage = _SendStage.uploading);
      final result = await api.uploadDocument(
        ciphertext: ciphertext,
        wrappedKey: wrappedKey,
        sender: identity.address!,
        receiver: receiverAddress,
        viewLimit: _viewLimit,
        filename: _pickedFile!.name,
      );

      setState(() {
        _result = result;
        _stage = _SendStage.done;
      });
    } catch (e) {
      setState(() {
        _errorMessage = e.toString();
        _stage = _SendStage.error;
      });
    }
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final busy = _stage != _SendStage.idle && _stage != _SendStage.done && _stage != _SendStage.error;

    return Scaffold(
      appBar: AppBar(title: const Text('Send a document')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OutlinedButton.icon(
              onPressed: busy ? null : _pickFile,
              icon: const Icon(Icons.attach_file),
              label: Text(_pickedFile?.name ?? 'Choose a document'),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _receiverController,
              enabled: !busy,
              decoration: const InputDecoration(
                labelText: "Receiver's SafeDox address",
                hintText: '0x...',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 20),
            Text('Maximum views: $_viewLimit', style: Theme.of(context).textTheme.titleMedium),
            Slider(
              value: _viewLimit.toDouble(),
              min: 1,
              max: 10,
              divisions: 9,
              label: '$_viewLimit',
              onChanged: busy ? null : (v) => setState(() => _viewLimit = v.round()),
            ),
            const Text(
              'After this many opens, the document is permanently and automatically '
              'blocked by the smart contract — no one, including SafeDox, can override it.',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 24),
            if (busy) _ProgressCard(stage: _stage),
            if (_stage == _SendStage.error) _ErrorCard(message: _errorMessage!),
            if (_stage == _SendStage.done) _SuccessCard(result: _result!),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: busy ? null : _sendDocument,
              icon: const Icon(Icons.send),
              label: const Text('Encrypt & send'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  final _SendStage stage;
  const _ProgressCard({required this.stage});

  String get _label => switch (stage) {
        _SendStage.pickingKey => 'Looking up receiver\'s public key...',
        _SendStage.encrypting => 'Encrypting document on this device...',
        _SendStage.uploading => 'Uploading to IPFS & recording on-chain...',
        _ => '',
      };

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
            const SizedBox(width: 16),
            Expanded(child: Text(_label)),
          ],
        ),
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  final String message;
  const _ErrorCard({required this.message});

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.red.withValues(alpha: 0.08),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.error_outline, color: Colors.redAccent),
            const SizedBox(width: 12),
            Expanded(child: Text(message, style: const TextStyle(color: Colors.redAccent))),
          ],
        ),
      ),
    );
  }
}

class _SuccessCard extends StatelessWidget {
  final Map<String, dynamic> result;
  const _SuccessCard({required this.result});

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.green.withValues(alpha: 0.08),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.check_circle_outline, color: Colors.green),
                SizedBox(width: 8),
                Text('Document shared securely', style: TextStyle(fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 8),
            Text('Doc ID: ${result['doc_id']}'),
            Text('IPFS CID: ${result['cid']}', style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
          ],
        ),
      ),
    );
  }
}
