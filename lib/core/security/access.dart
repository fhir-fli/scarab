import 'package:scarab/core/security/roles.dart';

/// What a signed-in person may do with the records on this phone, written
/// as SMART App Launch v2 scopes (ACCESS-ROLES.md, "How a role is written
/// down, and how it is enforced").
///
/// SMART App Launch 2.2.0, "Scopes and Launch Context" (read 2026-12-13 at
/// hl7.org/fhir/smart-app-launch/STU2.2/scopes-and-launch-context.html): a
/// scope is a context, a resource type or `*`, and the letters c (create),
/// r (read), u (update), d (delete), s (search); "Valid suffixes are a
/// subset of the in-order string `.cruds`", and "a request of `.dus` is not
/// a defined scope request". `Observation.rs` is "equivalent to
/// `Observation.r Observation.s`", so a person's scopes are a union.
///
/// Deny unless allowed (NIST SP 1800-3 Vol C §8.2.1, as ACCESS-ROLES
/// cites): a type no scope names is refused, so a new kind of record is
/// closed until a role is given it. That is why no role is given `*`: the
/// spec says a wildcard asks for "all data for all available FHIR
/// resources, both now _and in the future_".
enum Interaction {
  create('c'),
  read('r'),
  update('u'),
  delete('d'),
  search('s');

  const Interaction(this.letter);

  final String letter;
}

/// One SMART v2 clinical scope in the `user/` context: [interactions] on
/// [resourceType].
class Scope {
  const Scope._(this.resourceType, this.interactions);

  /// Reads `user/Patient.crus`. Throws [FormatException] on anything else:
  ///
  /// - another context. `patient/` is for an app launched on one patient
  ///   and `system/` for a backend service; a person signed in on the phone
  ///   is the `user/` case.
  /// - `*`: see [Interaction] for why no role is given it.
  /// - letters out of order, repeated or unknown, and the v1 forms
  ///   (`.read`, `.write`, `.*`).
  /// - a scope narrowed by a search (`?category=…`). Nothing here enforces
  ///   one yet, and a narrowed scope read as the plain one would open more
  ///   than it says.
  factory Scope.parse(String text) {
    final match = _grammar.firstMatch(text);
    if (match == null || match.group(2)!.isEmpty) {
      throw FormatException('Not a user-level SMART v2 scope', text);
    }
    final letters = match.group(2)!;
    return Scope._(match.group(1)!, {
      for (final i in Interaction.values)
        if (letters.contains(i.letter)) i,
    });
  }

  /// `user/`, a resource type name, then a non-empty subset of `cruds` in
  /// that order and nothing after.
  static final _grammar = RegExp(r'^user/([A-Z][A-Za-z]+)\.(c?r?u?d?s?)$');

  final String resourceType;
  final Set<Interaction> interactions;

  bool allows(Interaction interaction, String type) =>
      type == resourceType && interactions.contains(interaction);

  @override
  String toString() =>
      'user/$resourceType.${[
        for (final i in Interaction.values)
          if (interactions.contains(i)) i.letter,
      ].join()}';
}

