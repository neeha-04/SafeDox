import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../services/api.dart';
import '../services/crypto.dart';
import '../services/session.dart';
import '../ui/widgets.dart';
import 'viewer_screen.dart';

class DownloadsTab extends StatefulWidget {
  const DownloadsTab({super.key, required this.selected, required this.index});
  final ValueNotifier<int> selected;
  final int index;
  @override
  State<DownloadsTab> createState() => _DownloadsTabState();
}

class _DownloadsTabState extends State<DownloadsTab> {
  List<Map<String, dynamic>> items = [];
  bool loaded = false;
  Timer? tick;

  @override
  void initState() {
    super.initState();
    widget.selected.addListener(_onSelect);
    load();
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

  void _onSelect() => load(); // local files only — cheap, so always refresh

  Future<void> load() async {
    final l = await Offline.list();
    if (mounted) setState(() {
      items = l;
      loaded = true;
    });
  }

  Future<void> openCopy(Map<String, dynamic> m) async {
    showBusyText(context, 'Decrypting…');
    try {
      final bytes = await compute(openDocument, {'wrapped': m['wrapped'], 'cipher': m['cipher'], 'jwk': Session.jwk});
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      await Navigator.push(context, MaterialPageRoute(builder: (_) => ViewerScreen(bytes: bytes, name: m['filename'] as String)));
    } catch (e) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        toast(context, cleanError(e));
      }
    }
  }

  @override
  Widget build(BuildContext c) {
    if (!loaded) return const SkeletonList(count: 3);
    if (items.isEmpty) {
      return const EmptyState(Icons.download_outlined, 'Choose “Download to app” on a document and it will appear here, readable offline without using more views.',
          title: 'No offline copies');
    }
    return ContentWidth(
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 20),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (_, i) {
          final m = items[i];
          final dl = deadlineLabel(m['deadline'] as int?);
          return FadeSlideIn(
            key: ValueKey('dl_${m['doc_id']}'),
            index: i,
            child: DocCard(
            filename: m['filename'] as String,
            line: 'from ${m['from']}',
            chips: [
              const StatusChip('Offline · no views used', tone: Tone.ok, icon: Icons.offline_pin_outlined),
              if (dl != null) StatusChip(dl, tone: Tone.warn, icon: Icons.timer_outlined),
            ],
            accent: toneColor(Tone.ok),
            onTap: () => openCopy(m),
            trailing: IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Delete',
              onPressed: () async {
                final ok = await confirm(c,
                    title: 'Delete this offline copy?',
                    body: 'You will not be able to open it again, and the view it used is not returned.',
                    yes: 'Delete',
                    danger: true);
                if (ok) {
                  await Offline.delete(m['doc_id'] as int);
                  if (mounted) toast(c, 'Offline copy deleted');
                  load();
                }
              },
            ),
          ));
        },
      ),
    );
  }
}
