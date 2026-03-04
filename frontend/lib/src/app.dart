import 'package:flutter/material.dart';

import 'core/api_client.dart';
import 'core/ws_client.dart';
import 'features/auth/auth_screen.dart';

const _defaultBaseUrl = 'https://de1.seudad.online';

class MessengerApp extends StatelessWidget {
  const MessengerApp({super.key});

  @override
  Widget build(BuildContext context) {
    const baseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: _defaultBaseUrl);
    final wsUrl = baseUrl
        .replaceFirst('https://', 'wss://')
        .replaceFirst('http://', 'ws://');

    final api = ApiClient(baseUrl);
    final ws = WSClient('$wsUrl/ws');

    return MaterialApp(
      title: 'Secure Messenger',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
        useMaterial3: true,
      ),
      home: AuthScreen(api: api, ws: ws),
    );
  }
}