/// The resource types of the FHIR R4B Patient compartment: every type
/// whose records can be about a patient. CompartmentDefinition/patient,
/// version 4.3.0 (`compartmentdefinition-patient.json` in the R4B
/// examples), the 66 types it gives a parameter, less AuditEvent: the log
/// of who looked is reviewed on the main server (Grey 2026-12-13), not by a
/// clinician, and is written only by the app itself.
const patientCompartmentTypes = [
  'Account',
  'AdverseEvent',
  'AllergyIntolerance',
  'Appointment',
  'AppointmentResponse',
  'Basic',
  'BodyStructure',
  'CarePlan',
  'CareTeam',
  'ChargeItem',
  'Claim',
  'ClaimResponse',
  'ClinicalImpression',
  'Communication',
  'CommunicationRequest',
  'Composition',
  'Condition',
  'Consent',
  'Coverage',
  'CoverageEligibilityRequest',
  'CoverageEligibilityResponse',
  'DetectedIssue',
  'DeviceRequest',
  'DeviceUseStatement',
  'DiagnosticReport',
  'DocumentManifest',
  'DocumentReference',
  'Encounter',
  'EnrollmentRequest',
  'EpisodeOfCare',
  'ExplanationOfBenefit',
  'FamilyMemberHistory',
  'Flag',
  'Goal',
  'Group',
  'ImagingStudy',
  'Immunization',
  'ImmunizationEvaluation',
  'ImmunizationRecommendation',
  'Invoice',
  'List',
  'MeasureReport',
  'Media',
  'MedicationAdministration',
  'MedicationDispense',
  'MedicationRequest',
  'MedicationStatement',
  'MolecularSequence',
  'NutritionOrder',
  'Observation',
  'Patient',
  'Person',
  'Procedure',
  'Provenance',
  'QuestionnaireResponse',
  'RelatedPerson',
  'RequestGroup',
  'ResearchSubject',
  'RiskAssessment',
  'Schedule',
  'ServiceRequest',
  'Specimen',
  'SupplyDelivery',
  'SupplyRequest',
  'VisionPrescription',
];

/// The record types a clinician may create, change and delete, as the
/// main server has them (fhirant `role_scopes.dart` clinicianWriteTypes,
/// #214, 5a58168; Grey 2026-12-26 "yes" to the same on phones): the 65
/// [patientCompartmentTypes] less 20, plus Task (an order's progress; R4B
/// gives Task no Patient compartment parameter). Left out, read and
/// searched only:
/// - Patient: registered and corrected, never deleted; its links (a
///   merge) never changed on a phone ([FhirStore] refuses them);
/// - billing: Account, ChargeItem, Claim, ClaimResponse, Coverage,
///   CoverageEligibilityRequest, CoverageEligibilityResponse,
///   EnrollmentRequest, ExplanationOfBenefit, Invoice;
/// - Provenance (who saved what): created only, and only the record of the
///   notes copied from when a clinician signs their own note ([scopesOf],
///   copied_from_rule.dart); Person (links one person's records);
/// - booking: Appointment, AppointmentResponse, Schedule;
/// - Group, MeasureReport, ResearchSubject, Basic: administration,
///   reporting, research, and a type for anything else.
/// Copied, not imported: fhirant_server does not export it.
/// access_test checks it against the compartment and the 20 by name.
const clinicianWriteTypes = [
  'AdverseEvent',
  'AllergyIntolerance',
  'BodyStructure',
  'CarePlan',
  'CareTeam',
  'ClinicalImpression',
  'Communication',
  'CommunicationRequest',
  'Composition',
  'Condition',
  'Consent',
  'DetectedIssue',
  'DeviceRequest',
  'DeviceUseStatement',
  'DiagnosticReport',
  'DocumentManifest',
  'DocumentReference',
  'Encounter',
  'EpisodeOfCare',
  'FamilyMemberHistory',
  'Flag',
  'Goal',
  'ImagingStudy',
  'Immunization',
  'ImmunizationEvaluation',
  'ImmunizationRecommendation',
  'List',
  'Media',
  'MedicationAdministration',
  'MedicationDispense',
  'MedicationRequest',
  'MedicationStatement',
  'MolecularSequence',
  'NutritionOrder',
  'Observation',
  'Procedure',
  'QuestionnaireResponse',
  'RelatedPerson',
  'RequestGroup',
  'RiskAssessment',
  'ServiceRequest',
  'Specimen',
  'SupplyDelivery',
  'SupplyRequest',
  'Task',
  'VisionPrescription',
];

/// The types a chart names who did something and where by: the targets
/// of Procedure.performer.actor and Procedure.location that are not in the
/// Patient compartment (R4B `profiles-resources.json`).
const whoAndWhereTypes = [
  'Device',
  'Location',
  'Organization',
  'Practitioner',
  'PractitionerRole',
];

