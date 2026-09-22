import 'package:auto_route/auto_route.dart';
import 'package:scarab/core/auth/auth_service.dart';
import 'package:scarab/core/routing/router.gr.dart';

class AuthGuard extends AutoRouteGuard {
  AuthGuard(this._authService);

  final AuthService _authService;

  // The signature is fixed by AutoRouteGuard, so this cannot return a Future
  // and nothing can await it. That makes the try/catch load-bearing: an
  // uncaught throw here never reaches a resolver call, and navigation simply
  // never resolves — the app sits on a blank screen with no error.
  @override
  // ignore: avoid_void_async
  void onNavigation(NavigationResolver resolver, StackRouter router) async {
    AuthCredentials? credentials;
    try {
      credentials = await _authService.storedCredentials;
    } on Object catch (_) {
      // Reading secure storage fails for real on devices whose keystore has
      // gone away, after an OS upgrade or a restore onto new hardware. Treat
      // it as not signed in: it must never open the chart, and it must never
      // hang.
      credentials = null;
    }

    if (credentials != null) {
      resolver.next();
      return;
    }
    await router.push(const LoginRoute());
    resolver.next(false);
  }
}
