import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../services/api.dart';
import '../services/crypto.dart';
import '../services/session.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'viewer_screen.dart';

class InboxTab extends StatefulWidget {
  const InboxTab({super.key, required this.selected, required this.index, required this.onSaved});
  final ValueNotifier<int> selected;
  final int index;
  final VoidCallback onSaved;
  @override
  State<InboxTab> createState() => _InboxTabState();
}

class _InboxTabState extends State<InboxTab> {
  List<Map<String, dynamic>> docs = [];
  Set<int> saved = {};
  bool loading = true, opening = false;
  String? err;
  String query = '';
  Timer? tick;
  int lastLoad = 0;

  @override
  void initState() {
    super.initState();
    widget.selected.addListener(_onSelect);
    load();
    tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    widget.selected.removeListener(_onSelect);
    tick?.cancel();
    super.dispose();
  }

  void _onSelect() {
    if (widget.selected.value == widget.index && nowSec() - lastLoad > 15) load();
  }

  Future<void> load() async {
    try {
      final raw = await Session.api.inbox(Session.address);
      final d = raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      d.sort((a, b) => ((b['timestamp'] ?? 0) as int).compareTo((a['timestamp'] ?? 0) as int));
      final s = (await Offline.list()).map((m) => m['doc_id'] as int).toSet();
      lastLoad = nowSec();
      if (mounted) setState(() {
        docs = d;
        saved = s;
        err = null;
        loading = false;
      });
    } catch (e) {
      if (mounted) setState(() {
        err = cleanError(e);
        loading = false;
      });
    }
  }

  /// Reason the document can't be opened, or null if it can.
  String? blocked(Map<String, dynamic> d) {
    final dl = d['expires_at'] as int?;
    if (d['erased'] == true) return 'Erased by sender';
    if (d['revoked'] == true) return 'Revoked by sender';
    if (d['key_ok'] == false) return 'Locked to an older key';
    if (dl != null && nowSec() > dl) return 'Expired';
    if (((d['views_remaining'] ?? 0) as int) <= 0) return 'No views left';
    return null;
  }

