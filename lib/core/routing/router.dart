import 'package:auto_route/auto_route.dart';
import 'package:scarab/core/routing/router.gr.dart';

// ignore: constant_identifier_names
const PatientShellTab = EmptyShellRoute('PatientShellTab');

/// The routes of a signed-in session. A new router is made at every
/// sign-in (`app.dart`), and no route exists while the app is locked, so
/// none needs a guard.
@AutoRouterConfig()
class AppRouter extends RootStackRouter {
  @override
  List<AutoRoute> get routes => [
    AutoRoute(
      page: PatientListHubRoute.page,
      path: '/',
      initial: true,
    ),
    AutoRoute(
      page: PatientShellRoute.page,
      path: '/patient/:patientId',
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
