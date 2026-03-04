import 'dart:convert';

import 'package:http/http.dart' as http;

import 'auth_storage.dart';

class ApiClient {
  ApiClient(this.baseUrl, this._storage);

  final String baseUrl;
  final AuthStorage _storage;
  String? _token;
  String? _refreshToken;

  String? get token => _token;

  void setTokens(String access, String refresh) {
    _token = access;
    _refreshToken = refresh;
  }

  void loadFromStorage() {
    _token = _storage.accessToken;
    _refreshToken = _storage.refreshToken;
  }

  Future<void> persistTokens() async {
    if (_token != null && _refreshToken != null) {
      await _storage.saveTokens(_token!, _refreshToken!);
    }
  }

  Future<void> clearTokens() async {
    _token = null;
    _refreshToken = null;
    await _storage.clear();
  }

  Map<String, String> _headers({bool auth = false}) {
    final h = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (auth && _token != null) {
      h['Authorization'] = 'Bearer $_token';
    }
    return h;
  }

  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body, {
    bool auth = false,
  }) async {
    final uri = Uri.parse(baseUrl).resolve(path);
    final resp = await http.post(
      uri,
      headers: _headers(auth: auth),
      body: jsonEncode(body),
    );
    if (resp.statusCode == 401 && auth && _refreshToken != null) {
      final refreshed = await _tryRefresh();
      if (refreshed) {
        final retry = await http.post(
          uri,
          headers: _headers(auth: true),
          body: jsonEncode(body),
        );
        return _parse(retry);
      }
    }
    return _parse(resp);
  }

  Future<Map<String, dynamic>> get(String path, {bool auth = false}) async {
    final uri = Uri.parse(baseUrl).resolve(path);
    final resp = await http.get(uri, headers: _headers(auth: auth));
    if (resp.statusCode == 401 && auth && _refreshToken != null) {
      final refreshed = await _tryRefresh();
      if (refreshed) {
        final retry = await http.get(uri, headers: _headers(auth: true));
        return _parse(retry);
      }
    }
    return _parse(resp);
  }

  Future<Map<String, dynamic>> patch(
    String path,
    Map<String, dynamic> body, {
    bool auth = false,
  }) async {
    final uri = Uri.parse(baseUrl).resolve(path);
    final resp = await http.patch(
      uri,
      headers: _headers(auth: auth),
      body: jsonEncode(body),
    );
    if (resp.statusCode == 401 && auth && _refreshToken != null) {
      final refreshed = await _tryRefresh();
      if (refreshed) {
        final retry = await http.patch(
          uri,
          headers: _headers(auth: true),
          body: jsonEncode(body),
        );
        return _parse(retry);
      }
    }
    return _parse(resp);
  }

  Future<Map<String, dynamic>> login(String username, String password) async {
    return post('/api/v1/auth/login', {
      'username': username,
      'password': password,
    });
  }

  Future<Map<String, dynamic>> register(String username, String password) async {
    return post('/api/v1/auth/register', {
      'username': username,
      'password': password,
    });
  }

  Future<bool> _tryRefresh() async {
    try {
      final uri = Uri.parse(baseUrl).resolve('/api/v1/auth/refresh');
      final resp = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'refresh_token': _refreshToken}),
      );
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        _token = data['access_token'] as String;
        _refreshToken = data['refresh_token'] as String;
        await persistTokens();
        return true;
      }
    } catch (_) {}
    return false;
  }

  Map<String, dynamic> _parse(http.Response resp) {
    if (resp.statusCode >= 400) {
      throw ApiException(resp.statusCode, resp.body);
    }
    return jsonDecode(resp.body) as Map<String, dynamic>;
  }

  Map<String, dynamic> parseResponse(http.Response resp) {
    return _parse(resp);
  }
}

class ApiException implements Exception {
  final int statusCode;
  final String body;
  ApiException(this.statusCode, this.body);

  String get message {
    try {
      final data = jsonDecode(body) as Map<String, dynamic>;
      return data['error'] as String? ?? body;
    } catch (_) {
      return body;
    }
  }

  @override
  String toString() => 'ApiException($statusCode): $body';
}
