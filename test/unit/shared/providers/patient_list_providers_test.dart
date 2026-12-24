import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scarab/core/fhir/patient_facts.dart';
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
          // The lists follow the store (store_watch.dart), so there is one.
          fhirStoreProvider.overrideWithValue(await memoryStore()),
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

    test('can be updated', () async {
      // Typing asks the signed-in person's store whether they may search.
      final store = await memoryStore();
      final container = createContainer(
        overrides: [fhirStoreProvider.overrideWithValue(store)],
      );
      container.read(patientSearchQueryProvider.notifier).update('smith');
      expect(container.read(patientSearchQueryProvider), 'smith');
    });
  });

  group('allPatientsProvider and patientHitsProvider', () {
    late RecordingChartLog log;

    Future<ProviderContainer> over({int extra = 0}) async {
      log = RecordingChartLog();
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1', family: 'Smith', given: 'John'),
          buildPatient(id: 'p2', family: 'Smithers', given: 'Ann'),
          buildPatient(id: 'p3', family: 'Okello', given: 'Grace'),
          RelatedPerson(
            id: FhirString('c1'),
            patient: Reference(reference: FhirString('Patient/p3')),
            name: [
              HumanName(
                family: FhirString('Akello'),
                given: [FhirString('Rose')],
              ),
            ],
          ),
          for (var i = 0; i < extra; i++)
            buildPatient(id: 'x$i', family: 'Extra$i', given: 'Person'),
        ],
      );
      return createContainer(
        overrides: [
          fhirStoreProvider.overrideWithValue(store),
          chartLogProvider.overrideWithValue(log),
          clockProvider.overrideWithValue(() => DateTime(2026, 12, 13)),
        ],
      );
    }

    List<String> ids(List<SearchHit> hits) =>
        [for (final h in hits) h.patient.id]..sort();

    test('everyone, with no search; nothing logged', () async {
      final c = await over();
      expect(ids(await c.read(patientHitsProvider.future)), ['p1', 'p2', 'p3']);
      expect(log.calls, isEmpty);
    });

    test("reads past the store's first page: everyone on the phone", () async {
      final c = await over(extra: 120);
      expect(await c.read(allPatientsProvider.future), hasLength(123));
    });

    test('the start of a name, any case', () async {
      final c = await over();
      c.read(patientSearchQueryProvider.notifier).update('sm');
      expect(ids(await c.read(patientHitsProvider.future)), ['p1', 'p2']);
    });

    test("a caregiver's name finds the patient", () async {
      final c = await over();
      c.read(patientSearchQueryProvider.notifier).update('rose');
      expect(ids(await c.read(patientHitsProvider.future)), ['p3']);
      final grace = (await c.read(allPatientsProvider.future)).singleWhere(
        (p) => p.id == 'p3',
      );
      expect(grace.caregivers, ['Rose Akello']);
    });

    test('each search is logged by what was searched for', () async {
      final c = await over();
      c.read(patientSearchQueryProvider.notifier)
        ..update('g')
        ..update('gr')
        // Spaces alone change nothing searched for.
        ..update('gr ')
        ..update('');
      // Logged by what was searched for (ACCESS-ROLES.md, "Searches too").
      expect(log.calls, [
        'searched Patient?_content=g',
        'searched Patient?_content=gr',
      ]);
    });
  });
}
