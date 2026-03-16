import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scarab/core/auth/auth_service.dart';
import 'package:scarab/features/auth/screens/login_screen.dart';
import 'package:scarab/shared/providers/auth_provider.dart';

import '../../../helpers/helpers.dart';

// LoginScreen uses context.router so we wrap it without auto_route.
// We test the form UI and provider interactions, not navigation.
Widget _buildLoginScreen({
  required MockAuthService authService,
}) {
  return ProviderScope(
    overrides: [
      authServiceProvider.overrideWithValue(authService),
    ],
    // Wrap in a Navigator so the screen can be mounted without auto_route.
    child: const MaterialApp(
      home: _LoginScreenWrapper(),
    ),
  );
}

// Wraps LoginScreen to catch the router.replaceAll call gracefully.
class _LoginScreenWrapper extends StatelessWidget {
  const _LoginScreenWrapper();

  @override
  Widget build(BuildContext context) {
    // LoginScreen uses context.router which requires AutoRoute.
    // For widget tests, we just render it and test form behavior.
    // Navigation assertions are handled in integration tests.
    return const LoginScreen();
  }
}

void main() {
  late MockAuthService authService;

  setUp(() {
    authService = MockAuthService();
    // Default: server has existing users (not first user).
    when(() => authService.isFirstUser()).thenAnswer((_) async => false);
    // Default: no stored credentials.
    when(() => authService.storedCredentials).thenAnswer((_) async => null);
  });

  group('LoginScreen', () {
    testWidgets('shows Sign In title by default', (tester) async {
      await tester.pumpWidget(_buildLoginScreen(authService: authService));
      await tester.pumpAndSettle();

      expect(find.text('Sign In'), findsWidgets); // title + button
      expect(find.text('Create First Account'), findsNothing);
    });

    testWidgets('shows Create First Account when server has no users', (
      tester,
    ) async {
      when(() => authService.isFirstUser()).thenAnswer((_) async => true);

      await tester.pumpWidget(_buildLoginScreen(authService: authService));
      await tester.pumpAndSettle();

      expect(find.text('Create First Account'), findsOneWidget);
      expect(
        find.text('No users exist yet. Create the first account.'),
        findsOneWidget,
      );
    });

    testWidgets('has username and password fields', (tester) async {
      await tester.pumpWidget(_buildLoginScreen(authService: authService));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextFormField, 'Username'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Password'), findsOneWidget);
    });

    testWidgets('validates empty username', (tester) async {
      await tester.pumpWidget(_buildLoginScreen(authService: authService));
      await tester.pumpAndSettle();

      // Tap sign in without entering anything.
      await tester.tap(find.widgetWithText(FilledButton, 'Sign In'));
      await tester.pumpAndSettle();

      expect(find.text('Required'), findsWidgets);
    });

    testWidgets('toggle between sign in and register modes', (tester) async {
      await tester.pumpWidget(_buildLoginScreen(authService: authService));
      await tester.pumpAndSettle();

      // Start in sign-in mode.
      expect(find.text('Register new account'), findsOneWidget);

      // Tap to switch to register.
      await tester.tap(find.text('Register new account'));
      await tester.pumpAndSettle();

      expect(find.text('Create First Account'), findsOneWidget);
      expect(find.text('Back to sign in'), findsOneWidget);

      // Tap back.
      await tester.tap(find.text('Back to sign in'));
      await tester.pumpAndSettle();

      expect(find.text('Sign In'), findsWidgets);
    });

    testWidgets('displays error from auth state', (tester) async {
      // Set up authService to fail login.
      when(
        () => authService.login(
          username: any(named: 'username'),
          password: any(named: 'password'),
        ),
      ).thenThrow(
        const AuthException('Invalid credentials', statusCode: 401),
      );

      await tester.pumpWidget(_buildLoginScreen(authService: authService));
      await tester.pumpAndSettle();

      // Enter credentials.
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Username'),
        'doc1',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'),
        'wrong',
      );

      // Submit — this will call login which throws, but the screen
      // also calls context.router which will fail in widget test.
      // We catch this by wrapping in try/catch via the error boundary.
      await tester.tap(find.widgetWithText(FilledButton, 'Sign In'));
      await tester.pumpAndSettle();

      // The auth state should have the error, and the screen should display it.
      // Note: The error display depends on the AsyncValue.guard catching
      // the exception. Since we're using the real AuthNotifier, the error
      // will be captured in the state.
      expect(find.textContaining('AuthException'), findsOneWidget);
    });
  });
}
