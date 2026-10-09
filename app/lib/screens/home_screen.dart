import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/session.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'downloads_tab.dart';
import 'inbox_tab.dart';
import 'send_tab.dart';
import 'sent_tab.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _Dest {
  const _Dest(this.title, this.label, this.icon, this.selectedIcon);
  final String title, label;
  final IconData icon, selectedIcon;
}

class _HomeScreenState extends State<HomeScreen> {
  // Tabs listen to this and reload themselves when they become the selected one.
  final ValueNotifier<int> selected = ValueNotifier<int>(0);
  int tab = 0;

  static const _dests = [
    _Dest('Inbox', 'Inbox', Icons.inbox_outlined, Icons.inbox),
    _Dest('Send a document', 'Send', Icons.send_outlined, Icons.send),
    _Dest('Sent', 'Sent', Icons.outbox_outlined, Icons.outbox),
    _Dest('Downloads', 'Downloads', Icons.download_outlined, Icons.download),
  ];

  @override
  void dispose() {
    selected.dispose();
    super.dispose();
  }

  void _go(int i) {
    if (i != tab) HapticFeedback.selectionClick();
    setState(() => tab = i);
    selected.value = i;
  }

  Widget _body() => IndexedStack(index: tab, children: [
        InboxTab(selected: selected, index: 0, onSaved: () {}),
        SendTab(onSent: () => _go(2)),
        SentTab(selected: selected, index: 2),
        DownloadsTab(selected: selected, index: 3),
      ]);

  @override
  Widget build(BuildContext c) {
    final wide = MediaQuery.sizeOf(c).width >= 720;
    return Scaffold(
      appBar: AppBar(
        title: Text(_dests[tab].title),
        actions: [
          Tooltip(message: '@${Session.username}', child: Avatar(Session.username)),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Settings',
            onPressed: () => Navigator.push(c, MaterialPageRoute(builder: (_) => const SettingsScreen())),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: wide
          ? Row(children: [
              NavigationRail(
                selectedIndex: tab,
                onDestinationSelected: _go,
                labelType: NavigationRailLabelType.all,
                leading: const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: LogoMark(size: 40)),
                destinations: [
                  for (final d in _dests) NavigationRailDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selectedIcon), label: Text(d.label)),
                ],
              ),
              const VerticalDivider(width: 1, color: kBorder),
              Expanded(child: _body()),
            ])
          : _body(),
      bottomNavigationBar: wide
          ? null
          : DecoratedBox(
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: kBorder))),
              child: NavigationBar(
                selectedIndex: tab,
                onDestinationSelected: _go,
                destinations: [
                  for (final d in _dests) NavigationDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selectedIcon), label: d.label),
                ],
              ),
            ),
    );
  }
}
