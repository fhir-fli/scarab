import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/features/patient_summary/providers/patient_summary_provider.dart';
import 'package:scarab/shared/providers/patient_provider.dart';
import 'package:scarab/shared/providers/store_provider.dart';

import '../../../helpers/helpers.dart';

void main() {
  /// A container over a store holding [seed], with patient p1 selected.
  /// p2 is in every store, so each test also checks another patient's
  /// records stay out.
  Future<ProviderContainer> containerWithPatient(List<Resource> seed) async {
    final store = await memoryStore(
      seed: [
        buildPatient(id: 'p1'),
        buildPatient(id: 'p2', family: 'Other'),
        ...seed,
      ],
    );
    final container = createContainer(
      overrides: [fhirStoreProvider.overrideWithValue(store)],
    );
    await container.read(currentPatientProvider.future);
    await container.read(currentPatientProvider.notifier).select('p1');
    return container;
  }

  List<String?> ids(List<Resource> resources) =>
      resources.map((r) => r.id?.valueString).toList();

  group('activeProblemsProvider', () {
    test("returns the patient's active conditions only", () async {
      final container = await containerWithPatient([
        buildCondition(id: 'c1', patientId: 'p1'),
        buildCondition(id: 'c2', displayText: 'Diabetes', patientId: 'p1'),
        buildCondition(
          id: 'c3',
          clinicalStatus: 'resolved',
          patientId: 'p1',
        ),
        buildCondition(id: 'c4', patientId: 'p2'),
      ]);

      final result = await container.read(activeProblemsProvider.future);
      expect(ids(result)..sort(), ['c1', 'c2']);
    });

    test('counts recurrence and relapse as active, as the problem list '
        'does', () async {
      // In CodeSystem condition-clinical, recurrence and relapse are
      // children of active.
      final container = await containerWithPatient([
        for (final s in [
          'active',
          'recurrence',
          'relapse',
          'inactive',
          'remission',
          'resolved',
        ])
          buildCondition(id: s, clinicalStatus: s, patientId: 'p1'),
      ]);

      final result = await container.read(activeProblemsProvider.future);
      expect(ids(result)..sort(), ['active', 'recurrence', 'relapse']);
    });

    test('is empty when the patient has none', () async {
      final container = await containerWithPatient([
        buildCondition(id: 'c4', patientId: 'p2'),
      ]);

      final result = await container.read(activeProblemsProvider.future);
      expect(result, isEmpty);
    });
  });

  group('currentMedicationsProvider', () {
    test("returns the patient's active medication requests only", () async {
      final container = await containerWithPatient([
        buildMedicationRequest(id: 'm1', patientId: 'p1'),
        buildMedicationRequest(id: 'm2', patientId: 'p1', status: 'stopped'),
        buildMedicationRequest(id: 'm3', patientId: 'p2'),
      ]);

      final result = await container.read(currentMedicationsProvider.future);
      expect(ids(result), ['m1']);
    });
  });

  group('allergiesProvider', () {
    test("returns the patient's allergies only", () async {
      final container = await containerWithPatient([
        buildAllergy(id: 'a1', patientId: 'p1'),
        buildAllergy(id: 'a2', patientId: 'p2'),
      ]);

      final result = await container.read(allergiesProvider.future);
      expect(ids(result), ['a1']);
    });
  });

  group('recentVitalsProvider', () {
    test('returns vital signs only, newest first', () async {
      final container = await containerWithPatient([
        buildVitalSign(id: 'o1', patientId: 'p1', effective: '2026-11-01'),
        buildVitalSign(id: 'o2', patientId: 'p1', effective: '2026-11-03'),
        buildVitalSign(id: 'o3', patientId: 'p1', effective: '2026-11-02'),
        buildVitalSign(
          id: 'lab',
          patientId: 'p1',
          effective: '2026-11-04',
          category: 'laboratory',
        ),
        buildVitalSign(id: 'other', patientId: 'p2', effective: '2026-11-05'),
      ]);

      final result = await container.read(recentVitalsProvider.future);
      expect(ids(result), ['o2', 'o3', 'o1']);
    });

    test('returns the newest ten', () async {
      final container = await containerWithPatient([
        for (var day = 1; day <= 12; day++)
          buildVitalSign(
            id: 'o$day',
            patientId: 'p1',
            effective: '2026-11-${day.toString().padLeft(2, '0')}',
          ),
      ]);

      final result = await container.read(recentVitalsProvider.future);
      expect(ids(result), [for (var day = 12; day >= 3; day--) 'o$day']);
    });
  });
}