/// The scopes each role gives (ACCESS-ROLES "Roles", table "Sees / Does").
List<String> scopesOf(ScarabRole role) => switch (role) {
  // "Every standard chart"; "Records care": sees every type about a
  // patient, and writes the clinical ones ([clinicianWriteTypes]).
  // Patients: registers and corrects, never deletes. Types a chart uses
  // that are not in the compartment:
  // - Medication, which a MedicationRequest can point to;
  // - who and where, read by reference to name them (Procedures:
  //   performer and location): read only, never searched or written.
  //   A person's own Practitioner and PractitionerRole are still written
  //   on this phone, but by the session through the device store, past
  //   these checks: both when the person is added (session.dart
  //   _practitionerFor, _saveRole), and the PractitionerRole alone when
  //   their occupation or specialty changes (_saveRole).
  ScarabRole.clinician => [
    for (final type in patientCompartmentTypes)
      if (type == 'Patient')
        'user/Patient.crus'
      // The record of the notes they copied from, made when they sign
      // their own note (Grey 2026-12-27; fhirant #227 gives the same,
      // `cu` there only because a phone sends what it saved up as PUTs).
      // FhirStore lets no other Provenance through, nor a create over one
      // held; with no u or d, one made is never changed or deleted.
      else if (type == 'Provenance')
        'user/Provenance.crs'
      else if (!clinicianWriteTypes.contains(type))
        'user/$type.rs',
    for (final type in clinicianWriteTypes) 'user/$type.cruds',
    'user/Medication.rs',
    for (final type in whoAndWhereTypes) 'user/$type.r',
  ],
  // Sees "Name, date of birth, age, sex, photo, record number"; registers
  // and finds patients (merging them is the main server administrator's,
  // fhirant #214); and keeps patient lists (List). Not
  // "Chart contents: problems, vitals, notes, medicines". A Patient is
  // never deleted, so no d. And the caregiver of a child they register
  // (RelatedPerson, as HL7 v2 registration carries next of kin in NK1):
  // Grey 2026-12-14.
  ScarabRole.registration => [
    'user/Patient.crus',
    'user/RelatedPerson.crus',
    'user/List.cruds',
  ],
  // "Restricted records, on protection-role phones only": Scarab holds no
  // restricted records yet (SECURITY-MODEL §7.12), so nothing.
  ScarabRole.protection => [],
};

/// What one person may do: the union of their roles' scopes. Being able to
/// add people adds nothing on charts (ACCESS-ROLES: it "does not open
/// charts").
class Access {
  Access(Iterable<String> scopes)
    : scopes = List.unmodifiable(scopes.map(Scope.parse));

  factory Access.of(Set<ScarabRole> roles) => Access([
    for (final role in ScarabRole.values)
      if (roles.contains(role)) ...scopesOf(role),
  ]);

  /// Nothing at all.
  static final none = Access(const []);

  final List<Scope> scopes;

  bool allows(Interaction interaction, String resourceType) =>
      scopes.any((s) => s.allows(interaction, resourceType));
}

/// The store refused [interaction] on [resourceType] for the person signed
/// in. The person is known on this phone, so they are told it was refused
/// (FHIR R4B security.html, "Access Denied Response Handling": 403 is for
/// a user known well enough to receive that information).
class AccessRefused implements Exception {
  const AccessRefused(
    this.interaction,
    this.resourceType, {
    this.id,
    this.parameters,
    this.element,
    this.reason,
  });

  final Interaction interaction;
  final String resourceType;

  /// The record asked for, when there was one.
  final String? id;

  /// The search, when [interaction] is a refused search.
  final Map<String, List<String>>? parameters;

  /// The element whose change was refused, when the type itself may be
  /// written (`Patient.link`).
  final String? element;

  /// Why a record of a type the person may write was refused, when a rule
  /// on its content refused it (copied_from_rule.dart). Holds no patient
  /// data.
  final String? reason;

  @override
  String toString() =>
      'AccessRefused: ${interaction.name} '
      '$resourceType${id == null ? '' : '/$id'}'
      '${element == null ? '' : ' ($element)'}'
      '${reason == null ? '' : ': $reason'}';
}
