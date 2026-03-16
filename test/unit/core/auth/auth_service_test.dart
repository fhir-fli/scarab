import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scarab/core/auth/auth_service.dart';

import '../../../helpers/helpers.dart';

void main() {
  late MockFlutterSecureStorage storage;
  late AuthService authService;
  final baseUrl = Uri.parse('http://localhost:8080');

  setUp(() {
    storage = MockFlutterSecureStorage();
    // Default storage stubs — nothing stored.
    when(
      () => storage.read(key: any(named: 'key')),
    ).thenAnswer((_) async => null);
    when(
      () => storage.write(
        key: any(named: 'key'),
        value: any(named: 'value'),
      ),
    ).thenAnswer((_) async {});
    when(() => storage.delete(key: any(named: 'key'))).thenAnswer((_) async {});
  });

  group('AuthCredentials', () {
    test('fromJson parses token, username, role, and scopes', () {
      final creds = AuthCredentials.fromJson({
        'token': 'jwt-abc',
        'username': 'doc1',
        'role': 'admin',
        'scopes': ['read', 'write'],
      });

      expect(creds.token, 'jwt-abc');
      expect(creds.username, 'doc1');
      expect(creds.role, 'admin');
      expect(creds.scopes, ['read', 'write']);
    });

    test('fromJson handles missing optional fields', () {
      final creds = AuthCredentials.fromJson({
        'token': 'jwt-abc',
        'username': 'doc1',
      });

      expect(creds.role, isNull);
      expect(creds.scopes, isEmpty);
    });
  });

  group('login', () {
    test('returns credentials on 200', () async {
      final httpClient = fakeHttpClient({
        '/auth/login': (req) async {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          expect(body['username'], 'doc1');
          expect(body['password'], 'pass123');
          return jsonResponse({
            'token': 'jwt-xyz',
            'refresh_token': 'refresh-xyz',
            'username': 'doc1',
          });
        },
      });

      authService = AuthService(
        baseUrl: baseUrl,
        httpClient: httpClient,
        storage: storage,
      );

      final creds = await authService.login(
        username: 'doc1',
        password: 'pass123',
      );

      expect(creds.token, 'jwt-xyz');
      expect(creds.refreshToken, 'refresh-xyz');
      expect(creds.username, 'doc1');
    });

    test('persists credentials to secure storage', () async {
      final httpClient = fakeHttpClient({
        '/auth/login': (_) async => jsonResponse({
          'token': 'jwt-xyz',
          'refresh_token': 'refresh-xyz',
          'username': 'doc1',
        }),
      });

      authService = AuthService(
        baseUrl: baseUrl,
        httpClient: httpClient,
        storage: storage,
      );

      await authService.login(username: 'doc1', password: 'pass123');

      verify(
        () => storage.write(key: 'scarab_jwt', value: 'jwt-xyz'),
      ).called(1);
      verify(
        () => storage.write(key: 'scarab_refresh_token', value: 'refresh-xyz'),
      ).called(1);
      verify(
        () => storage.write(key: 'scarab_username', value: 'doc1'),
      ).called(1);
    });

    test('throws AuthException on non-200 response', () async {
      final httpClient = fakeHttpClient({
        '/auth/login': (_) async => jsonResponse(
          {'error': 'bad credentials'},
          statusCode: 401,
        ),
      });

      authService = AuthService(
        baseUrl: baseUrl,
        httpClient: httpClient,
        storage: storage,
      );

      expect(
        () => authService.login(username: 'doc1', password: 'wrong'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.statusCode,
            'statusCode',
            401,
          ),
        ),
      );
    });
  });

  group('register', () {
    test('returns credentials on 200', () async {
      final httpClient = fakeHttpClient({
        '/auth/register': (_) async => jsonResponse({
          'token': 'jwt-new',
          'username': 'newdoc',
        }),
      });

      authService = AuthService(
        baseUrl: baseUrl,
        httpClient: httpClient,
        storage: storage,
      );

      final creds = await authService.register(
        username: 'newdoc',
        password: 'pass',
      );

      expect(creds.token, 'jwt-new');
      expect(creds.username, 'newdoc');
    });

    test('accepts 201 as success', () async {
      final httpClient = fakeHttpClient({
        '/auth/register': (_) async => jsonResponse(
          {'token': 'jwt-new', 'username': 'newdoc'},
          statusCode: 201,
        ),
      });

      authService = AuthService(
        baseUrl: baseUrl,
        httpClient: httpClient,
        storage: storage,
      );

      final creds = await authService.register(
        username: 'newdoc',
        password: 'pass',
      );

      expect(creds.token, 'jwt-new');
    });

    test('throws AuthException on failure', () async {
      final httpClient = fakeHttpClient({
        '/auth/register': (_) async => jsonResponse(
          {'error': 'username taken'},
          statusCode: 409,
        ),
      });

      authService = AuthService(
        baseUrl: baseUrl,
        httpClient: httpClient,
        storage: storage,
      );

      expect(
        () => authService.register(username: 'taken', password: 'pass'),
        throwsA(isA<AuthException>()),
      );
    });
  });

  group('isFirstUser', () {
    test('returns true when firstUser is true', () async {
      final httpClient = fakeHttpClient({
        '/auth/status': (_) async => jsonResponse({'firstUser': true}),
      });

      authService = AuthService(
        baseUrl: baseUrl,
        httpClient: httpClient,
        storage: storage,
      );

      expect(await authService.isFirstUser(), isTrue);
    });

    test('returns false when firstUser is false', () async {
      final httpClient = fakeHttpClient({
        '/auth/status': (_) async => jsonResponse({'firstUser': false}),
      });

      authService = AuthService(
        baseUrl: baseUrl,
        httpClient: httpClient,
        storage: storage,
      );

      expect(await authService.isFirstUser(), isFalse);
    });

    test('returns false when endpoint fails', () async {
      final httpClient = fakeHttpClient({
        '/auth/status': (_) async =>
            jsonResponse({'error': 'not found'}, statusCode: 404),
      });

      authService = AuthService(
        baseUrl: baseUrl,
        httpClient: httpClient,
        storage: storage,
      );

      expect(await authService.isFirstUser(), isFalse);
    });
  });

  group('storedCredentials', () {
    test('returns null when nothing stored', () async {
      authService = AuthService(
        baseUrl: baseUrl,
        storage: storage,
      );

      expect(await authService.storedCredentials, isNull);
    });

    test('returns credentials from secure storage', () async {
      when(
        () => storage.read(key: 'scarab_jwt'),
      ).thenAnswer((_) async => 'stored-jwt');
      when(
        () => storage.read(key: 'scarab_username'),
      ).thenAnswer((_) async => 'stored-user');

      authService = AuthService(
        baseUrl: baseUrl,
        storage: storage,
      );

      final creds = await authService.storedCredentials;

      expect(creds?.token, 'stored-jwt');
      expect(creds?.username, 'stored-user');
    });

    test('caches credentials after first read', () async {
      when(
        () => storage.read(key: 'scarab_jwt'),
      ).thenAnswer((_) async => 'stored-jwt');
      when(
        () => storage.read(key: 'scarab_username'),
      ).thenAnswer((_) async => 'stored-user');

      authService = AuthService(
        baseUrl: baseUrl,
        storage: storage,
      );

      await authService.storedCredentials;
      await authService.storedCredentials;

      // Storage should only be read once due to caching.
      verify(() => storage.read(key: 'scarab_jwt')).called(1);
    });
  });

  group('logout', () {
    test('clears stored credentials', () async {
      final httpClient = fakeHttpClient({
        '/auth/login': (_) async => jsonResponse({
          'token': 'jwt-xyz',
          'username': 'doc1',
        }),
      });

      authService = AuthService(
        baseUrl: baseUrl,
        httpClient: httpClient,
        storage: storage,
      );

      // Login first to populate cache.
      await authService.login(username: 'doc1', password: 'pass');

      await authService.logout();

      verify(() => storage.delete(key: 'scarab_jwt')).called(1);
      verify(() => storage.delete(key: 'scarab_username')).called(1);
    });

    test('clears cached credentials so next read returns null', () async {
      when(
        () => storage.read(key: 'scarab_jwt'),
      ).thenAnswer((_) async => 'stored-jwt');
      when(
        () => storage.read(key: 'scarab_username'),
      ).thenAnswer((_) async => 'stored-user');

      authService = AuthService(
        baseUrl: baseUrl,
        storage: storage,
      );

      // Populate cache.
      final before = await authService.storedCredentials;
      expect(before, isNotNull);

      await authService.logout();

      // After logout, storage returns null.
      when(
        () => storage.read(key: any(named: 'key')),
      ).thenAnswer((_) async => null);

      final after = await authService.storedCredentials;
      expect(after, isNull);
    });
  });
}
