import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scarab/core/fhir/patient_list_service.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/services/recent_patients_service.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';
import 'package:scarab/shared/providers/store_provider.dart';

import '../../../helpers/helpers.dart';

class MockPatientListService extends Mock implements PatientListService {}

void main() {
  late MockPatientListService listService;

  setUp(() {
    listService = MockPatientListService();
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
          currentPractitionerIdProvider.overrideWithValue('pr1'),
        ],
      );

      final result = await container.read(patientListsProvider.future);
      // The signed-in person's lists, nobody else's.
      verify(() => listService.fetchLists(practitionerId: 'pr1')).called(1);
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
    late RecordingChartLog log;

    Future<ProviderContainer> containerOver(String query) async {
      log = RecordingChartLog();
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1', family: 'Smith', given: 'John'),
          buildPatient(id: 'p2', family: 'Smithers', given: 'Ann'),
          buildPatient(id: 'p3', family: 'Okello', given: 'Grace'),
        ],
      );
      final container = createContainer(
        overrides: [
          fhirStoreProvider.overrideWithValue(store),
          chartLogProvider.overrideWithValue(log),
        ],
      );
      container.read(patientSearchQueryProvider.notifier).update(query);
      return container;
    }

    List<String?> ids(List<Patient> patients) =>
        patients.map((p) => p.id?.valueString).toList()..sort();

    test('returns empty when query is less than 2 chars', () async {
      final container = await containerOver('s');

      final result = await container.read(patientSearchResultsProvider.future);
      expect(result, isEmpty);
      // Nothing was searched, so nothing is logged.
      expect(log.calls, isEmpty);
    });

    test('matches the start of a name, any case', () async {
      // R4B search.html 3.1.1.4.8 string, verbatim (read 2026-11-09 at
      // hl7.org/fhir/R4B/search.html): "By default, a field matches a
      // string query if the value of the field equals or starts with the
      // supplied parameter value, after both have been normalized by case
      // and combining characters."
      final container = await containerOver('sm');

      final result = await container.read(patientSearchResultsProvider.future);
      expect(ids(result), ['p1', 'p2']);
    });

    test('matches a given name', () async {
      final container = await containerOver('grace');

      final result = await container.read(patientSearchResultsProvider.future);
      expect(ids(result), ['p3']);
      // Logged by what was searched for (ACCESS-ROLES.md, "Searches too").
      expect(log.calls, ['searched Patient?name=grace']);
    });
  });
}
