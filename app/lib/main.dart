import 'package:flutter/material.dart';
import 'screens/auth_screen.dart';
import 'screens/home_screen.dart';
import 'services/api.dart';
import 'services/screen_guard.dart';
import 'services/session.dart';
import 'ui/theme.dart';
import 'ui/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ScreenGuard.enable(); // no screenshots / screen recording / app-switcher previews (Android)
  runApp(const SafeDoxApp());
}

class SafeDoxApp extends StatelessWidget {
  const SafeDoxApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'SafeDox',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        scrollBehavior: const AppScrollBehavior(),
        // Keep very large system font sizes from breaking layouts, while still respecting them.
        builder: (context, child) => MediaQuery.withClampedTextScaling(minScaleFactor: 0.9, maxScaleFactor: 1.3, child: child ?? const SizedBox.shrink()),
        home: const _Gate(),
      );
}

/// Shows the splash while the saved login is restored, then Home or the sign-in screen.
class _Gate extends StatefulWidget {
  const _Gate();
  @override
  State<_Gate> createState() => _GateState();
}

class _GateState extends State<_Gate> {
  late final Future<bool> boot = _boot();

  Future<bool> _boot() async {
    final ok = await Session.load();
    if (ok) {
      // wake a sleeping server in the background; failures don't matter here
      Api(Session.server).health().then((_) {}, onError: (_) {});
    }
    return ok;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
        future: boot,
        builder: (c, s) {
          if (s.connectionState != ConnectionState.done) {
            return const Scaffold(body: Center(child: LogoMark(size: 88)));
          }
          return ValueListenableBuilder<bool>(
            valueListenable: Session.loggedIn,
            builder: (_, loggedIn, __) => loggedIn ? const HomeScreen() : const AuthScreen(),
          );
        },
      );
}
