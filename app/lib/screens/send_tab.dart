import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../config.dart';
import '../services/api.dart';
import '../services/crypto.dart';
import '../services/session.dart';
import '../ui/theme.dart';

import '../ui/widgets.dart';

class SendTab extends StatefulWidget {
  const SendTab({super.key, required this.onSent});
  final VoidCallback onSent;
  @override
  State<SendTab> createState() => _SendTabState();
}

class _SendTabState extends State<SendTab> {
  final to = TextEditingController();
  PlatformFile? file;
  int views = 1;
  int days = 7;
  bool allowDownload = false;
  bool busy = false;

  @override
  void dispose() {
    to.dispose();
    super.dispose();
  }

  Future<void> pick() async {
    try {
      final r = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: kAllowedExt, withData: true);
      if (r == null || r.files.isEmpty) return;
      final f = r.files.first;
      if (f.size > kMaxFileBytes) {
        if (mounted) toast(context, 'That file is too large. The limit is ${kMaxFileBytes ~/ (1024 * 1024)} MB.');
        return;
      }
      setState(() => file = f);
    } catch (e) {
      if (mounted) toast(context, 'Could not open the file picker: ${cleanError(e)}');
    }
  }

  String _size(int n) => n < 1024 * 1024 ? '${(n / 1024).ceil()} KB' : '${(n / (1024 * 1024)).toStringAsFixed(1)} MB';

  Future<void> send() async {
    final f = file;
    final name = to.text.trim().replaceFirst(RegExp(r'^@'), '');
    if (f == null) return toast(context, 'Choose a PDF or Word document first.');
    if (name.isEmpty) return toast(context, 'Enter the receiver\'s username.');
    if (name.toLowerCase() == Session.username.toLowerCase()) return toast(context, 'You can\'t send a document to yourself.');
    FocusScope.of(context).unfocus();

    setState(() => busy = true);
    final msg = ValueNotifier<String>('Looking up @$name…');
    showBusy(context, msg);
    var open = true;
    void close() {
      if (open && mounted) {
        open = false;
        Navigator.of(context, rootNavigator: true).pop();
      }
    }

    try {
      Uint8List? bytes = f.bytes;
      if (bytes == null && f.path != null) bytes = await File(f.path!).readAsBytes();
      if (bytes == null) throw Exception('Could not read that file.');

      final u = await Session.api.user(name);
      final receiver = u['address'] as String;
      if (receiver.toLowerCase() == Session.address.toLowerCase()) throw Exception('You can\'t send a document to yourself.');

      msg.value = 'Encrypting on your phone…';
      final enc = await compute(prepareUpload, {'bytes': bytes, 'pub': u['public_key']});

      msg.value = 'Uploading and recording on the blockchain…\nThis can take up to a minute.';
      final res = await Session.api.upload(
        cipher: enc['cipher'] as Uint8List,
        wrapped: enc['wrapped'] as Uint8List,
        sender: Session.address,
        receiver: receiver,
        views: allowDownload ? 1 : views,
        filename: f.name,
        allowDownload: allowDownload,
        expiresIn: allowDownload ? 7 * 86400 : days * 86400,
      );
      close();
      if (!mounted) return;
      final left = (res['view_limit'] ?? views) as int;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          icon: const Icon(Icons.verified_outlined, size: 44, color: kAccent),
          title: const Text('Document shared!'),
          content: Text('@$name can open it $left time${left == 1 ? '' : 's'}${allowDownload ? ' (as an offline download)' : ''}. '
              'It was encrypted on your phone — the server never saw its contents.'),
          actions: [FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(100, 44)), onPressed: () => Navigator.pop(c), child: const Text('Done'))],
        ),
      );
      if (mounted) {
        setState(() {
          file = null;
          to.clear();
          views = 1;
          allowDownload = false;
        });
        widget.onSent();
      }
    } catch (e) {
      close();
      if (mounted) toast(context, cleanError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final f = file;
    return ContentWidth(
        child: ListView(keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag, padding: const EdgeInsets.fromLTRB(16, 8, 16, 28), children: [
      Card(
        child: InkWell(
          onTap: busy ? null : pick,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(gradient: f == null ? kGrad : null, color: f == null ? null : kRaised, borderRadius: BorderRadius.circular(15)),
                child: Icon(f == null ? Icons.upload_file_outlined : Icons.description_outlined, size: 28, color: f == null ? Colors.white : kAccent),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(f == null ? 'Choose a document' : f.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15.5)),
                  const SizedBox(height: 3),
                  Text(f == null ? 'PDF or Word · up to ${kMaxFileBytes ~/ (1024 * 1024)} MB' : '${_size(f.size)} · tap to change', style: const TextStyle(color: kMuted, fontSize: 13)),
                ]),
              ),
              const Icon(Icons.chevron_right, color: kMuted),
            ]),
          ),
        ),
      ),
      const SizedBox(height: 14),
      TextField(
        controller: to,
        enabled: !busy,
        autocorrect: false,
        enableSuggestions: false,
        decoration: const InputDecoration(labelText: 'Send to (username)', prefixText: '@'),
      ),
      const SizedBox(height: 18),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Allow an offline download'),
        subtitle: const Text('The receiver spends 1 view to keep a copy inside the app for 7 days.'),
        value: allowDownload,
        onChanged: busy ? null : (v) => setState(() => allowDownload = v),
      ),
      const SizedBox(height: 6),
      Opacity(
        opacity: allowDownload ? 0.4 : 1,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('How many times can they open it?', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          SegmentedButton<int>(
            segments: [for (var i = 1; i <= 5; i++) ButtonSegment(value: i, label: Text('$i'))],
            selected: {allowDownload ? 1 : views},
            onSelectionChanged: (busy || allowDownload) ? null : (s) => setState(() => views = s.first),
          ),
          const SizedBox(height: 16),
          const Text('Access expires after', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          SegmentedButton<int>(
            segments: const [ButtonSegment(value: 1, label: Text('1 day')), ButtonSegment(value: 3, label: Text('3 days')), ButtonSegment(value: 7, label: Text('7 days'))],
            selected: {allowDownload ? 7 : days},
            onSelectionChanged: (busy || allowDownload) ? null : (s) => setState(() => days = s.first),
          ),
        ]),
      ),
      const SizedBox(height: 24),
      FilledButton.icon(
        onPressed: busy ? null : send,
        icon: const Icon(Icons.lock_outline),
        label: const Text('Encrypt & share'),
      ),
      const SizedBox(height: 10),
      const Text('The document is encrypted on this phone. Only the receiver\'s key can unlock it, and the view limit is enforced on the blockchain.',
          textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: kMuted, height: 1.4)),
    ]));
  }
}
