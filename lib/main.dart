import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfx/pdfx.dart';
import 'api.dart';
import 'crypto.dart';

const kServer = String.fromEnvironment('SERVER', defaultValue: 'https://YOUR-APP.onrender.com');
const _accent = Color(0xFF8B7CFF);
const _bg = Color(0xFF070B14), _surface = Color(0xFF0E1424), _raised = Color(0xFF161E33);
const _grad = LinearGradient(colors: [Color(0xFF7C6CFF), Color(0xFF4F7CFF)], begin: Alignment.topLeft, end: Alignment.bottomRight);
const _store = FlutterSecureStorage();

class Session {
  static late Api api;
  static late String username, address, server;
  static late Map<String, dynamic> jwk;
  static Future<void> save() async => _store.write(
      key: 'session', value: jsonEncode({'u': username, 'a': address, 's': server, 'k': jwk}));
  static Future<bool> load() async {
    final s = await _store.read(key: 'session');
    if (s == null) return false;
    final m = jsonDecode(s) as Map<String, dynamic>;
    username = m['u']; address = m['a']; server = m['s']; jwk = m['k'] as Map<String, dynamic>;
    api = Api(server);
    return true;
  }
  static Future<void> clear() async => _store.delete(key: 'session');
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(MaterialApp(
    title: 'SafeDox',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: ColorScheme.fromSeed(seedColor: _accent, brightness: Brightness.dark, surface: _surface),
      scaffoldBackgroundColor: _bg,
      appBarTheme: const AppBarTheme(backgroundColor: _bg, centerTitle: false, surfaceTintColor: Colors.transparent),
      cardTheme: CardThemeData(color: _surface, elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Color(0xFF232D47)))),
      navigationBarTheme: NavigationBarThemeData(backgroundColor: _surface, indicatorColor: _accent.withOpacity(0.2), surfaceTintColor: Colors.transparent),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(backgroundColor: const Color(0xFF6C5CE7), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)))),
      inputDecorationTheme: InputDecorationTheme(filled: true, fillColor: _raised, border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none)),
    ),
    home: FutureBuilder<bool>(
      future: Session.load(),
      builder: (c, s) => s.connectionState != ConnectionState.done
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : (s.data == true ? const Home() : const LoginScreen()),
    ),
  ));
}

void toast(BuildContext c, String m) => ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));
String clean(Object e) => e.toString().replaceFirst('Exception: ', '');

String? deadlineLabel(int? dl) {
  if (dl == null) return null;
  final left = dl - DateTime.now().millisecondsSinceEpoch ~/ 1000;
  if (left <= 0) return 'Expired';
  if (left < 86400) {
    String p(int n) => n.toString().padLeft(2, '0');
    return '⏱ ${p(left ~/ 3600)}:${p(left % 3600 ~/ 60)}:${p(left % 60)} left';
  }
  final d = (left / 86400).ceil();
  return '$d day${d == 1 ? '' : 's'} left';
}

// ---------------------------------------------------------------- login
class LoginScreen extends StatefulWidget { const LoginScreen({super.key}); @override State<LoginScreen> createState() => _LoginState(); }
class _LoginState extends State<LoginScreen> {
  final server = TextEditingController(text: kServer), user = TextEditingController(), pass = TextEditingController();
  bool busy = false, hide = true;
  String? err;

