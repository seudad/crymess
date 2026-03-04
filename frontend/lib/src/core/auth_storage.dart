import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class AuthStorage {
  static const _keyAccessToken = 'access_token';
  static const _keyRefreshToken = 'refresh_token';
  static const _keyUserData = 'user_data';

  SharedPreferences? _prefs;

  Future<void> init() async {
    _prefs ??= await SharedPreferences.getInstance();
  }

  Future<void> saveTokens(String accessToken, String refreshToken) async {
    await init();
    await _prefs!.setString(_keyAccessToken, accessToken);
    await _prefs!.setString(_keyRefreshToken, refreshToken);
  }

  Future<void> saveUser(int id, String username) async {
    await init();
    await _prefs!.setString(_keyUserData, jsonEncode({'id': id, 'username': username}));
  }

  String? get accessToken {
    return _prefs?.getString(_keyAccessToken);
  }

  String? get refreshToken {
    return _prefs?.getString(_keyRefreshToken);
  }

  Map<String, dynamic>? get userData {
    final data = _prefs?.getString(_keyUserData);
    if (data == null) return null;
    return jsonDecode(data) as Map<String, dynamic>;
  }

  bool get isLoggedIn => accessToken != null && refreshToken != null;

  Future<void> clear() async {
    await init();
    await _prefs!.remove(_keyAccessToken);
    await _prefs!.remove(_keyRefreshToken);
    await _prefs!.remove(_keyUserData);
  }
}
