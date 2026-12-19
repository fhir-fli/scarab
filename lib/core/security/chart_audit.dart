import 'dart:convert';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:scarab/core/security/access.dart';
import 'package:scarab/core/security/sign_in_audit.dart';

/// The AuditEvents written when a chart page is shown and when patients are
/// searched for: the log of who looked (ACCESS-ROLES.md, "The log of who
/// looked").
///
/// Why not IHE Basic Audit Log Patterns `PatientRead`, which ACCESS-ROLES
/// first named: that profile is for "a RESTful Read action" (package
/// `ihe.iti.balp#1.1.4`, `StructureDefinition-IHE.BasicAudit.Read.json`,
/// read 2026-12-10) and requires a client and a server agent, each with a
/// network address (1..1). A chart page here is drawn from the phone's own
/// store, with no request and no server, so there is nothing true to put
/// there. DICOM PS3.15 A.5.3.14 "Patient Record" (read 2026-12-10) is the
/// event for "a patient record being created, modified, accessed, or
/// deleted": event 110110, action R for a read, the person who looked, and
/// the patient as a participant object of type 1 (Person), role 1
/// (Patient), with the patient's name; its network fields are optional.
/// 110110 "Patient Record" is in the R4B `audit-event-type` value set
/// (`hl7.fhir.r4b.core#4.3.0`, `ValueSet-audit-event-type.json`).
///
/// Patient Record's participant is "the person or process accessing or
/// manipulating the data. If both are known, then two active participants
/// shall be included (both the person and the process)": the person, and
/// Scarab on this phone as DCM 110150 "Application".
///
/// A search is DICOM PS3.15 A.5.3.10 "Query" (read 2026-12-10): "the event
/// of a Query being issued", recording "merely ... the fact that a query was
/// issued", not what it returned; its Note 2 allows non-DICOM queries. It
/// is logged by what was searched for, as ACCESS-ROLES asks (ASTM E2147
/// §3.1.18.1, as cited there). Event 110112, action E ("Shall be: E
/// Execute"); participants: the process issuing the query (110153 "Source
/// Role ID": Scarab), the process that responds (110152 "Destination Role
/// ID": the store on the phone), and the person who asked (requestor);
/// the object: type 2 (System Object), role 3 (Report, "Shall be"), and
/// the query "in the format of the protocol used", here a FHIR search
/// (`Patient?name=ok`). The object id A.5.3.10 asks for is a DICOM SOP
/// Class UID, which a FHIR search has none of, so it is left out.
///
/// Each page shown writes two entries: one when it opens (period start
/// only), so a page is logged even if the app dies while it is open, and
/// one when it closes (period start and end), for the time spent on it
/// (E2147 §7.1, as ACCESS-ROLES cites).
abstract final class ChartAudit {
  /// `entity.detail.type` naming the chart page shown: a `ChartSection`
  /// name (overview, notes, meds…).
  static const pageDetailType = 'chart-page';

  /// `entity.detail.type` saying whether the entry marks the page opening
  /// or closing: [opened] or [closed].
  static const viewDetailType = 'chart-view';
  static const opened = 'opened';
  static const closed = 'closed';

  /// The `type` search values.
  static const patientRecordSearch = '${SignInAudit.dcm}|110110';
  static const querySearch = '${SignInAudit.dcm}|110112';

