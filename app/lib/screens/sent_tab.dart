import 'dart:async';
import 'package:flutter/material.dart';
import '../services/api.dart';
import '../services/session.dart';
import '../ui/widgets.dart';

class SentTab extends StatefulWidget {
  const SentTab({super.key, required this.selected, required this.index});
  final ValueNotifier<int> selected;
  final int index;
  @override
  State<SentTab> createState() => _SentTabState();
}

class _SentTabState extends State<SentTab> {
  List<Map<String, dynamic>> docs = [];
  bool loading = true;
  String? err;
  int lastLoad = 0;
  Timer? tick;

  @override
  void initState() {
    super.initState();
    widget.selected.addListener(_onSelect);
    tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && widget.selected.value == widget.index) setState(() {});
    });
  }

  @override
  void dispose() {
    widget.selected.removeListener(_onSelect);
    tick?.cancel();
    super.dispose();
  }

  void _onSelect() {
    if (widget.selected.value == widget.index && (lastLoad == 0 || nowSec() - lastLoad > 10)) load();
  }

  Future<void> load() async {
    try {
      final raw = await Session.api.sent(Session.address);
      final d = raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      d.sort((a, b) => ((b['timestamp'] ?? 0) as int).compareTo((a['timestamp'] ?? 0) as int));
      lastLoad = nowSec();
      if (mounted) setState(() {
        docs = d;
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

  String statusOf(Map<String, dynamic> d) {
    if (d['erased'] == true) return 'File erased';
    if (d['revoked'] == true) return 'Revoked';
    final dl = d['expires_at'] as int?;
    if (dl != null && nowSec() > dl) return 'Expired';
    final left = (d['views_remaining'] ?? 0) as int;
    if (left <= 0) return 'All views used';
    return '$left of ${d['view_limit']} view${d['view_limit'] == 1 ? '' : 's'} left';
  }

  bool active(Map<String, dynamic> d) {
    final dl = d['expires_at'] as int?;
    return d['erased'] != true && d['revoked'] != true && ((d['views_remaining'] ?? 0) as int) > 0 && (dl == null || nowSec() <= dl);
  }

  Future<void> revoke(Map<String, dynamic> d) async {
    final ok = await confirm(context,
        title: 'Revoke access?',
        body: '@${d['receiver_username'] ?? 'the receiver'} will no longer be able to open this document. This is recorded on the blockchain and cannot be undone.',
        yes: 'Revoke',
        danger: true);
    if (!ok || !mounted) return;
    showBusyText(context, 'Revoking on the blockchain…\nThis can take up to a minute.');
    try {
      await Session.api.revoke(d['doc_id'] as int, Session.address);
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        toast(context, 'Access revoked.');
      }
      load();
    } catch (e) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        toast(context, cleanError(e));
      }
    }
  }

  Future<void> erase(Map<String, dynamic> d) async {
    final ok = await confirm(context,
        title: 'Erase the file?',
        body: 'The encrypted file is removed from IPFS so nobody can fetch it again. The on-chain record (the audit trail) stays.',
        yes: 'Erase',
        danger: true);
    if (!ok || !mounted) return;
    showBusyText(context, 'Erasing the file…');
    try {
      await Session.api.erase(d['doc_id'] as int, Session.address);
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        toast(context, 'File erased.');
      }
      load();
    } catch (e) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        toast(context, cleanError(e));
      }
    }
  }

  @override
  Widget build(BuildContext c) {
    if (loading) return const SkeletonList();
    if (err != null) {
      return ErrorState(err!, () {
        setState(() => loading = true);
        load();
      });
    }
    return ContentWidth(
      child: RefreshIndicator(
        onRefresh: load,
        child: docs.isEmpty
            ? ListView(children: const [
                SizedBox(
                  height: 400,
                  child: EmptyState(Icons.outbox_outlined, 'Documents you share are listed here, with live view counts. You can revoke access at any time.', title: 'Nothing sent yet'),
                ),
              ])
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
                itemCount: docs.length + 1,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (_, i) {
                  if (i == 0) {
                    final open = docs.where(active).length;
                    return FadeSlideIn(
                      child: SummaryRow([
                        Stat('$open', 'Still open', Icons.lock_open_outlined, Tone.ok),
                        Stat('${docs.length - open}', 'Closed', Icons.lock_outline, Tone.neutral),
                        Stat('${docs.length}', 'Total sent', Icons.send_outlined),
                      ]),
                    );
                  }
                  final d = docs[i - 1];
                  final isActive = active(d);
                  final dl = isActive ? deadlineLabel(d['expires_at'] as int?) : null;
                  final left = ((d['views_remaining'] ?? 0) as num).toInt();
                  final total = ((d['view_limit'] ?? left) as num).toInt();
                  final status = statusOf(d);
                  final tone = isActive ? Tone.accent : ((d['revoked'] == true || d['erased'] == true) ? Tone.danger : Tone.neutral);
                  return FadeSlideIn(
                    key: ValueKey('out_${d['doc_id']}'),
                    index: i,
                    child: DocCard(
                    filename: (d['filename'] ?? 'Document').toString(),
                    line: 'to ${d['receiver_username'] != null ? '@${d['receiver_username']}' : 'unknown'}',
                    chips: [
                      StatusChip(status, tone: tone, icon: isActive ? Icons.visibility_outlined : Icons.block_outlined),
                      if (dl != null) StatusChip(dl, tone: Tone.warn, icon: Icons.timer_outlined),
                    ],
                    footer: (isActive && total > 1) ? ViewDots(total: total, left: left) : null,
                    dim: !isActive,
                    accent: toneColor(tone),
                    trailing: PopupMenuButton<String>(
                      tooltip: 'Actions',
                      icon: const Icon(Icons.more_vert),
                      onSelected: (v) => v == 'revoke' ? revoke(d) : erase(d),
                      itemBuilder: (_) => [
                        PopupMenuItem(value: 'revoke', enabled: d['revoked'] != true && left > 0, child: const Text('Revoke access')),
                        PopupMenuItem(value: 'erase', enabled: d['erased'] != true, child: const Text('Erase file')),
                      ],
                    ),
                  ));
                },
              ),
      ),
    );
  }
}
