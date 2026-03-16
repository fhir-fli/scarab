import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scarab/core/auth/auth_service.dart';
import 'package:scarab/core/fhir/patient_list_service.dart';
import 'package:scarab/core/services/recent_patients_service.dart';
import 'package:scarab/features/patient_summary/providers/patient_summary_provider.dart';
import 'package:scarab/shared/providers/auth_provider.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';
import 'package:scarab/shared/providers/patient_provider.dart';

import '../helpers/helpers.dart';

class MockPatientListService extends Mock implements PatientListService {}

void main() {
  group('Full provider flow', () {
    late MockAuthService authService;
    late MockFhirClient fhirClient;
    late MockPatientListService listService;
    late RecentPatientsService recentService;

    setUp(() {
      authService = MockAuthService();
      fhirClient = MockFhirClient();
      listService = MockPatientListService();
      recentService = RecentPatientsService();

      // Default stubs.
      when(() => authService.storedCredentials).thenAnswer((_) async => null);
    });

    ProviderContainer buildContainer() {
      return createContainer(
        overrides: [
          authServiceProvider.overrideWithValue(authService),
          fhirClientProvider.overrideWithValue(fhirClient),
          patientListServiceProvider.overrideWithValue(listService),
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

      // 2. List hub: user has one list with one patient.
      final patientList = buildFhirList(
        id: 'l1',
        title: 'My Patients',
        patientIds: ['p1'],
      );
      when(
        () => listService.fetchLists(
          practitionerId: any(named: 'practitionerId'),
        ),
      ).thenAnswer((_) async => [patientList]);

      // 3. Patient chart: patient p1 exists.
      final patient = buildPatient(
        id: 'p1',
        family: 'Doe',
        given: 'Jane',
        mrn: 'MR-001',
        phone: '555-0100',
      );
      when(
        () => fhirClient.read(
          resourceType: 'Patient',
          id: 'p1',
        ),
      ).thenAnswer((_) async => patient);

      // 4. Summary providers: return empty results.
      when(
        () => fhirClient.search(
          resourceType: any(named: 'resourceType'),
          parameters: any(named: 'parameters'),
        ),
      ).thenAnswer((_) async => buildBundle([]));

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

      // Step 4: Summary providers should now return data.
      final problems = await container.read(activeProblemsProvider.future);
      expect(problems, isEmpty); // Empty because mock returns empty bundle.

      final meds = await container.read(currentMedicationsProvider.future);
      expect(meds, isEmpty);

      final allergies = await container.read(allergiesProvider.future);
      expect(allergies, isEmpty);

      final vitals = await container.read(recentVitalsProvider.future);
      expect(vitals, isEmpty);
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
      final patients = [
        buildPatient(id: 'p1', family: 'Smith'),
      ];
      when(
        () => fhirClient.search(
          resourceType: 'Patient',
          parameters: any(named: 'parameters'),
        ),
      ).thenAnswer((_) async => buildBundle(patients));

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
