import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scarab/core/fhir/patient_list_service.dart';
import 'package:scarab/core/services/recent_patients_service.dart';
import 'package:scarab/shared/providers/auth_provider.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';

import '../../../helpers/helpers.dart';

class MockPatientListService extends Mock implements PatientListService {}

void main() {
  late MockPatientListService listService;
  late MockFhirClient fhirClient;

  setUp(() {
    listService = MockPatientListService();
    fhirClient = MockFhirClient();
  });

  group('patientListsProvider', () {
    test('fetches lists from service', () async {
      final lists = [
        buildFhirList(id: 'l1', title: 'Monday'),
        buildFhirList(id: 'l2', title: 'Tuesday'),
      ];

      when(
        () => listService.fetchLists(
          practitionerId: any(named: 'practitionerId'),
        ),
      ).thenAnswer((_) async => lists);

      final container = createContainer(
        overrides: [
          patientListServiceProvider.overrideWithValue(listService),
        ],
      );

      final result = await container.read(patientListsProvider.future);
      expect(result, hasLength(2));
      expect(result[0].title?.valueString, 'Monday');
    });
  });

  group('selectedListIndexProvider', () {
    test('defaults to 0', () {
      final container = createContainer();
      expect(container.read(selectedListIndexProvider), 0);
    });

    test('can be updated', () {
      final container = createContainer();
      container.read(selectedListIndexProvider.notifier).update(2);
      expect(container.read(selectedListIndexProvider), 2);
    });
  });

  group('recentPatientsProvider', () {
    test('returns recent entries from service', () {
      final service = RecentPatientsService()
        ..addRecent('p1')
        ..addRecent('p2');

      final container = createContainer(
        overrides: [
          recentPatientsServiceProvider.overrideWithValue(service),
        ],
      );

      final recent = container.read(recentPatientsProvider);
      expect(recent, hasLength(2));
      expect(recent[0].patientId, 'p2');
      expect(recent[1].patientId, 'p1');
    });
  });

  group('patientSearchQueryProvider', () {
    test('defaults to empty string', () {
      final container = createContainer();
      expect(container.read(patientSearchQueryProvider), '');
    });

    test('can be updated', () {
      final container = createContainer();
      container.read(patientSearchQueryProvider.notifier).update('smith');
      expect(container.read(patientSearchQueryProvider), 'smith');
    });
  });

  group('patientSearchResultsProvider', () {
    test('returns empty when query is less than 2 chars', () async {
      final container = createContainer(
        overrides: [
          fhirClientProvider.overrideWithValue(fhirClient),
        ],
      );

      // Default query is '' (less than 2 chars).
      final result = await container.read(patientSearchResultsProvider.future);
      expect(result, isEmpty);
    });

    test('searches when query has 2+ characters', () async {
      final patients = [buildPatient(id: 'p1', family: 'Smith')];
      final bundle = buildBundle(patients);

      when(
        () => fhirClient.search(
          resourceType: any(named: 'resourceType'),
          parameters: any(named: 'parameters'),
        ),
      ).thenAnswer((_) async => bundle);

      final container = createContainer(
        overrides: [
          fhirClientProvider.overrideWithValue(fhirClient),
        ],
      );

      container.read(patientSearchQueryProvider.notifier).update('sm');

      final result = await container.read(patientSearchResultsProvider.future);
      expect(result, hasLength(1));
    });
  });
}
