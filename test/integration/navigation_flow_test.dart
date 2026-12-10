import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scarab/core/fhir/patient_list_service.dart';
import 'package:scarab/core/services/recent_patients_service.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';
import 'package:scarab/shared/providers/store_provider.dart';

import '../helpers/helpers.dart';

class MockPatientListService extends Mock implements PatientListService {}

void main() {
  group('Navigation flow', () {
    late MockPatientListService listService;
    late RecentPatientsService recentService;

    setUp(() {
      listService = MockPatientListService();
      recentService = RecentPatientsService();
    });

    test('opening chart records recent patient', () async {
      final store = await memoryStore(seed: [buildPatient(id: 'p1')]);

      final container = createContainer(
        overrides: [
          fhirStoreProvider.overrideWithValue(store),
          patientListServiceProvider.overrideWithValue(listService),
          recentPatientsServiceProvider.overrideWithValue(recentService),
        ],
      );

      // Opening a chart records it (as ChartScreen does).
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
          fhirStoreProvider.overrideWithValue(store),
          patientListServiceProvider.overrideWithValue(listService),
          recentPatientsServiceProvider.overrideWithValue(recentService),
        ],
      );

      // Open p1, then p2, then p1 again: p1 moves to the top.
      recentService
        ..addRecent('p1')
        ..addRecent('p2')
        ..addRecent('p1');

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
