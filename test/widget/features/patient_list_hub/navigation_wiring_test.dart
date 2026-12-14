import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scarab/core/fhir/patient_list_service.dart';
import 'package:scarab/core/security/access.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/services/recent_patients_service.dart';
import 'package:scarab/features/patient_list_hub/screens/patient_list_hub_screen.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';
import 'package:scarab/shared/providers/store_provider.dart';
import 'package:scarab/shared/widgets/patient_row.dart';

import '../../../helpers/helpers.dart';

class MockPatientListService extends Mock implements PatientListService {}

Widget _buildHub({
  List<FhirList> lists = const [],
  RecentPatientsService? recentService,
  MockPatientListService? listService,
  MockFhirStore? store,
  NavigationLog? navLog,
}) {
  final mockListService = listService ?? MockPatientListService();
  final mockStore = store ?? MockFhirStore();
  // A clinician's store: the search is allowed, so it is logged.
  when(
    () => mockStore.allows(Interaction.search, 'Patient'),
  ).thenReturn(true);

  when(
    () => mockListService.fetchLists(
      practitionerId: any(named: 'practitionerId'),
    ),
  ).thenAnswer((_) async => lists);

  return ProviderScope(
    overrides: [
      patientListServiceProvider.overrideWithValue(mockListService),
      currentPractitionerIdProvider.overrideWithValue('pr1'),
      fhirStoreProvider.overrideWithValue(mockStore),
      chartLogProvider.overrideWithValue(RecordingChartLog()),
      if (recentService != null)
        recentPatientsServiceProvider.overrideWithValue(recentService),
      if (navLog != null) navigationLogProvider.overrideWithValue(navLog),
    ],
    child: MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const PatientListHubScreen(),
    ),
  );
}

