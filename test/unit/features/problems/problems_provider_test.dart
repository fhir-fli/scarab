import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/features/problems/providers/problems_provider.dart';
import 'package:scarab/shared/providers/patient_provider.dart';
import 'package:scarab/shared/providers/store_provider.dart';

import '../../../helpers/helpers.dart';

void main() {
  Future<ProviderContainer> containerWithPatient(FhirStore store) async {
    final container = createContainer(
      overrides: [fhirStoreProvider.overrideWithValue(store)],
    );
    await container.read(currentPatientProvider.future);
    await container.read(currentPatientProvider.notifier).select('p1');
    return container;
  }

  group('allProblemsProvider', () {
    test("returns all the patient's conditions, any status", () async {
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          buildCondition(id: 'c1', patientId: 'p1'),
          buildCondition(
            id: 'c2',
            displayText: 'Resolved Issue',
            clinicalStatus: 'resolved',
            patientId: 'p1',
          ),
          buildCondition(id: 'c3', patientId: 'p2'),
        ],
      );

      final container = await containerWithPatient(store);
      final result = await container.read(allProblemsProvider.future);
      expect(result.map((c) => c.id?.valueString).toList()..sort(), [
        'c1',
        'c2',
      ]);
    });

    test('returns empty when no patient selected', () async {
      final store = await memoryStore(
        seed: [buildCondition(id: 'c1', patientId: 'p1')],
      );
      final container = createContainer(
        overrides: [fhirStoreProvider.overrideWithValue(store)],
      );
      await container.read(currentPatientProvider.future);
      final result = await container.read(allProblemsProvider.future);
      expect(result, isEmpty);
    });
  });

  group('createCondition', () {
    test('stores a confirmed, active condition with a new id', () async {
      final store = await memoryStore(seed: [buildPatient(id: 'p1')]);

      final result = await createCondition(
        store: store,
        patientId: 'p1',
        code: CodeableConcept(text: FhirString('Hypertension')),
      );

      final id = result.id?.valueString;
      expect(id, isNotNull);
      final stored = await store.read(resourceType: 'Condition', id: id!);
      expect(stored, isA<Condition>());
      final condition = stored! as Condition;
      expect(condition.subject.reference?.valueString, 'Patient/p1');
      expect(condition.code?.text?.valueString, 'Hypertension');
      expect(
        condition.clinicalStatus?.coding?.single.code?.valueString,
        'active',
      );
      expect(
        condition.verificationStatus?.coding?.single.code?.valueString,
        'confirmed',
      );
    });

    test('the new condition is found by the problem list', () async {
      final store = await memoryStore(seed: [buildPatient(id: 'p1')]);
      await createCondition(
        store: store,
        patientId: 'p1',
        code: CodeableConcept(text: FhirString('Hypertension')),
      );

      final container = await containerWithPatient(store);
      final result = await container.read(allProblemsProvider.future);
      expect(result, hasLength(1));
    });
  });
}
