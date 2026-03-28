import 'package:auto_route/auto_route.dart';
import 'package:scarab/core/auth/auth_guard.dart';
import 'package:scarab/core/auth/auth_service.dart';
import 'package:scarab/core/routing/router.gr.dart';

// ignore: constant_identifier_names
const PatientShellTab = EmptyShellRoute('PatientShellTab');

@AutoRouterConfig()
class AppRouter extends RootStackRouter {
  AppRouter({required this.authService});

  final AuthService authService;

  late final _authGuard = AuthGuard(authService);

  @override
  List<AutoRoute> get routes => [
    AutoRoute(page: LoginRoute.page, path: '/login'),
    AutoRoute(
      page: PatientListHubRoute.page,
      path: '/',
      initial: true,
      guards: [_authGuard],
    ),
    AutoRoute(
      page: PatientShellRoute.page,
      path: '/patient/:patientId',
      guards: [_authGuard],
      children: [
        AutoRoute(
          page: PatientSummaryRoute.page,
          path: 'summary',
          initial: true,
        ),
        AutoRoute(page: ProblemListRoute.page, path: 'problems'),
        AutoRoute(page: MedicationListRoute.page, path: 'medications'),
        AutoRoute(page: AllergyListRoute.page, path: 'allergies'),
        AutoRoute(page: VitalsRoute.page, path: 'vitals'),
        AutoRoute(page: NotesListRoute.page, path: 'notes'),
      ],
    ),
    RedirectRoute(path: '*', redirectTo: '/'),
  ];
}
