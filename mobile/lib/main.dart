import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'services/session.dart';
import 'screens/login_screen.dart';

void main() {
  runApp(const SafeDoxApp());
}

class SafeDoxApp extends StatelessWidget {
  const SafeDoxApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => Session(),
      child: MaterialApp(
        title: 'SafeDox',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorSchemeSeed: const Color(0xFF0F62FE),
          useMaterial3: true,
        ),
        home: const LoginScreen(),
      ),
    );
  }
}
