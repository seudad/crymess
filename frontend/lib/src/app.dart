import 'package:flutter/material.dart';

import 'core/api_client.dart';
import 'core/auth_storage.dart';
import 'core/notification_service.dart';
import 'core/ws_client.dart';
import 'features/auth/auth_screen.dart';
import 'features/home/home_screen.dart';
import 'theme/app_theme.dart';

const _defaultApiBaseUrl = 'https://api.crymess.ru';

class CryMessApp extends StatefulWidget {
  const CryMessApp({super.key});

  @override
  State<CryMessApp> createState() => _CryMessAppState();
}

class _CryMessAppState extends State<CryMessApp> {
  late final AuthStorage _storage;
  late final ApiClient _api;
  late final WSClient _ws;
  bool _initialized = false;
  bool _isLoggedIn = false;

  @override
  void initState() {
    super.initState();
    _initApp();
  }

  Future<void> _initApp() async {
    const baseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: _defaultApiBaseUrl);
    final wsUrl = baseUrl
        .replaceFirst('https://', 'wss://')
        .replaceFirst('http://', 'ws://');

    _storage = AuthStorage();
    await _storage.init();

    _api = ApiClient(baseUrl, _storage);
    _ws = WSClient('$wsUrl/ws');

    _api.loadFromStorage();

    await NotificationService().init();

    if (_storage.isLoggedIn) {
      _ws.connect(_api.token!);
      _isLoggedIn = true;
    }

    setState(() => _initialized = true);
  }

  void _onLoginSuccess() {
    _ws.connect(_api.token!);
    setState(() => _isLoggedIn = true);
  }

  void _onLogout() {
    _api.clearTokens();
    _ws.dispose();
    setState(() => _isLoggedIn = false);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CryMess',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.system,
      home: _buildHome(),
    );
  }

  Widget _buildHome() {
    if (!_initialized) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.lock_outline,
                size: 64,
                color: AppTheme.light.colorScheme.primary,
              ),
              const SizedBox(height: 24),
              const Text(
                'CryMess',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 16),
              const CircularProgressIndicator(),
            ],
          ),
        ),
      );
    }

    if (!_isLoggedIn) {
      return AuthScreen(
        api: _api,
        storage: _storage,
        onSuccess: _onLoginSuccess,
      );
    }

    final userData = _storage.userData;
    return HomeScreen(
      api: _api,
      ws: _ws,
      storage: _storage,
      currentUserID: userData?['id'] as int? ?? 0,
      currentUsername: userData?['username'] as String? ?? '',
      onLogout: _onLogout,
    );
  }
}
