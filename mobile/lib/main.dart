import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'providers/identity_provider.dart';
import 'services/api_service.dart';
import 'screens/splash_screen.dart';

void main() {
  runApp(const SafeDoxApp());
}

class SafeDoxApp extends StatelessWidget {
  const SafeDoxApp({super.key});

  @override
  Widget build(BuildContext context) {
    final api = ApiService(
      // Android emulator -> host machine localhost. Change to your
      // deployed backend's URL for a real device / production build.
      baseUrl: 'http://10.0.2.2:5000',
    );

    return MultiProvider(
      providers: [
        Provider<ApiService>.value(value: api),
        ChangeNotifierProvider<IdentityProvider>(
          create: (_) => IdentityProvider(api: api),
        ),
      ],
      child: MaterialApp(
        title: 'SafeDox',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorSchemeSeed: const Color(0xFF2563EB),
          useMaterial3: true,
          brightness: Brightness.light,
        ),
        darkTheme: ThemeData(
          colorSchemeSeed: const Color(0xFF2563EB),
          useMaterial3: true,
          brightness: Brightness.dark,
        ),
        home: const SplashScreen(),
      ),
    );
  }
}
