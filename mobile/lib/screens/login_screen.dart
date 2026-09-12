import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/session.dart';
import '../services/key_management_service.dart';
import '../services/api_service.dart';
import 'upload_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _keyService = KeyManagementService();
  final _api = ApiService(); // edit baseUrl in api_service.dart for your setup
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _tryAutoLogin();
  }

  Future<void> _tryAutoLogin() async {
    if (await _keyService.hasExistingKeyPair()) {
      await _initialiseAndRegister();
    }
  }

  Future<void> _initialiseAndRegister() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final (address, publicKeyHex) = await _keyService.initialiseKeys();
      await _api.registerPublicKey(
        address: address,
        publicKey: publicKeyHex,
      );

      if (!mounted) return;
      context.read<Session>().setInitialised(address, publicKeyHex);

      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const UploadScreen()),
      );
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_outline, size: 72),
              const SizedBox(height: 16),
              Text('SafeDox', style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 8),
              const Text(
                'Zero-trust document sharing.\nYour keys never leave this device.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 32),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(_error!, style: const TextStyle(color: Colors.red)),
                ),
              _loading
                  ? const CircularProgressIndicator()
                  : FilledButton.icon(
                      onPressed: _initialiseAndRegister,
                      icon: const Icon(Icons.vpn_key),
                      label: const Text('Generate Keys & Continue'),
                    ),
            ],
          ),
        ),
      ),
    );
  }
}
