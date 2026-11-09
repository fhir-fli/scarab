import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scarab/core/auth/auth_service.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/services/recent_patients_service.dart';
import 'package:scarab/features/patient_summary/providers/patient_summary_provider.dart';
import 'package:scarab/shared/providers/auth_provider.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';
import 'package:scarab/shared/providers/patient_provider.dart';
import 'package:scarab/shared/providers/store_provider.dart';

import '../helpers/helpers.dart';

void main() {
  group('Full provider flow', () {
    late MockAuthService authService;
    late FhirStore store;
    late RecentPatientsService recentService;

    setUp(() async {
      authService = MockAuthService();
      store = await memoryStore();
      recentService = RecentPatientsService();

      // Default stubs.
      when(() => authService.storedCredentials).thenAnswer((_) async => null);
    });

    ProviderContainer buildContainer() {
      return createContainer(
        overrides: [
          authServiceProvider.overrideWithValue(authService),
          fhirStoreProvider.overrideWithValue(store),
          recentPatientsServiceProvider.overrideWithValue(recentService),
        ],
      );
    }

    test('auth → list hub → select patient → summary providers fire', () async {
      // 1. Auth: login succeeds.
      when(
        () => authService.login(
          username: any(named: 'username'),
          password: any(named: 'password'),
        ),
      ).thenAnswer(
        (_) async => const AuthCredentials(
          token: 'jwt',
          username: 'doc1',
        ),
      );

      // 2. The device holds one list with one patient, and the patient's
      // record: an active and a resolved problem, an active medication,
      // an allergy and a heart rate. The list's owner is the placeholder
      // practitioner the hub uses until sign-in names one.
      for (final resource in <Resource>[
        buildFhirList(
          id: 'l1',
          title: 'My Patients',
          sourceReference: 'Practitioner/current',
          patientIds: ['p1'],
        ),
        buildPatient(id: 'p1', mrn: 'MR-001', phone: '555-0100'),
        buildCondition(id: 'c1', patientId: 'p1'),
        buildCondition(id: 'c2', clinicalStatus: 'resolved', patientId: 'p1'),
        buildMedicationRequest(id: 'm1', patientId: 'p1'),
        buildAllergy(id: 'a1', patientId: 'p1'),
        buildVitalSign(id: 'o1', patientId: 'p1', effective: '2026-11-09'),
      ]) {
        await store.create(resource);
      }

      final container = buildContainer();

      // --- Flow ---

      // Step 1: Login.
      await container.read(authStateProvider.future);
      await container
          .read(authStateProvider.notifier)
          .login(
            username: 'doc1',
            password: 'pass',
          );
      final authState = container.read(authStateProvider);
      expect(authState.value?.token, 'jwt');

      // Step 2: Fetch lists.
      final lists = await container.read(patientListsProvider.future);
      expect(lists, hasLength(1));
      expect(lists.first.title?.valueString, 'My Patients');

      // Step 3: Select patient (simulates tapping a patient).
      await container.read(currentPatientProvider.notifier).select('p1');
      final selectedPatient = container.read(currentPatientProvider).value;
      expect(selectedPatient, isNotNull);
      expect(selectedPatient!.name?.first.family?.valueString, 'Doe');

      // Step 4: The summary reads the patient's record from the store.
      final problems = await container.read(activeProblemsProvider.future);
      expect(problems.map((c) => c.id?.valueString), ['c1']);

      final meds = await container.read(currentMedicationsProvider.future);
      expect(meds.map((m) => m.id?.valueString), ['m1']);

      final allergies = await container.read(allergiesProvider.future);
      expect(allergies.map((a) => a.id?.valueString), ['a1']);

      final vitals = await container.read(recentVitalsProvider.future);
      expect(vitals.map((o) => o.id?.valueString), ['o1']);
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

    test('auth logout clears state', () async {
      when(
        () => authService.login(
          username: any(named: 'username'),
          password: any(named: 'password'),
        ),
      ).thenAnswer(
        (_) async => const AuthCredentials(
          token: 'jwt',
          username: 'doc1',
        ),
      );
      when(() => authService.logout()).thenAnswer((_) async {});

      final container = buildContainer();

      // Login.
      await container.read(authStateProvider.future);
      await container
          .read(authStateProvider.notifier)
          .login(
            username: 'doc1',
            password: 'pass',
          );
      expect(container.read(authStateProvider).value, isNotNull);

      // Logout.
      await container.read(authStateProvider.notifier).logout();
      expect(container.read(authStateProvider).value, isNull);
    });

    test('search query triggers results provider', () async {
      await store.create(buildPatient(id: 'p1', family: 'Smith'));
      await store.create(buildPatient(id: 'p2', family: 'Okello'));

      final container = buildContainer();

      // No search initially.
      var results = await container.read(patientSearchResultsProvider.future);
      expect(results, isEmpty);

      // Type a query.
      container.read(patientSearchQueryProvider.notifier).update('smi');

      results = await container.read(patientSearchResultsProvider.future);
      expect(results, hasLength(1));
      expect(results.first.name?.first.family?.valueString, 'Smith');
    });
  });
}
