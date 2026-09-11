import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/document_entry.dart';
import '../services/api_service.dart';
import '../services/session.dart';
import 'document_viewer_screen.dart';

class ReceivedDocumentsScreen extends StatefulWidget {
  const ReceivedDocumentsScreen({super.key});

  @override
  State<ReceivedDocumentsScreen> createState() => _ReceivedDocumentsScreenState();
}

class _ReceivedDocumentsScreenState extends State<ReceivedDocumentsScreen> {
  final _api = ApiService();
  late Future<List<DocumentEntry>> _future;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  void _refresh() {
    final address = context.read<Session>().ethereumAddress!;
    setState(() => _future = _api.listReceivedDocuments(address));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Received Documents'),
        actions: [IconButton(icon: const Icon(Icons.refresh), onPressed: _refresh)],
      ),
      body: FutureBuilder<List<DocumentEntry>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Text('Error: ${snapshot.error}'));
          }
          final docs = snapshot.data ?? [];
          if (docs.isEmpty) {
            return const Center(child: Text('No documents shared with you yet.'));
          }
          return ListView.builder(
            itemCount: docs.length,
            itemBuilder: (context, i) {
              final doc = docs[i];
              return ListTile(
                leading: Icon(
                  doc.isAccessible ? Icons.description : Icons.block,
                  color: doc.isAccessible ? null : Colors.red,
                ),
                title: Text('Document #${doc.documentId}'),
                subtitle: Text(
                  'From: ${doc.senderAddress}\n'
                  'Views left: ${doc.viewsRemaining}/${doc.viewsPermitted}'
                  '${doc.isRevoked ? "  •  REVOKED" : ""}',
                ),
                isThreeLine: true,
                enabled: doc.isAccessible,
                onTap: doc.isAccessible
                    ? () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => DocumentViewerScreen(documentId: doc.documentId),
                          ),
                        )
                    : null,
              );
            },
          );
        },
      ),
    );
  }
}
