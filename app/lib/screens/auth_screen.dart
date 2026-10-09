import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../config.dart';
import '../services/api.dart';
import '../services/crypto.dart';
import '../services/session.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

final _usernameRe = RegExp(r'^[A-Za-z0-9_.-]{3,30}$');

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final server = TextEditingController(text: kDefaultServer);
  final user = TextEditingController();
  final pass = TextEditingController();
  final pass2 = TextEditingController();
  bool register = false, busy = false, hide = true, showServer = false;
  String status = '';
  String? err;

  @override
  void initState() {
    super.initState();
    showServer = kDefaultServer.isEmpty;
    if (kDefaultServer.isEmpty) {
      Session.lastServer().then((s) {
        if (s != null && mounted) setState(() => server.text = s);
      });
    }
  }

  @override
  void dispose() {
    server.dispose();
    user.dispose();
    pass.dispose();
    pass2.dispose();
    super.dispose();
  }

  String _normalisedServer() {
    var s = server.text.trim();
    if (s.isEmpty) throw Exception('Enter the server address (open "Server settings").');
    if (!s.startsWith('http://') && !s.startsWith('https://')) s = 'https://$s';
    return s.replaceAll(RegExp(r'/+$'), '');
  }

  Future<void> _enter(Api api, String u, String address, String pub, Map<String, dynamic> jwk) async {
    Session.start(server: api.base, username: u, address: address, publicKey: pub, jwk: jwk);
    await Session.save();
    if (kDefaultServer.isEmpty) await Session.rememberServer(api.base);
    Session.loggedIn.value = true;
  }

  Future<void> _run(Future<void> Function() job) async {
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      err = null;
    });
    try {
      await job();
    } catch (e) {
      if (mounted) setState(() => err = cleanError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _login() => _run(() async {
        final u = user.text.trim(), p = pass.text;
        if (u.isEmpty || p.isEmpty) throw Exception('Enter your username and password.');
        final api = Api(_normalisedServer());
        setState(() => status = 'Connecting… (a sleeping server can take up to a minute)');
        final acc = await api.login(u, p);
        final name = (acc['username'] ?? u) as String;
        final address = acc['address'] as String;
        var pub = (acc['public_key'] ?? '') as String;
        Map<String, dynamic> jwk;
        final backup = acc['key_backup'];
        if (backup is String && backup.isNotEmpty) {
          setState(() => status = 'Unlocking your key…');
          jwk = Map<String, dynamic>.from(await compute(restoreKey, [backup, p]));
        } else {
          if (!mounted) return;
          final ok = await confirm(context,
              title: 'Create a key for this phone?',
              body: 'This account has no key backup yet. SafeDox will create a new key for this phone. '
                  'Documents that were locked to your previous key can no longer be opened.',
              yes: 'Create key');
          if (!ok) return;
          setState(() => status = 'Creating your key…');
          final id = Map<String, dynamic>.from(await compute(generateIdentity, 0));
          jwk = Map<String, dynamic>.from(id['jwk'] as Map);
          pub = id['public_key'] as String;
          await api.rekey(name, p, pub);
          final bk = await compute(makeBackup, [jsonEncode(jwk), p]);
          await api.saveBackup(name, p, bk);
        }
        await _enter(api, name, address, pub, jwk);
      });

  Future<void> _register() => _run(() async {
        final u = user.text.trim(), p = pass.text;
        if (!_usernameRe.hasMatch(u)) throw Exception('Username must be 3–30 characters: letters, numbers, dot, dash or underscore.');
        if (p.length < 8) throw Exception('Password must be at least 8 characters.');
        if (p != pass2.text) throw Exception('The two passwords do not match.');
        final api = Api(_normalisedServer());
        setState(() => status = 'Connecting… (a sleeping server can take up to a minute)');
        await api.health();
        setState(() => status = 'Creating your encryption key on this phone…');
        final id = Map<String, dynamic>.from(await compute(generateIdentity, 0));
        final jwk = Map<String, dynamic>.from(id['jwk'] as Map);
        setState(() => status = 'Protecting your key with your password…');
        final backup = await compute(makeBackup, [jsonEncode(jwk), p]);
        setState(() => status = 'Creating your account…');
        await api.register(u, p, id['address'] as String, id['public_key'] as String, backup);
        await _enter(api, u, id['address'] as String, id['public_key'] as String, jwk);
      });

  @override
  Widget build(BuildContext c) {
    final cs = Theme.of(c).colorScheme;
    return Scaffold(
      body: Stack(children: [
        const AmbientGlow(),
        SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Center(child: LogoMark(size: 78)),
                const SizedBox(height: 18),
                Text('SafeDox', textAlign: TextAlign.center, style: Theme.of(c).textTheme.headlineLarge?.copyWith(fontSize: 38)),
                const SizedBox(height: 8),
                const Text('Documents that can\'t be copied away.', textAlign: TextAlign.center, style: TextStyle(color: kMuted, fontSize: 15.5, height: 1.4)),
                const SizedBox(height: 28),
                SegmentedButton<bool>(
                  segments: const [ButtonSegment(value: false, label: Text('Log in')), ButtonSegment(value: true, label: Text('Create account'))],
                  selected: {register},
                  onSelectionChanged: busy ? null : (s) => setState(() {
                    register = s.first;
                    err = null;
                  }),
                ),
                const SizedBox(height: 18),
                TextField(
                  controller: user,
                  enabled: !busy,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'Username', prefixText: '@'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: pass,
                  enabled: !busy,
                  obscureText: hide,
                  textInputAction: register ? TextInputAction.next : TextInputAction.done,
                  onChanged: (_) {
                    if (register) setState(() {});
                  },
                  onSubmitted: (_) => register ? null : _login(),
                  decoration: InputDecoration(
                    labelText: 'Password',
                    helperText: register ? 'At least 8 characters. It also protects your encryption key — don\'t lose it.' : null,
                    helperMaxLines: 2,
                    suffixIcon: IconButton(icon: Icon(hide ? Icons.visibility : Icons.visibility_off), onPressed: () => setState(() => hide = !hide)),
                  ),
                ),
                if (register && pass.text.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _StrengthMeter(pass.text),
                ],
                if (register) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: pass2,
                    enabled: !busy,
                    obscureText: hide,
                    onSubmitted: (_) => _register(),
                    decoration: const InputDecoration(labelText: 'Confirm password'),
                  ),
                ],
                if (showServer) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: server,
                    enabled: !busy,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    decoration: const InputDecoration(labelText: 'Server address', hintText: 'https://your-app.onrender.com'),
                  ),
                ],
                if (err != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(err!, style: TextStyle(color: cs.error)),
                  ),
                const SizedBox(height: 18),
                GradientButton(
                  onPressed: busy ? null : (register ? _register : _login),
                  child: busy
                      ? Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
                          const SizedBox(width: 12),
                          Flexible(child: Text(status.isEmpty ? 'Please wait…' : status, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
                        ])
                      : Text(register ? 'Create account' : 'Log in'),
                ),
                if (kDefaultServer.isNotEmpty)
                  TextButton(
                    onPressed: busy ? null : () => setState(() => showServer = !showServer),
                    child: Text(showServer ? 'Hide server settings' : 'Server settings', style: const TextStyle(fontSize: 12, color: Colors.white54)),
                  ),
                const SizedBox(height: 8),
                const SizedBox(height: 14),
                const _TrustRow(),
                const SizedBox(height: 14),
                const Text('Your documents are encrypted on this phone before they leave it.',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: kMuted)),
              ]),
            ),
          ),
        ),
        ),
      ]),
    );
  }
}


