import 'dart:convert';

import 'package:fhir_r4/fhir_r4.dart';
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
/// A search is DICOM 110112 "Query", logged by what was searched for, not by
/// the list it returned (ASTM E2147 §3.1.18.1, as ACCESS-ROLES cites): an
/// entity of type 2 (System Object), role 24 (Query), the query in
/// `entity.query`, action E, as the R4B example `audit-event-example-search`
/// does.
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
    agent: [_treating(person)],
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
    agent: [_treating(person)],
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
          code: FhirCode('24'),
          display: FhirString('Query'),
        ),
        query: FhirBase64Binary(
          base64.encode(utf8.encode(queryText(resourceType, parameters))),
        ),
      ),
    ],
  );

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

  /// The chart left the screen: the page on it is closed.
  void chartClosed();

  /// A search of [resourceType] with [parameters] ran.
  void searched(String resourceType, Map<String, List<String>> parameters);
}