  Future<void> go() async {
    setState(() { busy = true; err = null; });
    try {
      final base = server.text.trim().replaceAll(RegExp(r'/+$'), '');
      final api = Api(base);
      final acc = await api.login(user.text.trim(), pass.text);
      final backup = acc['key_backup'];
      if (backup == null) throw Exception('No key backup on this account. Log in once on the web app first.');
      final jwk = await compute(restoreKey, [backup as String, pass.text]);
      Session.api = api; Session.server = base; Session.username = acc['username']; Session.address = acc['address']; Session.jwk = jwk;
      await Session.save();
      if (mounted) Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const Home()));
    } catch (e) {
      setState(() => err = clean(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) => Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Center(child: Container(width: 72, height: 72, decoration: BoxDecoration(gradient: _grad, borderRadius: BorderRadius.circular(20), boxShadow: [BoxShadow(color: _accent.withOpacity(0.45), blurRadius: 24, offset: const Offset(0, 8))]), alignment: Alignment.center, child: const Text('S', style: TextStyle(color: Colors.white, fontSize: 40, fontWeight: FontWeight.w700, fontFamily: 'serif')))),
                  const SizedBox(height: 12),
                  Text('SafeDox', textAlign: TextAlign.center, style: Theme.of(c).textTheme.headlineLarge?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  const Text('Documents that can\'t be copied away.', textAlign: TextAlign.center),
                  const SizedBox(height: 28),
                  TextField(controller: server, decoration: const InputDecoration(labelText: 'Server', border: OutlineInputBorder(borderSide: BorderSide.none)), keyboardType: TextInputType.url),
                  const SizedBox(height: 12),
                  TextField(controller: user, autocorrect: false, decoration: const InputDecoration(labelText: 'Username', prefixText: '@', border: OutlineInputBorder(borderSide: BorderSide.none))),
                  const SizedBox(height: 12),
                  TextField(controller: pass, obscureText: hide, decoration: InputDecoration(labelText: 'Password', border: const OutlineInputBorder(borderSide: BorderSide.none),
                      suffixIcon: IconButton(icon: Icon(hide ? Icons.visibility : Icons.visibility_off), onPressed: () => setState(() => hide = !hide)))),
                  if (err != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(err!, style: TextStyle(color: Theme.of(c).colorScheme.error))),
                  const SizedBox(height: 18),
                  FilledButton(onPressed: busy ? null : go, child: Padding(padding: const EdgeInsets.all(14), child: Text(busy ? 'Unlocking your key…' : 'Log in'))),
                  const SizedBox(height: 10),
                  const Text('Create your account on the SafeDox web app first, then log in here.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12)),
                ]),
              ),
            ),
          ),
        ),
      );
}

// ---------------------------------------------------------------- home
class Home extends StatefulWidget { const Home({super.key}); @override State<Home> createState() => _HomeState(); }
class _HomeState extends State<Home> {
  int tab = 0;
  @override
  Widget build(BuildContext c) => Scaffold(
        appBar: AppBar(
          title: Text(tab == 0 ? 'Inbox' : 'Downloads', style: const TextStyle(fontWeight: FontWeight.w700)),
          actions: [
            Padding(padding: const EdgeInsets.only(right: 4), child: Center(child: Text('@${Session.username}'))),
            IconButton(icon: const Icon(Icons.logout), tooltip: 'Log out', onPressed: () async {
              await Session.clear();
              if (c.mounted) Navigator.of(c).pushReplacement(MaterialPageRoute(builder: (_) => const LoginScreen()));
            }),
          ],
        ),
        body: IndexedStack(index: tab, children: [InboxTab(onSaved: () => setState(() {})), DownloadsTab(key: ValueKey(tab))]),
        bottomNavigationBar: NavigationBar(selectedIndex: tab, onDestinationSelected: (i) => setState(() => tab = i), destinations: const [
          NavigationDestination(icon: Icon(Icons.inbox_outlined), selectedIcon: Icon(Icons.inbox), label: 'Inbox'),
          NavigationDestination(icon: Icon(Icons.download_outlined), selectedIcon: Icon(Icons.download), label: 'Downloads'),
        ]),
      );
}

// ---------------------------------------------------------------- local offline copies
Future<Directory> _dir() async {
  final d = Directory('${(await getApplicationDocumentsDirectory()).path}/dl');
  if (!await d.exists()) await d.create(recursive: true);
  return d;
}
Future<File> _file(int id) async => File('${(await _dir()).path}/${Session.username}_$id.json');
Future<List<Map<String, dynamic>>> savedCopies() async {
  final out = <Map<String, dynamic>>[];
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  for (final f in (await _dir()).listSync().whereType<File>().where((f) => f.path.contains('/${Session.username}_'))) {
    final m = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
    if (m['deadline'] != null && now > (m['deadline'] as int)) { await f.delete(); continue; } // access window over
    out.add(m);
  }
  return out;
}

// ---------------------------------------------------------------- inbox
class InboxTab extends StatefulWidget { const InboxTab({super.key, required this.onSaved}); final VoidCallback onSaved; @override State<InboxTab> createState() => _InboxState(); }
class _InboxState extends State<InboxTab> {
  List<dynamic> docs = [];
  Set<int> saved = {};
  bool loading = true;
  String? err;
  Timer? tick;

  @override
  void initState() { super.initState(); load(); tick = Timer.periodic(const Duration(seconds: 1), (_) => mounted ? setState(() {}) : null); }
  @override
  void dispose() { tick?.cancel(); super.dispose(); }

