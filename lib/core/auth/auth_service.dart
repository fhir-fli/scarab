import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class AuthCredentials {
  const AuthCredentials({
    required this.token,
    required this.username,
    this.refreshToken,
    this.role,
    this.scopes = const [],
  });

  factory AuthCredentials.fromJson(Map<String, dynamic> json) {
    return AuthCredentials(
      token: json['token'] as String,
      username: json['username'] as String,
      refreshToken: json['refresh_token'] as String?,
      role: json['role'] as String?,
      scopes:
          (json['scopes'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList() ??
          const [],
    );
  }

  final String token;
  final String username;
  final String? refreshToken;
  final String? role;
  final List<String> scopes;
}

class AuthService {
  AuthService({
    required this.baseUrl,
    http.Client? httpClient,
    FlutterSecureStorage? storage,
  }) : _httpClient = httpClient ?? http.Client(),
       _storage = storage ?? const FlutterSecureStorage();

  final Uri baseUrl;
  final http.Client _httpClient;
  final FlutterSecureStorage _storage;

  static const _tokenKey = 'scarab_jwt';
  static const _refreshTokenKey = 'scarab_refresh_token';
  static const _usernameKey = 'scarab_username';

  AuthCredentials? _cached;

  Future<AuthCredentials?> get storedCredentials async {
    if (_cached != null) return _cached;
    final token = await _storage.read(key: _tokenKey);
    final username = await _storage.read(key: _usernameKey);
    if (token == null || username == null) return null;
    final refreshToken = await _storage.read(key: _refreshTokenKey);
    return _cached = AuthCredentials(
      token: token,
      username: username,
      refreshToken: refreshToken,
    );
  }

  Future<AuthCredentials> login({
    required String username,
    required String password,
  }) async {
    final response = await _httpClient.post(
      baseUrl.replace(path: '${baseUrl.path}/auth/login'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'username': username, 'password': password}),
    );
    return _credentialsFrom(response, what: 'Login', ok: const {200});
  }

  Future<AuthCredentials> register({
    required String username,
    required String password,
  }) async {
    final response = await _httpClient.post(
      baseUrl.replace(path: '${baseUrl.path}/auth/register'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'username': username, 'password': password}),
    );
    return _credentialsFrom(
      response,
      what: 'Registration',
      ok: const {200, 201},
    );
  }

  /// The credentials an auth endpoint answered with, persisted; an
  /// [AuthException] for any status outside [ok]. Login and register each
  /// carried this until 2026-10-01.
  Future<AuthCredentials> _credentialsFrom(
    http.Response response, {
    required String what,
    required Set<int> ok,
  }) async {
    if (!ok.contains(response.statusCode)) {
      throw AuthException(
        '$what failed: ${response.statusCode}',
        statusCode: response.statusCode,
      );
    }
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final credentials = AuthCredentials.fromJson(json);
    await _persistCredentials(credentials);
    return credentials;
  }

  /// Check whether the server has zero users (first-user bootstrap).
  Future<bool> isFirstUser() async {
    try {
      final response = await _httpClient.get(
        baseUrl.replace(path: '${baseUrl.path}/auth/status'),
      );
      if (response.statusCode == 200) {
        final json = jsonDecode(response.body) as Map<String, dynamic>;
        return json['firstUser'] == true;
      }
    } on Exception catch (_) {
      // A failed request or a body that is not JSON: assume not first user.
    }
    return false;
  }

  Future<void> logout() async {
    _cached = null;
    await _storage.delete(key: _tokenKey);
    await _storage.delete(key: _refreshTokenKey);
    await _storage.delete(key: _usernameKey);
  }

  Future<void> _persistCredentials(AuthCredentials credentials) async {
    _cached = credentials;
    await _storage.write(key: _tokenKey, value: credentials.token);
    if (credentials.refreshToken != null) {
      await _storage.write(
        key: _refreshTokenKey,
        value: credentials.refreshToken,
      );
    }
    await _storage.write(key: _usernameKey, value: credentials.username);
  }
}

class AuthException implements Exception {
  const AuthException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => 'AuthException: $message';
}
