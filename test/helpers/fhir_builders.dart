import 'package:fhir_r4/fhir_r4.dart';

/// Builds a minimal Patient resource for testing.
Patient buildPatient({
  String id = 'test-patient-1',
  String family = 'Doe',
  String given = 'Jane',
  String? mrn,
  String? birthDate,
  String? gender,
  String? phone,
}) {
  return Patient(
    id: FhirString(id),
    name: [
      HumanName(
        use: NameUse.official,
        family: FhirString(family),
        given: [FhirString(given)],
      ),
    ],
    identifier: mrn != null
        ? [
            Identifier(
              type: CodeableConcept(
                coding: [Coding(code: FhirCode('MR'))],
              ),
              value: FhirString(mrn),
            ),
          ]
        : null,
    birthDate: birthDate != null ? FhirDate.fromString(birthDate) : null,
    gender: gender != null ? AdministrativeGender(gender) : null,
    telecom: phone != null
        ? [
            ContactPoint(
              system: ContactPointSystem.phone,
              value: FhirString(phone),
            ),
          ]
        : null,
  );
}

/// Builds a Bundle containing the given resources.
Bundle buildBundle(List<Resource> resources) {
  return Bundle(
    type: BundleType('searchset'),
    total: FhirUnsignedInt(resources.length),
    entry: resources
        .map(
          (r) => BundleEntry(resource: r),
        )
        .toList(),
  );
}

/// Builds a FHIR List resource (for patient lists).
FhirList buildFhirList({
  String id = 'list-1',
  String title = 'Test List',
  String? sourceReference,
  List<String> patientIds = const [],
}) {
  return FhirList(
    id: FhirString(id),
    status: ListStatus('current'),
    mode: ListMode('working'),
    title: FhirString(title),
    code: CodeableConcept(
      coding: [
        Coding(
          system: FhirUri('http://scarab.dev/list-type'),
          code: FhirCode('patient-list'),
        ),
      ],
    ),
    source: sourceReference != null
        ? Reference(reference: FhirString(sourceReference))
        : null,
    entry: patientIds
        .map(
          (pid) => ListEntry(
            item: Reference(reference: FhirString('Patient/$pid')),
          ),
        )
        .toList(),
  );
}

/// Builds a Condition resource.
Condition buildCondition({
  String id = 'condition-1',
  String displayText = 'Hypertension',
  String clinicalStatus = 'active',
  required String patientId,
}) {
  return Condition(
    id: FhirString(id),
    code: CodeableConcept(text: FhirString(displayText)),
    clinicalStatus: CodeableConcept(
      coding: [
        Coding(
          system: FhirUri(
            'http://terminology.hl7.org/CodeSystem/condition-clinical',
          ),
          code: FhirCode(clinicalStatus),
        ),
      ],
    ),
    subject: Reference(reference: FhirString('Patient/$patientId')),
  );
}

/// Builds a MedicationRequest for [patientId] with [status].
MedicationRequest buildMedicationRequest({
  required String id,
  required String patientId,
  String status = 'active',
  String text = 'Amoxicillin 500 mg',
}) {
  return MedicationRequest(
    id: FhirString(id),
    status: MedicationRequestStatus(status),
    intent: MedicationRequestIntent('order'),
    medicationX: CodeableConcept(text: FhirString(text)),
    subject: Reference(reference: FhirString('Patient/$patientId')),
  );
}

/// Builds an AllergyIntolerance for [patientId].
AllergyIntolerance buildAllergy({
  required String id,
  required String patientId,
  String text = 'Penicillin',
}) {
  return AllergyIntolerance(
    id: FhirString(id),
    code: CodeableConcept(text: FhirString(text)),
    patient: Reference(reference: FhirString('Patient/$patientId')),
  );
}

/// Builds a vital-signs Observation for [patientId] taken at [effective]
/// (a FHIR dateTime). [category] is the observation-category code.
Observation buildVitalSign({
  required String id,
  required String patientId,
  required String effective,
  String category = 'vital-signs',
  String loinc = '8867-4',
  String display = 'Heart rate',
}) {
  return Observation(
    id: FhirString(id),
    status: ObservationStatus('final'),
    category: [
      CodeableConcept(
        coding: [
          Coding(
            system: FhirUri(
              'http://terminology.hl7.org/CodeSystem/observation-category',
            ),
            code: FhirCode(category),
          ),
        ],
      ),
    ],
    code: CodeableConcept(
      coding: [
        Coding(
          system: FhirUri('http://loinc.org'),
          code: FhirCode(loinc),
          display: FhirString(display),
        ),
      ],
    ),
    subject: Reference(reference: FhirString('Patient/$patientId')),
    effectiveDateTime: FhirDateTime.fromString(effective),
  );
}