  Future<void> load() async {
    try {
      final d = await Session.api.inbox(Session.address);
      final s = (await savedCopies()).map((m) => m['doc_id'] as int).toSet();
      d.sort((a, b) => ((b['timestamp'] ?? 0) as int).compareTo((a['timestamp'] ?? 0) as int));
      if (mounted) setState(() { docs = d; saved = s; err = null; loading = false; });
    } catch (e) {
      if (mounted) setState(() { err = clean(e); loading = false; });
    }
  }

  String? blocked(Map d) {
    final dl = d['expires_at'] as int?;
    if (d['erased'] == true) return 'Erased by sender';
    if (d['revoked'] == true) return 'Revoked';
    if (dl != null && DateTime.now().millisecondsSinceEpoch ~/ 1000 > dl) return 'Expired';
    if ((d['views_remaining'] ?? 0) <= 0) return 'No views left';
    return null;
  }

  Future<void> open(Map d) async {
    if (saved.contains(d['doc_id'])) { toast(context, 'Already in Downloads — open it there, no views needed.'); return; }
    final canSave = d['allow_download'] == true;
    final choice = await showDialog<String>(context: context, builder: (c) => AlertDialog(
      title: Text(d['filename'] ?? 'Document'),
      content: Text(canSave
          ? 'Download to app uses 1 view, then you can read it offline until it expires — no more views are used.\n\nView once just reads it now (1 view).'
          : 'Opening uses 1 of your ${d['views_remaining']} remaining views. The sender disabled downloads.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        if (canSave) OutlinedButton(onPressed: () => Navigator.pop(c, 'view'), child: const Text('View once')),
        FilledButton(onPressed: () => Navigator.pop(c, canSave ? 'save' : 'view'), child: Text(canSave ? 'Download to app' : 'Use 1 view')),
      ],
    ));
    if (choice == null || !mounted) return;
    showDialog(context: context, barrierDismissible: false, builder: (_) => const AlertDialog(
        content: Row(children: [CircularProgressIndicator(), SizedBox(width: 18), Expanded(child: Text('Recording your view on the blockchain…\nThis can take up to 30 seconds.'))])));
    try {
      final r = await Session.api.access(d['doc_id'] as int, Session.address);
      final bytes = await compute(openDocument, {'wrapped': r['wrapped_key_b64'], 'cipher': r['ciphertext_b64'], 'jwk': Session.jwk});
      final name = (r['filename'] ?? d['filename'] ?? 'document') as String;
      final from = d['sender_username'] != null ? '@${d['sender_username']}' : 'unknown';
      if (choice == 'save') {
        final dl = d['expires_at'] as int? ?? DateTime.now().millisecondsSinceEpoch ~/ 1000 + 5 * 86400;
        await (await _file(d['doc_id'] as int)).writeAsString(jsonEncode({
          'doc_id': d['doc_id'], 'filename': name, 'from': from, 'deadline': dl, 'saved_at': DateTime.now().millisecondsSinceEpoch,
          'wrapped': r['wrapped_key_b64'], 'cipher': r['ciphertext_b64']}));
        saved.add(d['doc_id'] as int);
      }
      if (!mounted) return;
      Navigator.pop(context); // progress dialog
      final left = r['views_remaining'];
      toast(context, choice == 'save' ? 'Saved to Downloads — available offline. No more views will be used.'
          : left > 0 ? '1 view used — $left left' : 'Last view used — this document is now closed.');
      widget.onSaved();
      Navigator.push(context, MaterialPageRoute(builder: (_) => Viewer(bytes: bytes, name: name)));
      load();
    } catch (e) {
      if (mounted) { Navigator.pop(context); toast(context, clean(e)); }
    }
  }