  /// [person] was shown [page] of [patient]'s chart from [start]; [end] is
  /// set on the entry written when the page closed.
  static AuditEvent pageShown({
    required DateTime at,
    required AuditPerson person,
    required String deviceId,
    required SignInMethod method,
    required ChartPatient patient,
    required String page,
    required DateTime start,
    DateTime? end,
  }) => AuditEvent(
    type: _dcm('110110', 'Patient Record'),
    action: AuditEventAction.r,
    period: Period(
      start: FhirDateTime.fromDateTime(start.toUtc()),
      end: end == null ? null : FhirDateTime.fromDateTime(end.toUtc()),
    ),
    recorded: FhirInstant.fromDateTime(at.toUtc()),
    outcome: AuditEventOutcome.value0,
    agent: [_treating(person), _process(deviceId, '110150', 'Application')],
    source: SignInAudit.sourceOf(deviceId),
    entity: [
      AuditEventEntity(
        what: Reference(
          reference: FhirString('Patient/${patient.id}'),
          type: FhirUri('Patient'),
        ),
        type: Coding(
          system: FhirUri(_entityTypeSystem),
          code: FhirCode('1'),
          display: FhirString('Person'),
        ),
        role: Coding(
          system: FhirUri(_objectRoleSystem),
          code: FhirCode('1'),
          display: FhirString('Patient'),
        ),
        lifecycle: Coding(
          system: FhirUri(SignInAudit.lifecycleSystem),
          code: FhirCode('6'),
          display: FhirString('Access / Use'),
        ),
        name: patient.name == null ? null : FhirString(patient.name),
        detail: [
          AuditEventDetail(
            type: FhirString(pageDetailType),
            valueX: FhirString(page),
          ),
          AuditEventDetail(
            type: FhirString(viewDetailType),
            valueX: FhirString(end == null ? opened : closed),
          ),
          AuditEventDetail(
            type: FhirString('authentication-method'),
            valueX: FhirString(method.code),
          ),
        ],
      ),
    ],
  );

  /// [person] was shown [page] at [at], naming [patient] among others
  /// (HIPAA session 2026-12-19: log each view of a page that names
  /// patients, as chart pages are). One entry per patient named, as IHE
  /// Basic Audit Log Patterns 1.1.4 PatientQuery asks ("one AuditEvent is
  /// created for every Patient identified", read in
  /// StructureDefinition-IHE.BasicAudit.PatientQuery.json); its entity is
  /// shaped as in [pageShown], with the page detail ([syncPage]).
  static AuditEvent listShown({
    required DateTime at,
    required AuditPerson person,
    required String deviceId,
    required SignInMethod method,
    required ChartPatient patient,
    required String page,
  }) => AuditEvent(
    type: _dcm('110110', 'Patient Record'),
    action: AuditEventAction.r,
    period: Period(start: FhirDateTime.fromDateTime(at.toUtc())),
    recorded: FhirInstant.fromDateTime(at.toUtc()),
    outcome: AuditEventOutcome.value0,
    agent: [_treating(person), _process(deviceId, '110150', 'Application')],
    source: SignInAudit.sourceOf(deviceId),
    entity: [
      AuditEventEntity(
        what: Reference(
          reference: FhirString('Patient/${patient.id}'),
          type: FhirUri('Patient'),
        ),
        type: Coding(
          system: FhirUri(_entityTypeSystem),
          code: FhirCode('1'),
          display: FhirString('Person'),
        ),
        role: Coding(
          system: FhirUri(_objectRoleSystem),
          code: FhirCode('1'),
          display: FhirString('Patient'),
        ),
        lifecycle: Coding(
          system: FhirUri(SignInAudit.lifecycleSystem),
          code: FhirCode('6'),
          display: FhirString('Access / Use'),
        ),
        name: patient.name == null ? null : FhirString(patient.name),
        detail: [
          AuditEventDetail(
            type: FhirString(pageDetailType),
            valueX: FhirString(page),
          ),
          AuditEventDetail(
            type: FhirString('authentication-method'),
            valueX: FhirString(method.code),
          ),
        ],
      ),
    ],
  );

  /// The `chart-page` value of the Sync page's entries ([listShown]).
  static const syncPage = 'sync';

