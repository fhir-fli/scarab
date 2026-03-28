import 'package:auto_route/auto_route.dart';
import 'package:scarab/core/auth/auth_service.dart';
import 'package:scarab/core/routing/router.gr.dart';

class AuthGuard extends AutoRouteGuard {
  AuthGuard(this._authService);

  final AuthService _authService;

  @override
  void onNavigation(NavigationResolver resolver, StackRouter router) async {
    final credentials = await _authService.storedCredentials;
    if (credentials != null) {
      resolver.next();
    } else {
      await router.push(const LoginRoute());
      resolver.next(false);
    }
  }
}