  @override
  Widget build(BuildContext c) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (err != null) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
      Text(err!, textAlign: TextAlign.center), const SizedBox(height: 12), FilledButton(onPressed: () { setState(() => loading = true); load(); }, child: const Text('Retry'))])));
    if (docs.isEmpty) return const Center(child: Text('Nothing shared with you yet.'));
    return RefreshIndicator(
      onRefresh: load,
      child: ListView.separated(
        padding: const EdgeInsets.all(14), itemCount: docs.length, separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (_, i) {
          final d = docs[i] as Map;
          final why = blocked(d), isSaved = saved.contains(d['doc_id']);
          final status = isSaved ? 'Saved in Downloads' : why ?? '${d['views_remaining']} view${d['views_remaining'] == 1 ? '' : 's'} left';
          final dl = why == null && !isSaved ? deadlineLabel(d['expires_at'] as int?) : null;
          return Card(
            child: ListTile(
              enabled: why == null || isSaved,
              leading: const CircleAvatar(child: Icon(Icons.description_outlined)),
              title: Text(d['filename'] ?? 'Document', maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('from ${d['sender_username'] != null ? '@${d['sender_username']}' : 'unknown'}\n$status${dl != null ? '  ·  $dl' : ''}'),
              isThreeLine: true,
              trailing: const Icon(Icons.chevron_right),
              onTap: () => open(d),
            ),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------- downloads (offline)
class DownloadsTab extends StatefulWidget { const DownloadsTab({super.key}); @override State<DownloadsTab> createState() => _DlState(); }
class _DlState extends State<DownloadsTab> {
  List<Map<String, dynamic>> items = [];
  Timer? tick;
  @override
  void initState() { super.initState(); load(); tick = Timer.periodic(const Duration(seconds: 1), (_) => mounted ? setState(() {}) : null); }
  @override
  void dispose() { tick?.cancel(); super.dispose(); }
  Future<void> load() async { final l = await savedCopies(); if (mounted) setState(() => items = l); }

  Future<void> openCopy(Map<String, dynamic> m) async {
    try {
      final bytes = await compute(openDocument, {'wrapped': m['wrapped'], 'cipher': m['cipher'], 'jwk': Session.jwk});
      if (mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => Viewer(bytes: bytes, name: m['filename'] as String)));
    } catch (e) { if (mounted) toast(context, clean(e)); }
  }

  @override
  Widget build(BuildContext c) {
    if (items.isEmpty) return const Center(child: Padding(padding: EdgeInsets.all(28), child: Text(
        'No downloads yet.\nChoose “Download to app” on a document and it appears here, readable offline.', textAlign: TextAlign.center)));
    return ListView.separated(
      padding: const EdgeInsets.all(14), itemCount: items.length, separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (_, i) {
        final m = items[i];
        return Card(child: ListTile(
          leading: const CircleAvatar(child: Icon(Icons.offline_pin_outlined)),
          title: Text(m['filename'] as String, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text('from ${m['from']}\nOffline · no views used  ·  ${deadlineLabel(m['deadline'] as int?) ?? ''}'),
          isThreeLine: true,
          onTap: () => openCopy(m),
          trailing: IconButton(icon: const Icon(Icons.delete_outline), tooltip: 'Delete', onPressed: () async {
            final ok = await showDialog<bool>(context: c, builder: (d) => AlertDialog(
              title: const Text('Delete this offline copy?'),
              content: const Text('You will not be able to open it again, and the view it used is not returned.'),
              actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Delete'))]));
            if (ok == true) { await (await _file(m['doc_id'] as int)).delete(); toast(c, 'Offline copy deleted'); load(); }
          }),
        ));
      },
    );
  }
}

// ---------------------------------------------------------------- viewer
class Viewer extends StatefulWidget { const Viewer({super.key, required this.bytes, required this.name}); final Uint8List bytes; final String name; @override State<Viewer> createState() => _ViewerState(); }
class _ViewerState extends State<Viewer> {
  PdfControllerPinch? pdf;
  bool get isPdf => widget.name.toLowerCase().endsWith('.pdf');
  @override
  void initState() { super.initState(); if (isPdf) pdf = PdfControllerPinch(document: PdfDocument.openData(widget.bytes)); }
  @override
  void dispose() { pdf?.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext c) => Scaffold(
        appBar: AppBar(title: Text(widget.name, overflow: TextOverflow.ellipsis)),
        body: Stack(children: [
          isPdf
              ? PdfViewPinch(controller: pdf!)
              : const Center(child: Padding(padding: EdgeInsets.all(28), child: Text('Word documents can be read in the SafeDox web app for now.\nPDF viewing works fully here.', textAlign: TextAlign.center))),
          // watermark with the reader's name
          IgnorePointer(child: Center(child: Transform.rotate(angle: -0.5, child: Text('@${Session.username}', style: TextStyle(fontSize: 54, fontWeight: FontWeight.w700, color: Colors.white.withOpacity(0.06)))))),
        ]),
      );
}
