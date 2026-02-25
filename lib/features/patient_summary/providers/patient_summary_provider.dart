import 'package:fhir_r4/fhir_r4.dart';
import 'package:fhir_r4_at_rest/fhir_r4_at_rest.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/shared/providers/auth_provider.dart';
import 'package:scarab/shared/providers/patient_provider.dart';

/// Active problems (Conditions) for the current patient.
final activeProblemsProvider = FutureProvider<List<Condition>>((ref) async {
  final patient = ref.watch(currentPatientProvider).value;
  if (patient == null) return [];
  final client = ref.watch(fhirClientProvider);
  final id = patient.id?.valueString;
  if (id == null) return [];

  final bundle = await client.search(
    resourceType: 'Condition',
    parameters: RestfulParameters()
      ..add('patient', id)
      ..add('clinical-status', 'active'),
  );
  return bundle.resources<Condition>();
});

/// Current medications for the current patient.
final currentMedicationsProvider =
    FutureProvider<List<MedicationRequest>>((ref) async {
  final patient = ref.watch(currentPatientProvider).value;
  if (patient == null) return [];
  final client = ref.watch(fhirClientProvider);
  final id = patient.id?.valueString;
  if (id == null) return [];

  final bundle = await client.search(
    resourceType: 'MedicationRequest',
    parameters: RestfulParameters()
      ..add('patient', id)
      ..add('status', 'active'),
  );
  return bundle.resources<MedicationRequest>();
});

/// Allergies for the current patient.
final allergiesProvider =
    FutureProvider<List<AllergyIntolerance>>((ref) async {
  final patient = ref.watch(currentPatientProvider).value;
  if (patient == null) return [];
  final client = ref.watch(fhirClientProvider);
  final id = patient.id?.valueString;
  if (id == null) return [];

  final bundle = await client.search(
    resourceType: 'AllergyIntolerance',
    parameters: RestfulParameters()..add('patient', id),
  );
  return bundle.resources<AllergyIntolerance>();
});

/// Recent vital signs (last 10 observations in vital-signs category).
final recentVitalsProvider = FutureProvider<List<Observation>>((ref) async {
  final patient = ref.watch(currentPatientProvider).value;
  if (patient == null) return [];
  final client = ref.watch(fhirClientProvider);
  final id = patient.id?.valueString;
  if (id == null) return [];

  final bundle = await client.search(
    resourceType: 'Observation',
    parameters: RestfulParameters()
      ..add('patient', id)
      ..add('category', 'vital-signs')
      ..add('_sort', '-date')
      ..addCount(10),
  );
  return bundle.resources<Observation>();
});