void main() {
  group('Navigation wiring', () {
    late MockFhirStore store;
    late MockPatientListService listService;

    setUp(() {
      store = MockFhirStore();
      listService = MockPatientListService();
      registerFallbackValues();
    });

    group('search results', () {
      testWidgets('tap navigates to patient chart', (tester) async {
        final patient = buildPatient(id: 'p1', family: 'Smith');
        final navLog = NavigationLog();

        when(
          () => store.search(
            resourceType: any(named: 'resourceType'),
            parameters: any(named: 'parameters'),
            sort: any(named: 'sort'),
            count: any(named: 'count'),
          ),
        ).thenAnswer((_) async => [patient]);

        await tester.pumpWidget(
          _buildHub(
            store: store,
            listService: listService,
            navLog: navLog,
          ),
        );
        await tester.pumpAndSettle();

        // Type search query.
        await tester.enterText(find.byType(TextField), 'Smith');
        await tester.pumpAndSettle();

        // Tap search result (displayName is 'Jane Smith').
        await tester.tap(find.text('Jane Smith').first);
        await tester.pumpAndSettle();

        expect(navLog.pushedPatientIds, contains('p1'));
      });

      testWidgets('add-to-list button adds patient to selected list', (
        tester,
      ) async {
        final patient = buildPatient(id: 'p1', family: 'Smith');
        final list = buildFhirList(
          id: 'l1',
          title: 'My List',
          patientIds: [],
        );

        when(
          () => store.search(
            resourceType: any(named: 'resourceType'),
            parameters: any(named: 'parameters'),
            sort: any(named: 'sort'),
            count: any(named: 'count'),
          ),
        ).thenAnswer((_) async => [patient]);

        when(
          () => listService.fetchLists(
            practitionerId: any(named: 'practitionerId'),
          ),
        ).thenAnswer((_) async => [list]);

        when(
          () => listService.addPatientToList(
            listId: any(named: 'listId'),
            patientId: any(named: 'patientId'),
          ),
        ).thenAnswer(
          (_) async =>
              buildFhirList(id: 'l1', title: 'My List', patientIds: ['p1']),
        );

        await tester.pumpWidget(
          _buildHub(
            lists: [list],
            store: store,
            listService: listService,
          ),
        );
        await tester.pumpAndSettle();

        // Type search query.
        await tester.enterText(find.byType(TextField), 'Smith');
        await tester.pumpAndSettle();

        // Tap add-to-list button.
        await tester.tap(find.byIcon(Icons.playlist_add).first);
        await tester.pumpAndSettle();

        verify(
          () => listService.addPatientToList(
            listId: 'l1',
            patientId: 'p1',
          ),
        ).called(1);
      });
    });

    group('list entries', () {
      testWidgets('resolves patient reference and shows PatientRow', (
        tester,
      ) async {
        final patient = buildPatient(
          id: 'p1',
          mrn: 'MR-001',
        );

        when(
          () => store.read(resourceType: 'Patient', id: 'p1'),
        ).thenAnswer((_) async => patient);

        await tester.pumpWidget(
          _buildHub(
            lists: [
              buildFhirList(id: 'l1', title: 'My List', patientIds: ['p1']),
            ],
            store: store,
            listService: listService,
          ),
        );
        await tester.pumpAndSettle();

        // Should show resolved patient name, not raw 'Patient/p1'.
        expect(find.text('Patient/p1'), findsNothing);
        expect(find.byType(PatientRow), findsOneWidget);
      });

      testWidgets('tap navigates to patient chart', (tester) async {
        final patient = buildPatient(id: 'p1');
        final navLog = NavigationLog();

        when(
          () => store.read(resourceType: 'Patient', id: 'p1'),
        ).thenAnswer((_) async => patient);

        await tester.pumpWidget(
          _buildHub(
            lists: [
              buildFhirList(id: 'l1', title: 'My List', patientIds: ['p1']),
            ],
            store: store,
            listService: listService,
            navLog: navLog,
          ),
        );
        await tester.pumpAndSettle();

        // Tap on the patient row.
        await tester.tap(find.byType(PatientRow).first);
        await tester.pumpAndSettle();

        expect(navLog.pushedPatientIds, contains('p1'));
      });
    });

    group('recent patients', () {
      testWidgets('resolves patient and shows PatientRow', (tester) async {
        final recentService = RecentPatientsService()..addRecent('p1');
        final patient = buildPatient(id: 'p1');

        when(
          () => store.read(resourceType: 'Patient', id: 'p1'),
        ).thenAnswer((_) async => patient);

        await tester.pumpWidget(
          _buildHub(
            recentService: recentService,
            store: store,
            listService: listService,
          ),
        );
        await tester.pumpAndSettle();

        // Navigate to recent view — tap Recent in the sidebar.
        final recentTile = find.text('Recent');
        if (recentTile.evaluate().isNotEmpty) {
          await tester.tap(recentTile);
          await tester.pumpAndSettle();
        }

        // Should show resolved patient name, not 'Patient/p1'.
        expect(find.text('Patient/p1'), findsNothing);
        expect(find.byType(PatientRow), findsOneWidget);
      });

      testWidgets('tap navigates to patient chart', (tester) async {
        final recentService = RecentPatientsService()..addRecent('p1');
        final patient = buildPatient(id: 'p1');
        final navLog = NavigationLog();

        when(
          () => store.read(resourceType: 'Patient', id: 'p1'),
        ).thenAnswer((_) async => patient);

        await tester.pumpWidget(
          _buildHub(
            recentService: recentService,
            store: store,
            listService: listService,
            navLog: navLog,
          ),
        );
        await tester.pumpAndSettle();

        // Navigate to recent view.
        final recentTile = find.text('Recent');
        if (recentTile.evaluate().isNotEmpty) {
          await tester.tap(recentTile);
          await tester.pumpAndSettle();
        }

        await tester.tap(find.byType(PatientRow).first);
        await tester.pumpAndSettle();

        expect(navLog.pushedPatientIds, contains('p1'));
      });
    });
  });
}
