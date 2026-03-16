import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scarab/core/auth/auth_interceptor.dart';
import 'package:scarab/core/auth/auth_service.dart';

import '../../../helpers/helpers.dart';

void main() {
  late MockAuthService authService;

  setUp(() {
    authService = MockAuthService();
  });

  group('AuthenticatedClient', () {
    test('attaches Bearer token when credentials exist', () async {
      when(() => authService.storedCredentials).thenAnswer(
        (_) async => const AuthCredentials(
          token: 'my-jwt',
          username: 'doc1',
        ),
      );

      final inner = MockClient((request) async {
        expect(request.headers['Authorization'], 'Bearer my-jwt');
        return http.Response('{"ok": true}', 200);
      });

      final client = AuthenticatedClient(
        authService: authService,
        inner: inner,
      );

      await client.get(Uri.parse('http://localhost:8080/Patient'));
    });

    test('sets Content-Type and Accept to application/fhir+json', () async {
      when(() => authService.storedCredentials).thenAnswer((_) async => null);

      final inner = MockClient((request) async {
        expect(request.headers['Content-Type'], 'application/fhir+json');
        expect(request.headers['Accept'], 'application/fhir+json');
        return http.Response('{}', 200);
      });

      final client = AuthenticatedClient(
        authService: authService,
        inner: inner,
      );

      await client.get(Uri.parse('http://localhost:8080/Patient'));
    });

    test('does not set Authorization when no credentials', () async {
      when(() => authService.storedCredentials).thenAnswer((_) async => null);

      final inner = MockClient((request) async {
        expect(request.headers.containsKey('Authorization'), isFalse);
        return http.Response('{}', 200);
      });

      final client = AuthenticatedClient(
        authService: authService,
        inner: inner,
      );

      await client.get(Uri.parse('http://localhost:8080/Patient'));
    });

    test('calls authService.logout on 401 response', () async {
      when(() => authService.storedCredentials).thenAnswer(
        (_) async => const AuthCredentials(
          token: 'expired-jwt',
          username: 'doc1',
        ),
      );
      when(() => authService.logout()).thenAnswer((_) async {});

      final inner = MockClient((request) async {
        return http.Response('{"error": "unauthorized"}', 401);
      });

      final client = AuthenticatedClient(
        authService: authService,
        inner: inner,
      );

      await client.get(Uri.parse('http://localhost:8080/Patient'));

      verify(() => authService.logout()).called(1);
    });

    test('does not call logout on non-401 responses', () async {
      when(() => authService.storedCredentials).thenAnswer(
        (_) async => const AuthCredentials(
          token: 'my-jwt',
          username: 'doc1',
        ),
      );

      final inner = MockClient((request) async {
        return http.Response('{}', 200);
      });

      final client = AuthenticatedClient(
        authService: authService,
        inner: inner,
      );

      await client.get(Uri.parse('http://localhost:8080/Patient'));

      verifyNever(() => authService.logout());
    });

    test('does not overwrite existing Content-Type header', () async {
      when(() => authService.storedCredentials).thenAnswer((_) async => null);

      final inner = MockClient((request) async {
        expect(request.headers['Content-Type'], 'application/json');
        return http.Response('{}', 200);
      });

      final client = AuthenticatedClient(
        authService: authService,
        inner: inner,
      );

      await client.post(
        Uri.parse('http://localhost:8080/auth/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'username': 'doc1'}),
      );
    });
  });
}
