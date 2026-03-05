import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/api_client.dart';
import 'core/auth_storage.dart';
import 'core/notification_service.dart';
import 'core/ws_client.dart';
import 'features/auth/auth_screen.dart';
import 'features/home/home_screen.dart';
import 'l10n/app_localizations.dart';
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
  String? _initError;

  @override
  void initState() {
    super.initState();
    _initApp();
  }

  Future<void> _initApp() async {
    try {
      const baseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: _defaultApiBaseUrl);
      if (kDebugMode) {
        debugPrint('CryMess: API base URL = $baseUrl');
      }
      final wsUrl = baseUrl
          .replaceFirst('https://', 'wss://')
          .replaceFirst('http://', 'ws://');

      _storage = AuthStorage();
      await _storage.init();

      _api = ApiClient(baseUrl, _storage);
      _ws = WSClient('$wsUrl/ws');

      _api.loadFromStorage();

      try {
        await NotificationService().init();
      } catch (e, st) {
        if (kDebugMode) {
          debugPrint('CryMess: NotificationService init failed: $e\n$st');
        }
      }

      if (_storage.isLoggedIn) {
        _ws.connect(_api.token!);
        _isLoggedIn = true;
      }

      if (mounted) setState(() => _initialized = true);
    } catch (e, st) {
      if (kDebugMode) {
        debugPrint('CryMess: _initApp error: $e\n$st');
      }
      _initError = e.toString();
      if (mounted) setState(() => _initialized = true);
    }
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
      locale: const Locale('ru'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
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

    if (_initError != null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.error_outline, size: 48, color: Colors.red[700]),
                const SizedBox(height: 16),
                Text(
                  'Ошибка инициализации',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(_initError!, textAlign: TextAlign.center),
              ],
            ),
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
