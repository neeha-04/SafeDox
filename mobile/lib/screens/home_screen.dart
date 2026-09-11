// home_screen.dart — shows the received-documents inbox and a button to
// send a new document.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/document_model.dart';
import '../providers/identity_provider.dart';
import '../services/api_service.dart';
import 'send_document_screen.dart';
import 'view_document_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<DocumentEntry> _documents = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadInbox();
  }

  Future<void> _loadInbox() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final identity = context.read<IdentityProvider>();
      final api = context.read<ApiService>();
      final docs = await api.getInbox(identity.address!);
      // newest first
      docs.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      setState(() {
        _documents = docs.map((d) => DocumentEntry(chainData: d)).toList();
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final identity = context.watch<IdentityProvider>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('SafeDox Inbox'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadInbox,
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadInbox,
        child: Column(
          children: [
            _IdentityBanner(address: identity.address ?? ''),
            Expanded(child: _buildBody()),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const SendDocumentScreen()),
          );
          _loadInbox();
        },
        icon: const Icon(Icons.upload_file),
        label: const Text('Send document'),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 48, color: Colors.grey),
              const SizedBox(height: 12),
              Text('Could not load inbox:\n$_error', textAlign: TextAlign.center),
              const SizedBox(height: 12),
              ElevatedButton(onPressed: _loadInbox, child: const Text('Retry')),
            ],
          ),
        ),
      );
    }
    if (_documents.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'No documents yet.\nAnything shared with your address will appear here.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey),
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: _documents.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final doc = _documents[index];
        return _DocumentTile(
          entry: doc,
          onTap: doc.status == DocumentStatus.active
              ? () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => ViewDocumentScreen(entry: doc)),
                  );
                  _loadInbox();
                }
              : null,
        );
      },
    );
  }
}

class _IdentityBanner extends StatelessWidget {
  final String address;
  const _IdentityBanner({required this.address});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          const Icon(Icons.badge_outlined, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Your SafeDox address: $address',
              style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _DocumentTile extends StatelessWidget {
  final DocumentEntry entry;
  final VoidCallback? onTap;

  const _DocumentTile({required this.entry, this.onTap});

  @override
  Widget build(BuildContext context) {
    final isActive = entry.status == DocumentStatus.active;
    final color = switch (entry.status) {
      DocumentStatus.active => Colors.green,
      DocumentStatus.exhausted => Colors.grey,
      DocumentStatus.revoked => Colors.redAccent,
    };

    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.15),
          child: Icon(
            isActive ? Icons.lock_open_outlined : Icons.lock_outline,
            color: color,
          ),
        ),
        title: Text('Document #${entry.docId}', style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(
          'From ${_shorten(entry.sender)}\n${entry.statusLabel}',
        ),
        isThreeLine: true,
        trailing: isActive ? const Icon(Icons.chevron_right) : null,
        onTap: onTap,
      ),
    );
  }

  String _shorten(String address) {
    if (address.length <= 10) return address;
    return '${address.substring(0, 6)}...${address.substring(address.length - 4)}';
  }
}
