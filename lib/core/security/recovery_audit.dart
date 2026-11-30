import 'package:fhir_r4/fhir_r4.dart';
import 'package:scarab/core/security/sign_in_audit.dart';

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
///
/// No sentence is stored: what happened is in the codes, and each reader
/// is told it in their own language (bumblebee ADR-015). Whether a person
/// was added or given a new PIN is `entity.lifecycle`, from the bound value
/// set `object-lifecycle-events` (`CodeSystem-dicom-audit-lifecycle.json`,
/// read 2026-11-20): 1 "Origination / Creation", 3 "Amendment".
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
    agent: [_holder],
    source: _source,
  );

  /// In a recovery session, a new PIN was set for [practitionerId], or that
  /// person was added ([added]). Any other [change] is named in
  /// `entity.detail`, as [SignInAudit.changed] names it.
  static AuditEvent changed({
    required DateTime at,
    required String practitionerId,
    required String name,
    required bool added,
    AccountChange? change,
  }) => AuditEvent(
    type: _coding('110113', 'Security Alert'),
    subtype: [_coding('110137', 'User security Attributes Changed')],
    action: AuditEventAction.e,
    recorded: FhirInstant.fromDateTime(at.toUtc()),
    outcome: AuditEventOutcome.value0,
    agent: [_holder],
    source: _source,
    entity: [
      _person(
        practitionerId,
        name,
        added ? _lifecycle('1', 'Origination / Creation') : _amended,
        change,
      ),
    ],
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

  /// What a person is told about [event] at sign-in, read from its codes.
  static RecoveryNotice notice(AuditEvent event) {
    final subtype = event.subtype
        ?.where((c) => c.system?.valueString == dcm)
        .map((c) => c.code?.valueString)
        .firstOrNull;
    final entity = event.entity?.firstOrNull;
    final agent = event.agent.firstOrNull;
    final lifecycle = entity?.lifecycle;
    // A change made by a signed-in person (SignInAudit.changed) names what
    // changed in entity.detail; a change made in a recovery session has none.
    final change = entity?.detail
        ?.where((d) => d.type.valueString == SignInAudit.changeDetailType)
        .map((d) => (d.valueX as FhirString?)?.valueString)
        .firstOrNull;
    if (subtype == '110137' && change != null) {
      return RecoveryNotice(
        kind: switch (change) {
          'added' => RecoveryNoticeKind.addedBy,
          'pinReset' => RecoveryNoticeKind.pinResetBy,
          'ownPin' => RecoveryNoticeKind.ownPin,
          'biometricOn' || 'biometricOff' => RecoveryNoticeKind.ownSetting,
          'madeLead' => RecoveryNoticeKind.madeLeadBy,
          _ => RecoveryNoticeKind.other,
        },
        at: event.recorded.valueDateTime?.toLocal(),
        name: entity?.what?.display?.valueString,
        by: agent?.who?.display?.valueString ?? agent?.name?.valueString,
      );
    }
    final kind = switch (subtype) {
      '110127' => RecoveryNoticeKind.used,
      '110129' => RecoveryNoticeKind.replaced,
      '110137'
          when lifecycle?.system?.valueString == _lifecycleSystem &&
              lifecycle?.code?.valueString == '1' =>
        RecoveryNoticeKind.added,
      '110137' => RecoveryNoticeKind.pinSet,
      _ => RecoveryNoticeKind.other,
    };
    return RecoveryNotice(
      kind: kind,
      at: event.recorded.valueDateTime?.toLocal(),
      name: kind == RecoveryNoticeKind.replaced
          ? agent?.who?.display?.valueString ?? agent?.name?.valueString
          : entity?.what?.display?.valueString,
    );
  }

  static const _lifecycleSystem =
      'http://terminology.hl7.org/CodeSystem/dicom-audit-lifecycle';

  static Coding _lifecycle(String code, String display) => Coding(
    system: FhirUri(_lifecycleSystem),
    code: FhirCode(code),
    display: FhirString(display),
  );

  static final Coding _amended = _lifecycle('3', 'Amendment');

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

  static AuditEventEntity _person(
    String practitionerId,
    String name,
    Coding lifecycle, [
    AccountChange? change,
  ]) => AuditEventEntity(
    what: Reference(
      reference: FhirString('Practitioner/$practitionerId'),
      display: FhirString(name),
    ),
    lifecycle: lifecycle,
    detail: change == null
        ? null
        : [
            AuditEventDetail(
              type: FhirString(SignInAudit.changeDetailType),
              valueX: FhirString(change.name),
            ),
          ],
  );
}

/// What a security AuditEvent says happened. The first four come from a
/// recovery session; the `By` kinds from a lead who was signed in.
enum RecoveryNoticeKind {
  used,
  pinSet,
  added,
  replaced,
  addedBy,
  pinResetBy,
  madeLeadBy,

  /// A person chose their own new PIN. Nobody else is told.
  ownPin,

  /// Fingerprint or face sign-in turned on or off. It is only ever on with
  /// one person on the phone, so there is nobody else to tell.
  ownSetting,
  other,
}

/// A security AuditEvent, read for showing: [name] is the person a PIN was
/// set for, who was added or made a lead, or who replaced the code; [by]
/// is who did it, when they were signed in.
class RecoveryNotice {
  const RecoveryNotice({required this.kind, this.at, this.name, this.by});

  final RecoveryNoticeKind kind;
  final DateTime? at;
  final String? name;
  final String? by;
}
