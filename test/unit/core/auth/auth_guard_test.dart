import 'package:auto_route/auto_route.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scarab/core/auth/auth_guard.dart';
import 'package:scarab/core/auth/auth_service.dart';

import '../../../helpers/helpers.dart';

class _MockResolver extends Mock implements NavigationResolver {}

class _MockRouter extends Mock implements StackRouter {}

class _FakePageRouteInfo extends Fake implements PageRouteInfo<dynamic> {}

void main() {
  setUpAll(() {
    registerFallbackValue(_FakePageRouteInfo());
  });

  late MockFlutterSecureStorage storage;
  late AuthService authService;
  late _MockResolver resolver;
  late _MockRouter router;

  setUp(() {
    storage = MockFlutterSecureStorage();
    authService = AuthService(
      storage: storage,
      baseUrl: Uri.parse('http://localhost:8080'),
    );
    resolver = _MockResolver();
    router = _MockRouter();
    when(() => resolver.next(any())).thenReturn(null);
    when(() => router.push<Object?>(any())).thenAnswer((_) async => null);
  });

  test('a signed-in user is let through', () async {
    when(
      () => storage.read(key: any(named: 'key')),
    ).thenAnswer((_) async => 'stored');

    AuthGuard(authService).onNavigation(resolver, router);
    await Future<void>.delayed(Duration.zero);

    verify(() => resolver.next()).called(1);
    verifyNever(() => router.push<Object?>(any()));
  });

  test('no stored credentials sends the user to login', () async {
    when(
      () => storage.read(key: any(named: 'key')),
    ).thenAnswer((_) async => null);

    AuthGuard(authService).onNavigation(resolver, router);
    await Future<void>.delayed(Duration.zero);

    verify(() => router.push<Object?>(any())).called(1);
    verify(() => resolver.next(false)).called(1);
  });

  test(
    'secure storage throwing sends the user to login, and does not hang',
    () async {
      // Reading secure storage fails for real: a keystore can go away after an
      // OS upgrade or a restore onto new hardware. Before this was handled the
      // throw escaped onNavigation, which cannot return a Future and so has
      // nothing to catch it — no resolver call was ever made and the app sat on
      // a blank screen with no error shown.
      when(
        () => storage.read(key: any(named: 'key')),
      ).thenThrow(Exception('keystore unavailable'));

      AuthGuard(authService).onNavigation(resolver, router);
      await Future<void>.delayed(Duration.zero);

      verify(() => resolver.next(false)).called(1);
      verify(() => router.push<Object?>(any())).called(1);
      verifyNever(() => resolver.next());
    },
  );
}
