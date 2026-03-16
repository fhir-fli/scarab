import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scarab/features/problems/providers/problems_provider.dart';
import 'package:scarab/shared/providers/auth_provider.dart';
import 'package:scarab/shared/providers/patient_provider.dart';

import '../../../helpers/helpers.dart';

void main() {
  setUpAll(() {
    registerFallbackValue(buildCondition(patientId: 'fallback'));
  });
  late MockFhirClient fhirClient;

  setUp(() {
    fhirClient = MockFhirClient();
  });

  Future<ProviderContainer> containerWithPatient() async {
    final patient = buildPatient(id: 'p1');
    when(
      () => fhirClient.read(
        resourceType: any(named: 'resourceType'),
        id: any(named: 'id'),
      ),
    ).thenAnswer((_) async => patient);

    final container = createContainer(
      overrides: [fhirClientProvider.overrideWithValue(fhirClient)],
    );
    await container.read(currentPatientProvider.future);
    await container.read(currentPatientProvider.notifier).select('p1');
    return container;
  }

  group('allProblemsProvider', () {
    test('returns all conditions for selected patient', () async {
      final conditions = [
        buildCondition(id: 'c1', patientId: 'p1'),
        buildCondition(
          id: 'c2',
          displayText: 'Resolved Issue',
          clinicalStatus: 'resolved',
          patientId: 'p1',
        ),
      ];
      when(
        () => fhirClient.search(
          resourceType: 'Condition',
          parameters: any(named: 'parameters'),
        ),
      ).thenAnswer((_) async => buildBundle(conditions));

      final container = await containerWithPatient();
      final result = await container.read(allProblemsProvider.future);
      expect(result, hasLength(2));
    });

    test('returns empty when no patient selected', () async {
      final container = createContainer(
        overrides: [fhirClientProvider.overrideWithValue(fhirClient)],
      );
      // Don't select a patient — provider should return [] immediately
      // but it watches currentPatientProvider which is AsyncLoading initially.
      // We need to wait for it to settle.
      await container.read(currentPatientProvider.future);
      final result = await container.read(allProblemsProvider.future);
      expect(result, isEmpty);
    });
  });

  group('createCondition', () {
    test('creates a condition with correct defaults', () async {
      final created = buildCondition(
        id: 'c-new',
        patientId: 'p1',
      );
      when(
        () => fhirClient.create(
          resourceType: 'Condition',
          resource: any(named: 'resource'),
        ),
      ).thenAnswer((_) async => created);

      final result = await createCondition(
        client: fhirClient,
        patientId: 'p1',
        code: CodeableConcept(text: FhirString('Hypertension')),
      );

      expect(result.id?.valueString, 'c-new');
      verify(
        () => fhirClient.create(
          resourceType: 'Condition',
          resource: any(named: 'resource'),
        ),
      ).called(1);
    });
  });
}
