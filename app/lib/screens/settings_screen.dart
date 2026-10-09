import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../config.dart';
import '../services/api.dart';
import '../services/crypto.dart';
import '../services/session.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _changePassword(BuildContext c) async {
    final oldP = TextEditingController(), newP = TextEditingController(), newP2 = TextEditingController();
    String? err;
    final ok = await showDialog<bool>(
      context: c,
      builder: (d) => StatefulBuilder(
        builder: (d, setS) => AlertDialog(
          title: const Text('Change password'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: oldP, obscureText: true, decoration: const InputDecoration(labelText: 'Current password')),
              const SizedBox(height: 10),
              TextField(controller: newP, obscureText: true, decoration: const InputDecoration(labelText: 'New password (8+ characters)')),
              const SizedBox(height: 10),
              TextField(controller: newP2, obscureText: true, decoration: const InputDecoration(labelText: 'Confirm new password')),
              if (err != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(err!, style: TextStyle(color: Theme.of(d).colorScheme.error))),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(100, 44)),
              onPressed: () {
                if (oldP.text.isEmpty) return setS(() => err = 'Enter your current password.');
                if (newP.text.length < 8) return setS(() => err = 'New password must be at least 8 characters.');
                if (newP.text != newP2.text) return setS(() => err = 'The new passwords do not match.');
                if (newP.text == oldP.text) return setS(() => err = 'New password must be different.');
                Navigator.pop(d, true);
              },
              child: const Text('Change'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !c.mounted) return;
    showBusyText(c, 'Re-protecting your key…');
    try {
      final backup = await compute(makeBackup, [jsonEncode(Session.jwk), newP.text]);
      await Session.api.changePassword(Session.username, oldP.text, newP.text, backup);
      if (c.mounted) {
        Navigator.of(c, rootNavigator: true).pop();
        toast(c, 'Password changed.');
      }
    } catch (e) {
      if (c.mounted) {
        Navigator.of(c, rootNavigator: true).pop();
        toast(c, cleanError(e));
      }
    }
  }

  @override
  Widget build(BuildContext c) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings', style: TextStyle(fontWeight: FontWeight.w700))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                Container(
                  width: 52,
                  height: 52,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(gradient: kGrad, shape: BoxShape.circle),
                  child: Text(Session.username.isEmpty ? '?' : Session.username[0].toUpperCase(),
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: Colors.white)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('@${Session.username}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    const StatusChip('Signed in · key on this device', tone: Tone.ok, icon: Icons.verified_user_outlined),
                  ]),
                ),
              ]),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.key_outlined),
              title: const Text('Your address'),
              subtitle: Text(Session.address, style: const TextStyle(fontSize: 12)),
              trailing: IconButton(
                icon: const Icon(Icons.copy),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: Session.address));
                  if (c.mounted) toast(c, 'Address copied');
                },
              ),
            ),
            const Divider(height: 1),
            ListTile(leading: const Icon(Icons.dns_outlined), title: const Text('Server'), subtitle: Text(Session.server, style: const TextStyle(fontSize: 12))),
          ]),
        ),
        const SizedBox(height: 14),
        Card(
          child: Column(children: [
            ListTile(leading: const Icon(Icons.password_outlined), title: const Text('Change password'), onTap: () => _changePassword(c)),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.delete_sweep_outlined),
              title: const Text('Delete all offline copies'),
              onTap: () async {
                final ok = await confirm(c,
                    title: 'Delete all offline copies?', body: 'Downloaded documents will be removed from this phone. Used views are not returned.', yes: 'Delete', danger: true);
                if (!ok) return;
                await Offline.deleteAll();
                if (c.mounted) toast(c, 'Offline copies deleted');
              },
            ),
            const Divider(height: 1),
            ListTile(
              leading: Icon(Icons.logout, color: Theme.of(c).colorScheme.error),
              title: Text('Log out', style: TextStyle(color: Theme.of(c).colorScheme.error)),
              onTap: () async {
                final ok = await confirm(c,
                    title: 'Log out?',
                    body: 'You can log back in with your username and password — your key is restored from your password. Offline copies stay on this phone.',
                    yes: 'Log out');
                if (!ok) return;
                await Session.logout();
                if (c.mounted) Navigator.of(c).popUntil((r) => r.isFirst);
              },
            ),
          ]),
        ),
        const SizedBox(height: 18),
        const Text('SafeDox $kAppVersion\nEnd-to-end encrypted · view limits enforced on-chain', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.white38)),
      ]),
    );
  }
}
