import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scarab/shared/l10n_fhir.dart';
import 'package:scarab/shared/providers/patient_provider.dart';
import 'package:scarab/shared/providers/store_provider.dart';

/// Active problems (Conditions) for the current patient.
final activeProblemsProvider = FutureProvider<List<Condition>>((ref) async {
  final patient = ref.watch(currentPatientProvider).value;
  if (patient == null) return [];
  final store = ref.watch(fhirStoreProvider);
  final id = patient.id?.valueString;
  if (id == null) return [];

  final found = await store.search(
    resourceType: 'Condition',
    parameters: {
      'patient': ['Patient/$id'],
    },
  );
  // The same rule as the problem list: recurrence and relapse are kinds of
  // active, which a search on the code `active` alone would miss.
  return found.whereType<Condition>().where(isActiveCondition).toList();
});

/// Current medications for the current patient.
final currentMedicationsProvider = FutureProvider<List<MedicationRequest>>((
  ref,
) async {
  final patient = ref.watch(currentPatientProvider).value;
  if (patient == null) return [];
  final store = ref.watch(fhirStoreProvider);
  final id = patient.id?.valueString;
  if (id == null) return [];

  final found = await store.search(
    resourceType: 'MedicationRequest',
    parameters: {
      'patient': ['Patient/$id'],
      'status': ['active'],
    },
  );
  return found.whereType<MedicationRequest>().toList();
});

/// Allergies for the current patient.
final allergiesProvider = FutureProvider<List<AllergyIntolerance>>((ref) async {
  final patient = ref.watch(currentPatientProvider).value;
  if (patient == null) return [];
  final store = ref.watch(fhirStoreProvider);
  final id = patient.id?.valueString;
  if (id == null) return [];

  final found = await store.search(
    resourceType: 'AllergyIntolerance',
    parameters: {
      'patient': ['Patient/$id'],
    },
  );
  return found.whereType<AllergyIntolerance>().toList();
});

/// Recent vital signs (last 10 observations in vital-signs category).
final recentVitalsProvider = FutureProvider<List<Observation>>((ref) async {
  final patient = ref.watch(currentPatientProvider).value;
  if (patient == null) return [];
  final store = ref.watch(fhirStoreProvider);
  final id = patient.id?.valueString;
  if (id == null) return [];

  final found = await store.search(
    resourceType: 'Observation',
    parameters: {
      'patient': ['Patient/$id'],
      'category': ['vital-signs'],
    },
    sort: ['-date'],
    count: 10,
  );
  return found.whereType<Observation>().toList();
});
