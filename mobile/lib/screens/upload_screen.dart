import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/api_service.dart';
import '../services/session.dart';
import 'received_documents_screen.dart';

class UploadScreen extends StatefulWidget {
  const UploadScreen({super.key});

  @override
  State<UploadScreen> createState() => _UploadScreenState();
}

class _UploadScreenState extends State<UploadScreen> {
  final _api = ApiService();
  final _receiverController = TextEditingController();
  final _viewLimitController = TextEditingController(text: '3');

  PlatformFile? _pickedFile;
  bool _sending = false;
  String? _resultMessage;

  Future<void> _pickFile() async {
    final result = await FilePicker.platform.pickFiles(withData: true);
    if (result != null && result.files.isNotEmpty) {
      setState(() => _pickedFile = result.files.first);
    }
  }

  Future<void> _send() async {
    final session = context.read<Session>();
    if (_pickedFile == null || _pickedFile!.bytes == null) {
      setState(() => _resultMessage = 'Pick a file first.');
      return;
    }
    if (_receiverController.text.trim().isEmpty) {
      setState(() => _resultMessage = "Enter the receiver's Ethereum address.");
      return;
    }

    setState(() {
      _sending = true;
      _resultMessage = null;
    });

    try {
      final result = await _api.shareDocument(
        fileBytes: _pickedFile!.bytes!,
        fileName: _pickedFile!.name,
        senderAddress: session.ethereumAddress!,
        receiverAddress: _receiverController.text.trim(),
        viewLimit: int.tryParse(_viewLimitController.text.trim()) ?? 1,
      );
      setState(() {
        _resultMessage = 'Sent! documentId=${result['documentId']}  '
            'tx=${result['transactionHash']}';
        _pickedFile = null;
      });
    } catch (e) {
      setState(() => _resultMessage = 'Error: $e');
    } finally {
      setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Send a Document'),
        actions: [
          IconButton(
            icon: const Icon(Icons.inbox),
            tooltip: 'Received documents',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ReceivedDocumentsScreen()),
            ),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text('Your address:\n${session.ethereumAddress}',
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _pickFile,
              icon: const Icon(Icons.attach_file),
              label: Text(_pickedFile?.name ?? 'Choose document'),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _receiverController,
              decoration: const InputDecoration(
                labelText: "Receiver's Ethereum address",
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _viewLimitController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'View limit (max number of opens)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 24),
            _sending
                ? const Center(child: CircularProgressIndicator())
                : FilledButton.icon(
                    onPressed: _send,
                    icon: const Icon(Icons.send),
                    label: const Text('Send Securely'),
                  ),
            if (_resultMessage != null) ...[
              const SizedBox(height: 16),
              Text(_resultMessage!),
            ],
          ],
        ),
      ),
    );
  }
}
