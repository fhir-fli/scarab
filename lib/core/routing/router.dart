import 'package:auto_route/auto_route.dart';
import 'package:scarab/core/routing/router.gr.dart';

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
    // The chart (the-tinkering visit-v44): one page per menu section.
    AutoRoute(
      page: ChartRoute.page,
      path: '/patient/:patientId',
      children: [
        AutoRoute(page: OverviewRoute.page, path: 'overview', initial: true),
        AutoRoute(page: HistoryRoute.page, path: 'history'),
        AutoRoute(page: MedicinesRoute.page, path: 'meds'),
        AutoRoute(page: NotesRoute.page, path: 'notes'),
        AutoRoute(page: ProceduresRoute.page, path: 'procedures'),
        AutoRoute(page: OrdersRoute.page, path: 'orders'),
        AutoRoute(page: DemographicsRoute.page, path: 'demographics'),
        // Reached from the banner's allergy button, not from the menu.
        AutoRoute(page: AllergiesRoute.page, path: 'allergies'),
        // Studies, or one of its groups: studies, labs, micro, path,
        // imaging, tracings.
        AutoRoute(page: StudiesRoute.page, path: 'studies/:section'),
        AutoRoute(page: NotBuiltRoute.page, path: ':section'),
      ],
    ),
    RedirectRoute(path: '*', redirectTo: '/'),
  ];
}
