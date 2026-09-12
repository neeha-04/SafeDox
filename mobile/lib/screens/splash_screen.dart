// splash_screen.dart — generates/loads the user's identity on launch,
// then hands off to the home screen.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/identity_provider.dart';
import 'home_screen.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  Future<void> _init() async {
    final identity = context.read<IdentityProvider>();
    await identity.bootstrap();
    if (!mounted) return;
    if (identity.error == null) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const HomeScreen()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final identity = context.watch<IdentityProvider>();

    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.shield_outlined, size: 72, color: Color(0xFF38BDF8)),
              const SizedBox(height: 16),
              const Text(
                'SafeDox',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Share a document knowing it opens only N times,\nand then it is gone forever.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, fontSize: 14),
              ),
              const SizedBox(height: 40),
              if (identity.error != null) ...[
                Icon(Icons.error_outline, color: Colors.redAccent, size: 32),
                const SizedBox(height: 12),
                Text(
                  'Could not start SafeDox:\n${identity.error}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.redAccent, fontSize: 13),
                ),
                const SizedBox(height: 16),
                TextButton(
                  onPressed: _init,
                  child: const Text('Retry'),
                ),
              ] else
                const CircularProgressIndicator(color: Color(0xFF38BDF8)),
            ],
          ),
        ),
      ),
    );
  }
}
