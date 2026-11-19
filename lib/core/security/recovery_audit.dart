import 'package:fhir_r4/fhir_r4.dart';

/// The AuditEvents written when the recovery code is used or replaced.
///
/// NIST SP 800-63B-4 §4.2.3 (read from the PDF 2026-11-19): "account
/// recovery SHALL cause a notification to be sent to the subscriber or their
/// designee"; §4.2.1.1: issuing a replacement code "SHALL result in an
/// account recovery notification". These records are that notification:
/// every account is shown them at its next sign-in until acknowledged.
///
/// Codes, from the R4B core package (`hl7.fhir.r4b.core#4.3.0`,
/// `ValueSet-audit-event-type.json`, `ValueSet-audit-event-sub-type.json`;
/// displays from `CodeSystem-dicom-dcim.json`, read 2026-11-19):
/// - type DCM 110113 "Security Alert";
/// - subtype DCM 110127 "Emergency Override Started" for a use of the code;
/// - subtype DCM 110137 "User security Attributes Changed" for each PIN set
///   or account added in the recovery session;
/// - subtype DCM 110129 "Security Configuration" for a replaced code.
/// Shape follows the base example `audit-event-example-logout.json`
/// (agent type extra-security-role-type `humanuser`, action E, outcome 0).
abstract final class RecoveryAudit {
  static const dcm = 'http://dicom.nema.org/resources/ontology/DCM';

  /// The `type` search value for every recovery AuditEvent.
  static const typeSearch = '$dcm|110113';

  /// The recovery code was used: the old code is now void and a new one
  /// issued.
  static AuditEvent used({required DateTime at}) => AuditEvent(
    type: _coding('110113', 'Security Alert'),
    subtype: [_coding('110127', 'Emergency Override Started')],
    action: AuditEventAction.e,
    recorded: FhirInstant.fromDateTime(at.toUtc()),
    outcome: AuditEventOutcome.value0,
    outcomeDesc: FhirString(
      'The recovery code was used. A new code was issued.',
    ),
    agent: [_holder],
    source: _source,
  );

  /// In a recovery session, a new PIN was set for [practitionerId], or that
  /// person was added ([added]).
  static AuditEvent changed({
    required DateTime at,
    required String practitionerId,
    required String name,
    required bool added,
  }) => AuditEvent(
    type: _coding('110113', 'Security Alert'),
    subtype: [_coding('110137', 'User security Attributes Changed')],
    action: AuditEventAction.e,
    recorded: FhirInstant.fromDateTime(at.toUtc()),
    outcome: AuditEventOutcome.value0,
    outcomeDesc: FhirString(
      added
          ? 'With the recovery code, $name was added.'
          : 'With the recovery code, a new PIN was set for $name.',
    ),
    agent: [_holder],
    source: _source,
    entity: [_person(practitionerId, name)],
  );

  /// The code was replaced by [practitionerId], who was signed in.
  static AuditEvent replaced({
    required DateTime at,
    required String practitionerId,
    required String name,
  }) => AuditEvent(
    type: _coding('110113', 'Security Alert'),
    subtype: [_coding('110129', 'Security Configuration')],
    action: AuditEventAction.e,
    recorded: FhirInstant.fromDateTime(at.toUtc()),
    outcome: AuditEventOutcome.value0,
    outcomeDesc: FhirString('Recovery code replaced by $name.'),
    agent: [
      AuditEventAgent(
        type: _humanUser,
        who: Reference(
          reference: FhirString('Practitioner/$practitionerId'),
          display: FhirString(name),
        ),
        name: FhirString(name),
        requestor: FhirBoolean(true),
      ),
    ],
    source: _source,
  );

  /// What a person is told about [event] at sign-in.
  static String describe(AuditEvent event) {
    final when = event.recorded.valueDateTime?.toLocal();
    final what = event.outcomeDesc?.valueString ?? 'Recovery code event.';
    return when == null ? what : '$what (${_date(when)})';
  }

  static String _date(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} '
        '${two(t.hour)}:${two(t.minute)}';
  }

  static Coding _coding(String code, String display) => Coding(
    system: FhirUri(dcm),
    code: FhirCode(code),
    display: FhirString(display),
  );

  static final _humanUser = CodeableConcept(
    coding: [
      Coding(
        system: FhirUri(
          'http://terminology.hl7.org/CodeSystem/extra-security-role-type',
        ),
        code: FhirCode('humanuser'),
        display: FhirString('Human User'),
      ),
    ],
  );

  static final _holder = AuditEventAgent(
    type: _humanUser,
    name: FhirString('Holder of the recovery code'),
    requestor: FhirBoolean(true),
  );

  static final _source = AuditEventSource(
    observer: Reference(display: FhirString('Scarab on this device')),
    type: [
      Coding(
        system: FhirUri(
          'http://terminology.hl7.org/CodeSystem/security-source-type',
        ),
        code: FhirCode('1'),
        display: FhirString('User Device'),
      ),
    ],
  );

  static AuditEventEntity _person(String practitionerId, String name) =>
      AuditEventEntity(
        what: Reference(
          reference: FhirString('Practitioner/$practitionerId'),
          display: FhirString(name),
        ),
      );
}
