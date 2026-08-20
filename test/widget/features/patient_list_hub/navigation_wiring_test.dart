import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scarab/core/fhir/patient_list_service.dart';
import 'package:scarab/core/services/recent_patients_service.dart';
import 'package:scarab/features/patient_list_hub/screens/patient_list_hub_screen.dart';
import 'package:scarab/shared/providers/auth_provider.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';
import 'package:scarab/shared/widgets/patient_row.dart';

import '../../../helpers/helpers.dart';

class MockPatientListService extends Mock implements PatientListService {}

Widget _buildHub({
  List<FhirList> lists = const [],
  RecentPatientsService? recentService,
  MockPatientListService? listService,
  MockFhirClient? fhirClient,
  NavigationLog? navLog,
}) {
  final mockListService = listService ?? MockPatientListService();
  final mockFhirClient = fhirClient ?? MockFhirClient();

  when(
    () => mockListService.fetchLists(
      practitionerId: any(named: 'practitionerId'),
    ),
  ).thenAnswer((_) async => lists);

  return ProviderScope(
    overrides: [
      patientListServiceProvider.overrideWithValue(mockListService),
      fhirClientProvider.overrideWithValue(mockFhirClient),
      if (recentService != null)
        recentPatientsServiceProvider.overrideWithValue(recentService),
      if (navLog != null) navigationLogProvider.overrideWithValue(navLog),
    ],
    child: const MaterialApp(
      home: PatientListHubScreen(),
    ),
  );
}

void main() {
  group('Navigation wiring', () {
    late MockFhirClient fhirClient;
    late MockPatientListService listService;

    setUp(() {
      fhirClient = MockFhirClient();
      listService = MockPatientListService();
      registerFallbackValues();
    });

    group('search results', () {
      testWidgets('tap navigates to patient chart', (tester) async {
        final patient = buildPatient(id: 'p1', family: 'Smith');
        final bundle = buildBundle([patient]);
        final navLog = NavigationLog();

        when(
          () => fhirClient.search(
            resourceType: any(named: 'resourceType'),
            parameters: any(named: 'parameters'),
          ),
        ).thenAnswer((_) async => bundle);

        await tester.pumpWidget(
          _buildHub(
            fhirClient: fhirClient,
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
        final bundle = buildBundle([patient]);
        final list = buildFhirList(
          id: 'l1',
          title: 'My List',
          patientIds: [],
        );

        when(
          () => fhirClient.search(
            resourceType: any(named: 'resourceType'),
            parameters: any(named: 'parameters'),
          ),
        ).thenAnswer((_) async => bundle);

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
            fhirClient: fhirClient,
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
          family: 'Doe',
          given: 'Jane',
          mrn: 'MR-001',
        );

        when(
          () => fhirClient.read(resourceType: 'Patient', id: 'p1'),
        ).thenAnswer((_) async => patient);

        await tester.pumpWidget(
          _buildHub(
            lists: [
              buildFhirList(id: 'l1', title: 'My List', patientIds: ['p1']),
            ],
            fhirClient: fhirClient,
            listService: listService,
          ),
        );
        await tester.pumpAndSettle();

        // Should show resolved patient name, not raw 'Patient/p1'.
        expect(find.text('Patient/p1'), findsNothing);
        expect(find.byType(PatientRow), findsOneWidget);
      });

      testWidgets('tap navigates to patient chart', (tester) async {
        final patient = buildPatient(id: 'p1', family: 'Doe');
        final navLog = NavigationLog();

        when(
          () => fhirClient.read(resourceType: 'Patient', id: 'p1'),
        ).thenAnswer((_) async => patient);

        await tester.pumpWidget(
          _buildHub(
            lists: [
              buildFhirList(id: 'l1', title: 'My List', patientIds: ['p1']),
            ],
            fhirClient: fhirClient,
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
        final patient = buildPatient(id: 'p1', family: 'Doe', given: 'Jane');

        when(
          () => fhirClient.read(resourceType: 'Patient', id: 'p1'),
        ).thenAnswer((_) async => patient);

        await tester.pumpWidget(
          _buildHub(
            recentService: recentService,
            fhirClient: fhirClient,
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
        final patient = buildPatient(id: 'p1', family: 'Doe');
        final navLog = NavigationLog();

        when(
          () => fhirClient.read(resourceType: 'Patient', id: 'p1'),
        ).thenAnswer((_) async => patient);

        await tester.pumpWidget(
          _buildHub(
            recentService: recentService,
            fhirClient: fhirClient,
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