  /// [person] searched [resourceType] with [parameters].
  static AuditEvent searched({
    required DateTime at,
    required AuditPerson person,
    required String deviceId,
    required String resourceType,
    required Map<String, List<String>> parameters,
  }) => AuditEvent(
    type: _dcm('110112', 'Query'),
    action: AuditEventAction.e,
    recorded: FhirInstant.fromDateTime(at.toUtc()),
    outcome: AuditEventOutcome.value0,
    agent: [
      _process(deviceId, '110153', 'Source Role ID'),
      _process(
        deviceId,
        '110152',
        'Destination Role ID',
        display: 'The record store of Scarab on this device',
      ),
      _treating(person),
    ],
    source: SignInAudit.sourceOf(deviceId),
    entity: [
      AuditEventEntity(
        type: Coding(
          system: FhirUri(_entityTypeSystem),
          code: FhirCode('2'),
          display: FhirString('System Object'),
        ),
        role: Coding(
          system: FhirUri(_objectRoleSystem),
          code: FhirCode('3'),
          display: FhirString('Report'),
        ),
        query: FhirBase64Binary(
          base64.encode(utf8.encode(queryText(resourceType, parameters))),
        ),
      ),
    ],
  );

  /// The `type` and `subtype` search values for a refusal.
  static const securityAlertSearch = '${SignInAudit.dcm}|110113';
  static const restrictedSearch = '${SignInAudit.dcm}|110132';

  /// `entity.detail.type` of the refusal's free-text description, the name
  /// DICOM gives it.
  static const alertDescription = 'Alert Description';

  /// `entity.detail.type` naming what was refused: [Interaction] name.
  static const interactionDetailType = 'scarab-interaction';

  /// [person] was refused [refusal]: their roles do not allow it.
  ///
  /// DICOM PS3.15 A.5.3.11 "Security Alert" (read 2026-12-13 at
  /// dicom.nema.org, current edition), subtype 110132 "Use of Restricted
  /// Function": "A use of a restricted function has been attempted"
  /// (`CodeSystem-dicom-dcim.json` in R4B; in the R4B
  /// `audit-event-sub-type` value set). Action "Shall be: E Execute". The
  /// outcome is the alert's severity: "A Minor or Serious failure indicates
  /// that mitigation efforts were effective in maintaining system
  /// security", and the call was stopped, so 4 Minor failure. The alert
  /// subject is "Shall be: 2 System Object", identified by "the URI of the
  /// file or other resource that is the subject of the alert" (the record,
  /// `Patient/123`, or the search, `Observation?patient=123`), with a
  /// detail "Alert Description" in free text. ParticipantObjectName is
  /// mandatory there too ("M"): `entity.name`, the same words, or "A new
  /// List" for a refused create of a record with no id, which names no
  /// instance and so has no `what` (R4B: `what` "Identifies a specific
  /// instance of the entity").
  ///
  /// This is the refusal IHE BALP asks for ("Authorization failures should
  /// follow FHIR core Access Denied"), written as the security event DICOM
  /// names, since a refused call never reached the record: a Patient
  /// Record entry (110110) needs the patient, which a refused read of an
  /// Observation never learnt.
  static AuditEvent refused({
    required DateTime at,
    required AuditPerson person,
    required String deviceId,
    required AccessRefused refusal,
  }) {
    // The record, or the search; a refused create of a record with no id
    // yet names no instance, so it has no `what`, only its name.
    final subject = refusal.id != null
        ? '${refusal.resourceType}/${refusal.id}'
        : refusal.interaction == Interaction.search
        ? queryText(refusal.resourceType, refusal.parameters ?? const {})
        : null;
    return AuditEvent(
      type: _dcm('110113', 'Security Alert'),
      subtype: [_dcm('110132', 'Use of Restricted Function')],
      action: AuditEventAction.e,
      recorded: FhirInstant.fromDateTime(at.toUtc()),
      outcome: AuditEventOutcome.value4,
      outcomeDesc: FhirString(
        'Refused: ${refusal.interaction.name} ${refusal.resourceType}; '
        'not allowed by the roles of the person signed in',
      ),
      agent: [_treating(person), _process(deviceId, '110150', 'Application')],
      source: SignInAudit.sourceOf(deviceId),
      entity: [
        AuditEventEntity(
          what: subject == null
              ? null
              : Reference(reference: FhirString(subject)),
          type: Coding(
            system: FhirUri(_entityTypeSystem),
            code: FhirCode('2'),
            display: FhirString('System Object'),
          ),
          // ParticipantObjectName is "M" in A.5.3.11.
          name: FhirString(subject ?? 'A new ${refusal.resourceType}'),
          detail: [
            AuditEventDetail(
              type: FhirString(alertDescription),
              valueX: FhirString(
                '${_rolesText(person)}; may not '
                '${refusal.interaction.name} ${refusal.resourceType}',
              ),
            ),
            AuditEventDetail(
              type: FhirString(interactionDetailType),
              valueX: FhirString(refusal.interaction.name),
            ),
          ],
        ),
      ],
    );
  }

