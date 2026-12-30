import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/services/recent_patients_service.dart';
import 'package:scarab/features/chart/allergy_record.dart';
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';
import 'package:scarab/shared/providers/store_provider.dart';

import '../helpers/helpers.dart';

void main() {
  group('Full provider flow', () {
    late FhirStore store;
    late RecentPatientsService recentService;

    setUp(() async {
      store = await memoryStore();
      recentService = RecentPatientsService();
    });

    ProviderContainer buildContainer() {
      return createContainer(
        overrides: [
          fhirStoreProvider.overrideWithValue(store),
          recentPatientsServiceProvider.overrideWithValue(recentService),
          chartLogProvider.overrideWithValue(RecordingChartLog()),
        ],
      );
    }

    test('sign in → own lists → open chart → overview', () async {
      // The real session on a real encrypted store file.
      final rig = await SessionRig.create();
      final container = rig.container();
      final session = container.read(sessionProvider.notifier);
      await session.start();
      await session.createFirstAccount(
        work: clinicianWork,
        name: 'Achieng',
        pin: goodPin,
      );
      final me = (container.read(sessionProvider) as SessionUnlocked).account;
      final signedIn = container.read(fhirStoreProvider);

      // The device holds Achieng's list with one patient, a colleague's
      // list, and the patient's record: an active and a resolved problem,
      // an allergy and a heart rate.
      for (final resource in <Resource>[
        buildFhirList(
          id: 'l1',
          title: 'My Patients',
          sourceReference: 'Practitioner/${me.practitionerId}',
          patientIds: ['p1'],
        ),
        buildFhirList(
          id: 'l2',
          title: 'Ward B',
          sourceReference: 'Practitioner/someone-else',
          patientIds: ['p1'],
        ),
        buildPatient(id: 'p1', mrn: 'MR-001', phone: '555-0100'),
        buildCondition(id: 'c1', patientId: 'p1'),
        buildCondition(id: 'c2', clinicalStatus: 'resolved', patientId: 'p1'),
        buildAllergy(id: 'a1', patientId: 'p1'),
        buildVitalSign(id: 'o1', patientId: 'p1', effective: '2026-11-09'),
      ]) {
        await signedIn.create(resource);
      }

      // Only the signed-in person's lists.
      final lists = await container.read(patientListsProvider.future);
      expect(lists.map((l) => l.title?.valueString), ['My Patients']);

      // The chart reads the patient's record from the store.
      final patient = await container.read(chartPatientProvider('p1').future);
      expect(patient.name?.first.family?.valueString, 'Doe');

      final problems = await container.read(problemsProvider('p1').future);
      expect(
        [...problems.acute, ...problems.chronic].map((c) => c.id?.valueString),
        ['c1'],
      );

      final allergies = await container.read(
        allergyRecordProvider('p1').future,
      );
      expect(allergies.active.map((a) => a.id?.valueString), ['a1']);

      final vitals = await container.read(vitalsProvider('p1').future);
      expect(vitals.cells.values.map((o) => o.id?.valueString), ['o1']);

      // Locking takes the lists away with the store.
      await session.lock();
      await expectLater(
        container.read(patientListsProvider.future),
        throwsA(anything),
      );
    });

    test('recent patients tracks opened charts', () {
      // Open a few patients.
      recentService
        ..addRecent('p1')
        ..addRecent('p2')
        ..addRecent('p3');

      final container = buildContainer();

      final recent = container.read(recentPatientsProvider);
      expect(recent, hasLength(3));
      expect(recent[0].patientId, 'p3');
      expect(recent[1].patientId, 'p2');
      expect(recent[2].patientId, 'p1');

      // Opening p1 again moves it to top.
      recentService.addRecent('p1');
      // Need to re-read (provider is not auto-refreshing for in-memory).
      container.invalidate(recentPatientsProvider);
      final updated = container.read(recentPatientsProvider);
      expect(updated[0].patientId, 'p1');
      expect(updated[1].patientId, 'p3');
    });

    test('search query triggers results provider', () async {
      await store.create(buildPatient(id: 'p1', family: 'Smith'));
      await store.create(buildPatient(id: 'p2', family: 'Okello'));

      final container = buildContainer();

      // No search: everyone.
      var results = await container.read(patientHitsProvider.future);
      expect(results, hasLength(2));

      // Type a query.
      container.read(patientSearchQueryProvider.notifier).update('smi');

      results = await container.read(patientHitsProvider.future);
      expect(results, hasLength(1));
      expect(results.first.patient.name, contains('Smith'));
    });
  });
}
