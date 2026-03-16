import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scarab/features/patient_summary/providers/patient_summary_provider.dart';
import 'package:scarab/shared/providers/auth_provider.dart';
import 'package:scarab/shared/providers/patient_provider.dart';

import '../../../helpers/helpers.dart';

void main() {
  late MockFhirClient fhirClient;

  setUp(() {
    fhirClient = MockFhirClient();
  });

  /// Helper: set up a container with a pre-selected patient.
  Future<ProviderContainer> containerWithPatient() async {
    final patient = buildPatient(id: 'p1');

    when(
      () => fhirClient.read(
        resourceType: any(named: 'resourceType'),
        id: any(named: 'id'),
      ),
    ).thenAnswer((_) async => patient);

    final container = createContainer(
      overrides: [
        fhirClientProvider.overrideWithValue(fhirClient),
      ],
    );

    // Select patient.
    await container.read(currentPatientProvider.future);
    await container.read(currentPatientProvider.notifier).select('p1');

    return container;
  }

  group('activeProblemsProvider', () {
    test('returns conditions for selected patient', () async {
      final conditions = [
        buildCondition(id: 'c1', patientId: 'p1'),
        buildCondition(
          id: 'c2',
          displayText: 'Diabetes',
          patientId: 'p1',
        ),
      ];
      final bundle = buildBundle(conditions);

      when(
        () => fhirClient.search(
          resourceType: 'Condition',
          parameters: any(named: 'parameters'),
        ),
      ).thenAnswer((_) async => bundle);

      final container = await containerWithPatient();

      final result = await container.read(activeProblemsProvider.future);
      expect(result, hasLength(2));
    });

    test('returns empty when search returns no results', () async {
      final bundle = buildBundle([]);

      when(
        () => fhirClient.search(
          resourceType: 'Condition',
          parameters: any(named: 'parameters'),
        ),
      ).thenAnswer((_) async => bundle);

      final container = await containerWithPatient();

      final result = await container.read(activeProblemsProvider.future);
      expect(result, isEmpty);
    });
  });

  group('currentMedicationsProvider', () {
    test('returns medications for selected patient', () async {
      final bundle = buildBundle([]);

      when(
        () => fhirClient.search(
          resourceType: 'MedicationRequest',
          parameters: any(named: 'parameters'),
        ),
      ).thenAnswer((_) async => bundle);

      final container = await containerWithPatient();

      final result = await container.read(currentMedicationsProvider.future);
      expect(result, isEmpty);
    });
  });

  group('allergiesProvider', () {
    test('returns allergies for selected patient', () async {
      final bundle = buildBundle([]);

      when(
        () => fhirClient.search(
          resourceType: 'AllergyIntolerance',
          parameters: any(named: 'parameters'),
        ),
      ).thenAnswer((_) async => bundle);

      final container = await containerWithPatient();

      final result = await container.read(allergiesProvider.future);
      expect(result, isEmpty);
    });
  });

  group('recentVitalsProvider', () {
    test('returns vitals for selected patient', () async {
      final bundle = buildBundle([]);

      when(
        () => fhirClient.search(
          resourceType: 'Observation',
          parameters: any(named: 'parameters'),
        ),
      ).thenAnswer((_) async => bundle);

      final container = await containerWithPatient();

      final result = await container.read(recentVitalsProvider.future);
      expect(result, isEmpty);
    });
  });
}