  Future<void> open(Map<String, dynamic> d) async {
    if (opening) return;
    final id = d['doc_id'] as int;
    if (saved.contains(id)) {
      toast(context, 'Already in Downloads — open it there, no views needed.');
      return;
    }
    final why = blocked(d);
    if (why != null) {
      toast(context, why == 'Locked to an older key'
          ? 'This document was locked to an earlier key of your account, so it can\'t be opened on this phone.'
          : why);
      return;
    }
    final canSave = d['allow_download'] == true;
    final choice = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text((d['filename'] ?? 'Document').toString()),
        content: Text(canSave
            ? 'The sender allowed download. Download to app uses 1 view to save it inside SafeDox, then you can read it offline until it expires — no more views are used.'
            : 'Opening uses 1 of your ${d['views_remaining']} remaining views. The sender disabled downloads.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(120, 44)),
            onPressed: () => Navigator.pop(c, canSave ? 'save' : 'view'),
            child: Text(canSave ? 'Download to app' : 'Use 1 view'),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;

    opening = true;
    final msg = ValueNotifier<String>('Recording your view on the blockchain…\nThis can take up to a minute.');
    showBusy(context, msg);
    var dialogOpen = true;
    void closeDialog() {
      if (dialogOpen && mounted) {
        dialogOpen = false;
        Navigator.of(context, rootNavigator: true).pop();
      }
    }

    try {
      final r = await Session.api.access(id, Session.address);
      msg.value = 'Decrypting on your phone…';
      Uint8List bytes;
      try {
        bytes = await compute(openDocument, {'wrapped': r['wrapped_key_b64'], 'cipher': r['ciphertext_b64'], 'jwk': Session.jwk});
      } catch (e) {
        closeDialog();
        if (mounted) toast(context, 'The view was recorded, but the file could not be opened: ${cleanError(e)}');
        load();
        return;
      }
      final name = (r['filename'] ?? d['filename'] ?? 'document').toString();
      final from = d['sender_username'] != null ? '@${d['sender_username']}' : 'unknown';
      if (choice == 'save') {
        final dl = (d['expires_at'] as int?) ?? nowSec() + 7 * 86400;
        await Offline.save({
          'doc_id': id,
          'filename': name,
          'from': from,
          'deadline': dl,
          'saved_at': DateTime.now().millisecondsSinceEpoch,
          'wrapped': r['wrapped_key_b64'],
          'cipher': r['ciphertext_b64'],
        });
        saved.add(id);
      }
      closeDialog();
      if (!mounted) return;
      final left = (r['views_remaining'] ?? 0) as int;
      toast(
          context,
          choice == 'save'
              ? 'Saved to Downloads — available offline. No more views will be used.'
              : left > 0
                  ? '1 view used — $left left'
                  : 'Last view used — this document is now closed.');
      widget.onSaved();
      await Navigator.push(context, MaterialPageRoute(builder: (_) => ViewerScreen(bytes: bytes, name: name)));
      load();
    } catch (e) {
      closeDialog();
      if (mounted) toast(context, cleanError(e));
    } finally {
      opening = false;
    }
  }

  Future<void> deleteDoc(Map<String, dynamic> d) async {
    final ok = await confirm(context,
        title: 'Delete from your inbox?',
        body: 'It will be removed from your inbox. The sender and the on-chain record are not affected.',
        yes: 'Delete',
        danger: true);
    if (!ok) return;
    try {
      await Session.api.deleteFromInbox(d['doc_id'] as int, Session.address);
      if (mounted) toast(context, 'Removed from your inbox');
      load();
    } catch (e) {
      if (mounted) toast(context, cleanError(e));
    }
  }

  Tone _toneFor(String why) => (why == 'Erased by sender' || why == 'Revoked by sender') ? Tone.danger : Tone.warn;

  @override
  Widget build(BuildContext c) {
    if (loading) return const SkeletonList();
    if (err != null) {
      return ErrorState(err!, () {
        setState(() => loading = true);
        load();
      });
    }
    final q = query.trim().toLowerCase();
    final shown = q.isEmpty
        ? docs
        : docs.where((d) => '${d['filename']} ${d['sender_username']}'.toLowerCase().contains(q)).toList();
    return ContentWidth(
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 4),
          child: TextField(
            onChanged: (v) => setState(() => query = v),
            decoration: const InputDecoration(hintText: 'Search by file or sender', prefixIcon: Icon(Icons.search), isDense: true),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: load,
            child: shown.isEmpty
                ? ListView(children: [
                    SizedBox(
                      height: 360,
                      child: EmptyState(
                        docs.isEmpty ? Icons.inbox_outlined : Icons.search_off,
                        docs.isEmpty ? 'When someone shares a document with you it will appear here.' : 'Try a different name.',
                        title: docs.isEmpty ? 'Nothing here yet' : 'No matches',
                      ),
                    ),
                  ])
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
                    itemCount: shown.length + 1,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, i) {
                      if (i == 0) {
                        final ready = docs.where((d) => blocked(d) == null && !saved.contains(d['doc_id'])).length;
                        return FadeSlideIn(
                          child: SummaryRow([
                            Stat('$ready', 'Ready to open', Icons.lock_open_outlined, Tone.ok),
                            Stat('${docs.length}', 'In your inbox', Icons.inbox_outlined),
                            Stat('${saved.length}', 'Offline', Icons.offline_pin_outlined, Tone.neutral),
                          ]),
                        );
                      }
                      final d = shown[i - 1];
                      final why = blocked(d);
                      final isSaved = saved.contains(d['doc_id']);
                      final views = ((d['views_remaining'] ?? 0) as num).toInt();
                      final total = ((d['view_limit'] ?? views) as num).toInt();
                      final dl = why == null && !isSaved ? deadlineLabel(d['expires_at'] as int?) : null;
                      final dim = why != null && !isSaved;
                      final chips = <Widget>[
                        if (isSaved)
                          const StatusChip('Saved offline', tone: Tone.ok, icon: Icons.offline_pin_outlined)
                        else if (why != null)
                          StatusChip(why, tone: _toneFor(why), icon: Icons.block_outlined)
                        else
                          StatusChip('$views view${views == 1 ? '' : 's'} left', tone: Tone.accent, icon: Icons.visibility_outlined),
                        if (dl != null) StatusChip(dl, tone: Tone.warn, icon: Icons.timer_outlined),
                      ];
                      return FadeSlideIn(
                        key: ValueKey('in_${d['doc_id']}'),
                        index: i,
                        child: DocCard(
                          filename: (d['filename'] ?? 'Document').toString(),
                          line: 'from ${d['sender_username'] != null ? '@${d['sender_username']}' : 'unknown'}',
                          chips: chips,
                          footer: (!dim && !isSaved && total > 1) ? ViewDots(total: total, left: views) : null,
                          dim: dim,
                          accent: isSaved ? kOk : (why != null ? toneColor(_toneFor(why)) : kAccent),
                          onTap: () => open(d),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline),
                            tooltip: 'Delete from inbox',
                            visualDensity: VisualDensity.compact,
                            onPressed: () => deleteDoc(d),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ]),
    );
  }
}
