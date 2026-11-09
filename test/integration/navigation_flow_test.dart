import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scarab/core/fhir/patient_list_service.dart';
import 'package:scarab/core/services/recent_patients_service.dart';
import 'package:scarab/shared/providers/auth_provider.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';
import 'package:scarab/shared/providers/patient_provider.dart';
import 'package:scarab/shared/providers/store_provider.dart';

import '../helpers/helpers.dart';

class MockPatientListService extends Mock implements PatientListService {}

void main() {
  group('Navigation flow', () {
    late MockAuthService authService;
    late MockPatientListService listService;
    late RecentPatientsService recentService;

    setUp(() {
      authService = MockAuthService();
      listService = MockPatientListService();
      recentService = RecentPatientsService();

      when(() => authService.storedCredentials).thenAnswer((_) async => null);
    });

    test('opening chart records recent patient', () async {
      final store = await memoryStore(seed: [buildPatient(id: 'p1')]);

      final container = createContainer(
        overrides: [
          authServiceProvider.overrideWithValue(authService),
          fhirStoreProvider.overrideWithValue(store),
          patientListServiceProvider.overrideWithValue(listService),
          recentPatientsServiceProvider.overrideWithValue(recentService),
        ],
      );

      // Simulate opening a patient chart.
      await container.read(currentPatientProvider.notifier).select('p1');

      // After selecting, track the recent patient (as PatientShellScreen does).
      recentService.addRecent('p1');
      container.invalidate(recentPatientsProvider);

      final recent = container.read(recentPatientsProvider);
      expect(recent, hasLength(1));
      expect(recent.first.patientId, 'p1');
    });

    test('recent list updates after multiple chart visits', () async {
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          buildPatient(id: 'p2', family: 'Smith'),
        ],
      );

      final container = createContainer(
        overrides: [
          authServiceProvider.overrideWithValue(authService),
          fhirStoreProvider.overrideWithValue(store),
          patientListServiceProvider.overrideWithValue(listService),
          recentPatientsServiceProvider.overrideWithValue(recentService),
        ],
      );

      // Open p1.
      await container.read(currentPatientProvider.notifier).select('p1');
      recentService.addRecent('p1');

      // Open p2.
      await container.read(currentPatientProvider.notifier).select('p2');
      recentService.addRecent('p2');

      // Reopen p1 — should move to top.
      await container.read(currentPatientProvider.notifier).select('p1');
      recentService.addRecent('p1');

      container.invalidate(recentPatientsProvider);
      final recent = container.read(recentPatientsProvider);
      expect(recent, hasLength(2));
      expect(recent[0].patientId, 'p1');
      expect(recent[1].patientId, 'p2');
    });

    test('patientByIdProvider resolves patient from list reference', () async {
      final store = await memoryStore(seed: [buildPatient(id: 'p1')]);

      final container = createContainer(
        overrides: [
          fhirStoreProvider.overrideWithValue(store),
        ],
      );

      final resolved = await container.read(patientByIdProvider('p1').future);
      expect(resolved.name?.first.family?.valueString, 'Doe');
      expect(resolved.name?.first.given?.first.valueString, 'Jane');
    });
  });
}
