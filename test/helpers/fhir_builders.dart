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