/// Simple password-strength bar (length + character variety) — guidance only, the server still enforces 8+ characters.
class _StrengthMeter extends StatelessWidget {
  const _StrengthMeter(this.pw);
  final String pw;

  int get score {
    var n = 0;
    if (pw.length >= 8) n++;
    if (pw.length >= 12) n++;
    if (RegExp(r'[a-z]').hasMatch(pw) && RegExp(r'[A-Z]').hasMatch(pw)) n++;
    if (RegExp(r'[0-9]').hasMatch(pw) && RegExp(r'[^A-Za-z0-9]').hasMatch(pw)) n++;
    return n;
  }

  @override
  Widget build(BuildContext context) {
    final n = pw.length < 8 ? 0 : score;
    final labels = ['Too short', 'Okay', 'Good', 'Strong', 'Excellent'];
    final colors = [kDanger, kWarn, kWarn, kOk, kOk];
    return Row(children: [
      for (var i = 0; i < 4; i++)
        Expanded(
          child: Container(
            height: 4,
            margin: EdgeInsets.only(right: i == 3 ? 0 : 4),
            decoration: BoxDecoration(color: i < n || (n == 0 && i == 0) ? colors[n] : kRaised, borderRadius: BorderRadius.circular(4)),
          ),
        ),
      const SizedBox(width: 10),
      Text(labels[n], style: TextStyle(fontSize: 12, color: colors[n], fontWeight: FontWeight.w600)),
    ]);
  }
}


/// Three short promises under the sign-in button.
class _TrustRow extends StatelessWidget {
  const _TrustRow();
  Widget _item(IconData i, String t) => Expanded(
        child: Column(children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(color: kRaised, borderRadius: BorderRadius.circular(12), border: Border.all(color: kBorder)),
            child: Icon(i, size: 19, color: kAccent),
          ),
          const SizedBox(height: 6),
          Text(t, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11.5, color: kMuted, height: 1.25)),
        ]),
      );
  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _item(Icons.enhanced_encryption_outlined, 'End-to-end\nencrypted'),
        _item(Icons.visibility_outlined, 'View limits on\nthe blockchain'),
        _item(Icons.undo_outlined, 'Revoke\nany time'),
      ]);
}
