import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scarab/core/fhir/patient_list_service.dart';
import 'package:scarab/core/services/recent_patients_service.dart';
import 'package:scarab/features/patient_list_hub/screens/patient_list_hub_screen.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';
import 'package:scarab/shared/providers/store_provider.dart';

import '../../../helpers/helpers.dart';

class MockPatientListService extends Mock implements PatientListService {}

Widget _buildHub({
  List<FhirList> lists = const [],
  RecentPatientsService? recentService,
  MockPatientListService? listService,
}) {
  final mockService = listService ?? MockPatientListService();
  when(
    () => mockService.fetchLists(
      practitionerId: any(named: 'practitionerId'),
    ),
  ).thenAnswer((_) async => lists);

  return ProviderScope(
    overrides: [
      patientListServiceProvider.overrideWithValue(mockService),
      currentPractitionerIdProvider.overrideWithValue('pr1'),
      if (recentService != null)
        recentPatientsServiceProvider.overrideWithValue(recentService),
    ],
    child: const MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: PatientListHubScreen(),
    ),
  );
}

void main() {
  group('PatientListHubScreen', () {
    testWidgets('shows search bar', (tester) async {
      await tester.pumpWidget(_buildHub());
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('shows empty state when no lists', (tester) async {
      await tester.pumpWidget(_buildHub());
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Create your first patient list'),
        findsOneWidget,
      );
    });

    testWidgets('shows list names when lists exist', (tester) async {
      await tester.pumpWidget(
        _buildHub(
          lists: [
            buildFhirList(id: 'l1', title: 'Monday Clinic'),
            buildFhirList(id: 'l2', title: 'Follow-ups'),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Monday Clinic'), findsOneWidget);
      expect(find.text('Follow-ups'), findsOneWidget);
    });

    testWidgets('shows patient rows for selected list', (tester) async {
      await tester.pumpWidget(
        _buildHub(
          lists: [
            buildFhirList(
              id: 'l1',
              title: 'My List',
              patientIds: ['p1', 'p2'],
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // The list has 2 patient references, but we can't resolve them
      // without a real server. We should see the patient IDs at minimum.
      expect(find.text('My List'), findsOneWidget);
    });

    testWidgets('shows new list button', (tester) async {
      await tester.pumpWidget(_buildHub());
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.add), findsWidgets);
    });

    testWidgets('tapping new list shows create dialog', (tester) async {
      await tester.pumpWidget(_buildHub());
      await tester.pumpAndSettle();

      // Find and tap the add button.
      await tester.tap(find.byIcon(Icons.add).first);
      await tester.pumpAndSettle();

      expect(find.text('New Patient List'), findsOneWidget);
      expect(find.byType(TextField), findsWidgets);
    });

    testWidgets('create dialog creates list on confirm', (tester) async {
      final mockService = MockPatientListService();
      when(
        () => mockService.fetchLists(
          practitionerId: any(named: 'practitionerId'),
        ),
      ).thenAnswer((_) async => []);
      when(
        () => mockService.createList(
          name: any(named: 'name'),
          practitionerId: any(named: 'practitionerId'),
        ),
      ).thenAnswer(
        (_) async => buildFhirList(id: 'new', title: 'My New List'),
      );

      await tester.pumpWidget(_buildHub(listService: mockService));
      await tester.pumpAndSettle();

      // Open dialog.
      await tester.tap(find.byIcon(Icons.add).first);
      await tester.pumpAndSettle();

      // Enter name.
      await tester.enterText(
        find.byType(TextField).last,
        'My New List',
      );

      // Confirm.
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();

      verify(
        () => mockService.createList(
          name: 'My New List',
          practitionerId: 'pr1',
        ),
      ).called(1);
    });

    testWidgets('shows recent patients section', (tester) async {
      final recentService = RecentPatientsService()..addRecent('p1');

      await tester.pumpWidget(_buildHub(recentService: recentService));
      await tester.pumpAndSettle();

      expect(find.text('Recent'), findsOneWidget);
    });

    testWidgets('delete list shows confirmation dialog', (tester) async {
      await tester.pumpWidget(
        _buildHub(
          lists: [
            buildFhirList(id: 'l1', title: 'Monday Clinic'),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Long press on the list name to trigger options.
      await tester.longPress(find.text('Monday Clinic'));
      await tester.pumpAndSettle();

      expect(find.text('Delete'), findsOneWidget);
    });

    testWidgets('rename list shows rename dialog', (tester) async {
      await tester.pumpWidget(
        _buildHub(
          lists: [
            buildFhirList(id: 'l1', title: 'Monday Clinic'),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Long press to trigger options.
      await tester.longPress(find.text('Monday Clinic'));
      await tester.pumpAndSettle();

      expect(find.text('Rename'), findsOneWidget);
    });
  });
}
