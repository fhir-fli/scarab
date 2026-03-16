import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scarab/core/auth/auth_interceptor.dart';
import 'package:scarab/core/auth/auth_service.dart';
import 'package:scarab/core/fhir/fhir_client.dart';

/// The base URL of the fhirant server.
///
/// Override this provider to point at a different server.
final serverUrlProvider = Provider<Uri>(
  (ref) => Uri.parse('http://localhost:8080'),
);

final authServiceProvider = Provider<AuthService>((ref) {
  return AuthService(baseUrl: ref.watch(serverUrlProvider));
});

final fhirClientProvider = Provider<FhirClient>((ref) {
  final authService = ref.watch(authServiceProvider);
  final httpClient = AuthenticatedClient(authService: authService);
  return FhirClient(
    base: ref.watch(serverUrlProvider),
    httpClient: httpClient,
  );
});

/// Holds the current authentication state.
///
/// `null` means not authenticated (show login).
/// Non-null means the user is logged in.
final authStateProvider = AsyncNotifierProvider<AuthNotifier, AuthCredentials?>(
  AuthNotifier.new,
);

class AuthNotifier extends AsyncNotifier<AuthCredentials?> {
  @override
  Future<AuthCredentials?> build() async {
    return ref.read(authServiceProvider).storedCredentials;
  }

  Future<void> login({
    required String username,
    required String password,
  }) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref
          .read(authServiceProvider)
          .login(
            username: username,
            password: password,
          ),
    );
  }

  Future<void> register({
    required String username,
    required String password,
  }) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref
          .read(authServiceProvider)
          .register(
            username: username,
            password: password,
          ),
    );
  }

  Future<void> logout() async {
    await ref.read(authServiceProvider).logout();
    state = const AsyncData(null);
  }
}
