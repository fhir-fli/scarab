import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scarab/core/auth/auth_service.dart';
import 'package:scarab/shared/providers/auth_provider.dart';

import '../../../helpers/helpers.dart';

void main() {
  late MockAuthService authService;

  setUp(() {
    authService = MockAuthService();
  });

  ProviderContainer buildContainer() {
    return createContainer(
      overrides: [
        authServiceProvider.overrideWithValue(authService),
      ],
    );
  }

  group('AuthNotifier', () {
    test('build() returns stored credentials', () async {
      when(() => authService.storedCredentials).thenAnswer(
        (_) async => const AuthCredentials(
          token: 'stored-jwt',
          username: 'doc1',
        ),
      );

      final container = buildContainer();
      final state = await container.read(authStateProvider.future);

      expect(state?.token, 'stored-jwt');
      expect(state?.username, 'doc1');
    });

    test('build() returns null when no stored credentials', () async {
      when(() => authService.storedCredentials).thenAnswer((_) async => null);

      final container = buildContainer();
      final state = await container.read(authStateProvider.future);

      expect(state, isNull);
    });

    test('login() updates state with credentials on success', () async {
      when(() => authService.storedCredentials).thenAnswer((_) async => null);
      when(
        () => authService.login(
          username: any(named: 'username'),
          password: any(named: 'password'),
        ),
      ).thenAnswer(
        (_) async => const AuthCredentials(
          token: 'new-jwt',
          username: 'doc1',
        ),
      );

      final container = buildContainer();
      // Wait for initial build.
      await container.read(authStateProvider.future);

      final notifier = container.read(authStateProvider.notifier);
      await notifier.login(username: 'doc1', password: 'pass');

      final state = container.read(authStateProvider);
      expect(state.value?.token, 'new-jwt');
    });

    test('login() sets error state on failure', () async {
      when(() => authService.storedCredentials).thenAnswer((_) async => null);
      when(
        () => authService.login(
          username: any(named: 'username'),
          password: any(named: 'password'),
        ),
      ).thenThrow(const AuthException('Login failed', statusCode: 401));

      final container = buildContainer();
      await container.read(authStateProvider.future);

      final notifier = container.read(authStateProvider.notifier);
      await notifier.login(username: 'doc1', password: 'wrong');

      final state = container.read(authStateProvider);
      expect(state.hasError, isTrue);
    });

    test('register() updates state with credentials on success', () async {
      when(() => authService.storedCredentials).thenAnswer((_) async => null);
      when(
        () => authService.register(
          username: any(named: 'username'),
          password: any(named: 'password'),
        ),
      ).thenAnswer(
        (_) async => const AuthCredentials(
          token: 'reg-jwt',
          username: 'newdoc',
        ),
      );

      final container = buildContainer();
      await container.read(authStateProvider.future);

      final notifier = container.read(authStateProvider.notifier);
      await notifier.register(username: 'newdoc', password: 'pass');

      final state = container.read(authStateProvider);
      expect(state.value?.token, 'reg-jwt');
      expect(state.value?.username, 'newdoc');
    });

    test('logout() sets state to null', () async {
      when(() => authService.storedCredentials).thenAnswer(
        (_) async => const AuthCredentials(
          token: 'jwt',
          username: 'doc1',
        ),
      );
      when(() => authService.logout()).thenAnswer((_) async {});

      final container = buildContainer();
      await container.read(authStateProvider.future);

      final notifier = container.read(authStateProvider.notifier);
      await notifier.logout();

      final state = container.read(authStateProvider);
      expect(state.value, isNull);
      verify(() => authService.logout()).called(1);
    });
  });
}