  static String _rolesText(AuditPerson person) => person.roleCodes.isEmpty
      ? 'No role'
      : 'Roles: ${person.roleCodes.join(' ')}';

  /// The search as a FHIR search would be written, relative to the store:
  /// `Patient?name=ok`.
  static String queryText(
    String resourceType,
    Map<String, List<String>> parameters,
  ) {
    final pairs = [
      for (final MapEntry(:key, :value) in parameters.entries)
        for (final v in value)
          '${Uri.encodeQueryComponent(key)}=${Uri.encodeQueryComponent(v)}',
    ];
    return pairs.isEmpty ? resourceType : '$resourceType?${pairs.join('&')}';
  }

  /// [person], acting for treatment: the only purpose there is until
  /// emergency opening is built (ACCESS-ROLES, "Opening a chart outside
  /// your role"). v3 PurposeOfUse TREAT, the value set R4B
  /// AuditEvent.agent.purposeOfUse is bound to.
  static AuditEventAgent _treating(AuditPerson person) =>
      SignInAudit.user(person).copyWith(
        purposeOfUse: [
          CodeableConcept(
            coding: [
              Coding(
                system: FhirUri(
                  'http://terminology.hl7.org/CodeSystem/v3-ActReason',
                ),
                code: FhirCode('TREAT'),
                display: FhirString('treatment'),
              ),
            ],
          ),
        ],
      );

  /// Scarab on the phone [deviceId] as a process taking part, in the DICOM
  /// role [code].
  static AuditEventAgent _process(
    String deviceId,
    String code,
    String role, {
    String display = 'Scarab on this device',
  }) => AuditEventAgent(
    type: CodeableConcept(coding: [_dcm(code, role)]),
    who: Reference(
      type: FhirUri('Device'),
      identifier: SignInAudit.sourceOf(deviceId).observer.identifier,
      display: FhirString(display),
    ),
    requestor: FhirBoolean(false),
  );

  static const _entityTypeSystem =
      'http://terminology.hl7.org/CodeSystem/audit-entity-type';
  static const _objectRoleSystem =
      'http://terminology.hl7.org/CodeSystem/object-role';

  static Coding _dcm(String code, String display) => Coding(
    system: FhirUri(SignInAudit.dcm),
    code: FhirCode(code),
    display: FhirString(display),
  );
}

/// The patient a chart page showed: their record id and the name shown.
class ChartPatient {
  const ChartPatient({required this.id, this.name});

  final String id;
  final String? name;
}

/// Where screens report what they showed, so it is logged
/// ([ChartAudit]). The app's is the session (`chartLogProvider`).
abstract interface class ChartLog {
  /// [page] of [patient]'s chart is now the one on screen. The page shown
  /// before it, if any, is closed first; the same page again is nothing.
  void pageShown(ChartPatient patient, String page);

  /// [patientId]'s chart left the screen: its page on screen is closed.
  /// Another patient's page, opened since, is left open.
  void chartClosed(String patientId);

  /// A search of [resourceType] with [parameters] ran.
  void searched(String resourceType, Map<String, List<String>> parameters);

  /// The Sync page was shown, naming [patients] ([ChartAudit.listShown]).
  void syncShown(List<ChartPatient> patients);
}
