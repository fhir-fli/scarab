import 'package:fhir_r4/fhir_r4.dart';
import 'package:fhir_r4_at_rest/fhir_r4_at_rest.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scarab/core/fhir/fhir_client.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/shared/providers/auth_provider.dart';
import 'package:scarab/shared/providers/patient_provider.dart';

/// All conditions for the current patient (active + inactive).
final allProblemsProvider = FutureProvider<List<Condition>>((ref) async {
  final patient = ref.watch(currentPatientProvider).value;
  if (patient == null) return [];
  final client = ref.watch(fhirClientProvider);
  final id = patient.id?.valueString;
  if (id == null) return [];

  final bundle = await client.search(
    resourceType: 'Condition',
    parameters: RestfulParameters()..add('patient', id),
  );
  return bundle.resources<Condition>();
});

/// Creates a new Condition linked to the current patient.
Future<Condition> createCondition({
  required FhirClient client,
  required String patientId,
  required CodeableConcept code,
  CodeableConcept? clinicalStatus,
  CodeableConcept? verificationStatus,
}) async {
  final condition = Condition(
    subject: Reference(
      reference: FhirString('Patient/$patientId'),
    ),
    code: code,
    clinicalStatus:
        clinicalStatus ??
        CodeableConcept(
          coding: [
            Coding(
              system: FhirUri(
                'http://terminology.hl7.org/CodeSystem/'
                'condition-clinical',
              ),
              code: FhirCode('active'),
              display: FhirString('Active'),
            ),
          ],
        ),
    verificationStatus:
        verificationStatus ??
        CodeableConcept(
          coding: [
            Coding(
              system: FhirUri(
                'http://terminology.hl7.org/CodeSystem/'
                'condition-ver-status',
              ),
              code: FhirCode('confirmed'),
              display: FhirString('Confirmed'),
            ),
          ],
        ),
    recordedDate: FhirDateTime.fromDateTime(DateTime.now()),
  );

  final created = await client.create(
    resourceType: 'Condition',
    resource: condition,
  );
  return created as Condition;
}
