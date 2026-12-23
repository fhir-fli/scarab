import 'package:fhir_r4/fhir_r4.dart';
import 'package:scarab/core/fhir/specialty.dart';
import 'package:scarab/core/security/account_registry.dart';
import 'package:scarab/core/security/person_id.dart';
import 'package:scarab/core/security/roles.dart';

/// The AuditEvents written for signing in and out, and for changes to who
/// may sign in.
///
/// What must be recorded, HL7 EHR System Functional Model R2.1.1 (package
/// `hl7.ehrs.uv.ehrsfmr2` 2.1.1, read 2026-11-25):
/// - TI.2.1.2.2-01: "audit each occurrence of user authentication at logon
///   (start session)", with the user, the date and time, and "the method of
///   user authentication";
/// - TI.2.1.2.5-01: "audit each occurrence of user logout (end session)";
///   -08 SHOULD "capture how the session ended (e.g., user logout,
///   timeout, loss of connection, administrator logout, system failure)";
/// - TI.2.1.2.7-01: "audit each occurrence when user access is
///   unsuccessful (denied)";
/// - TI.1.2-02: authorization actions audited as security events.
/// HL7 TI.2.1.2.3-08 and TI.2.1.2.4-09 also say to "capture the new
/// password". That is not done: a PIN is never written anywhere, only that
/// it changed (SCREEN-SIGN-IN.md section 3).
///
/// Codes, from the R4B core package (`hl7.fhir.r4b.core#4.3.0`,
/// `ValueSet-audit-event-type.json`, `ValueSet-audit-event-sub-type.json`,
/// displays from `CodeSystem-dicom-dcim.json`, read 2026-11-25):
/// - sign-in: type DCM 110114 "User Authentication", subtype 110122
///   "Login", as in the base example `audit-event-example-login.json`;
/// - sign-out: the same type, subtype 110123 "Logout"
///   (`audit-event-example-logout.json`);
/// - outcome (`audit-event-outcome`): 0 success, 4 "Minor failure" for a
///   wrong PIN, 8 "Serious failure" for the wrong PIN that stopped it and
///   for a sign-in key the phone no longer holds;
/// - a person added, a PIN set, an occupation changed: type 110113
///   "Security Alert", subtype 110137 "User security Attributes Changed",
///   as the recovery events are (`RecoveryAudit`), so each person on the
///   device is told;
/// - roles given or taken, the ability to add people among them: the same
///   type, subtype 110136
///   "Security Roles Changed" ("Security roles have been changed",
///   `CodeSystem-dicom-dcim.json`, read 2026-12-13). Giving or taking a
///   role is an access-control change and is logged (ACCESS-ROLES "Roles",
///   PASS AC ACG-3).
///
/// - joining this phone to a main server (SCREEN-JOIN): the same type,
///   subtype 110128 "Network Configuration" ("Network configuration has
///   been changed", `CodeSystem-dicom-dcim.json` in hl7.fhir.r4.examples
///   4.0.1, read 2026-12-14): it changes where the phone's records and log
///   go. Outcome 0 when the main server took the phone, 4 when it did not,
///   so a join to a server answering with another certificate is on record.
///   No one else on the phone is told: no notice for it was designed.
///
/// The person who acted carries their roles and occupation in
/// `agent.role`, "The security role that the user was acting under" (R4B
/// AuditEvent.agent.role, `profiles-resources.json`), as IHE BALP's example
/// `AuditEvent-ex-auditPoke-SAML-QDI-Comp` puts the user's role there
/// (`ihe.iti.balp#1.1.4`, read 2026-12-13).
///
/// How a session ended has no code in the R4B audit sub-type value set
/// (DICOM 110120–110142 and restful-interaction, read) nor in IHE Basic
/// Audit Log Patterns (package `ihe.iti.balp`, 43 files, no logout pattern;
/// read 2026-11-25). The sub-type binding is extensible, so it is a second
/// subtype coding from [sessionEndSystem].
abstract final class SignInAudit {
  static const dcm = 'http://dicom.nema.org/resources/ontology/DCM';

  /// The `type` search value for sign-in and sign-out events.
  static const typeSearch = '$dcm|110114';

  /// Scarab's own codes for how a session ended (see the class comment).
  static const sessionEndSystem =
      'https://fhirfli.dev/scarab/CodeSystem/session-end';

  /// The search parameters for every entry naming [personId] as the one
  /// who acted, on whichever phone it was written: `agent:identifier`
  /// (R4B search.html, `:identifier` on a reference), so it finds them
  /// even where each phone has its own Practitioner record for the person.
  static Map<String, List<String>> byPerson(String personId) => {
    'agent:identifier': [PersonId.token(personId)],
  };

  /// A sign-in attempt by [person], on the phone [deviceId].
  static AuditEvent signIn({
    required DateTime at,
    required AuditPerson person,
    required String deviceId,
    required SignInOutcome outcome,
    SignInMethod method = SignInMethod.pin,
  }) => AuditEvent(
    type: _dcm('110114', 'User Authentication'),
    subtype: [_dcm('110122', 'Login')],
    action: AuditEventAction.e,
    recorded: FhirInstant.fromDateTime(at.toUtc()),
    outcome: switch (outcome) {
      SignInOutcome.success => AuditEventOutcome.value0,
      SignInOutcome.wrongPin ||
      SignInOutcome.wrongBiometric => AuditEventOutcome.value4,
      SignInOutcome.pinStopped ||
      SignInOutcome.biometricStopped ||
      SignInOutcome.keyMissing => AuditEventOutcome.value8,
    },
    outcomeDesc: outcome == SignInOutcome.keyMissing
        ? FhirString('This phone no longer holds the key for this sign-in')
        : null,
    agent: [user(person)],
    source: sourceOf(deviceId),
    entity: [_method(method)],
  );

  /// [person]'s session ended, as [ended].
  static AuditEvent signOut({
    required DateTime at,
    required AuditPerson person,
    required String deviceId,
    required SessionEnd ended,
  }) => AuditEvent(
    type: _dcm('110114', 'User Authentication'),
    subtype: [
      _dcm('110123', 'Logout'),
      Coding(
        system: FhirUri(sessionEndSystem),
        code: FhirCode(ended.code),
        display: FhirString(ended.display),
      ),
    ],
    action: AuditEventAction.e,
    recorded: FhirInstant.fromDateTime(at.toUtc()),
    outcome: AuditEventOutcome.value0,
    agent: [user(person)],
    source: sourceOf(deviceId),
  );

  /// [by], signed in, changed [target]'s sign-in as [change].
  static AuditEvent changed({
    required DateTime at,
    required AuditPerson by,
    required AuditPerson target,
    required String deviceId,
    required AccountChange change,
  }) => AuditEvent(
    type: _dcm('110113', 'Security Alert'),
    subtype: [
      if (change == AccountChange.rolesChanged)
        _dcm('110136', 'Security Roles Changed')
      else
        _dcm('110137', 'User security Attributes Changed'),
    ],
    action: AuditEventAction.e,
    recorded: FhirInstant.fromDateTime(at.toUtc()),
    outcome: AuditEventOutcome.value0,
    agent: [user(by)],
    source: sourceOf(deviceId),
    entity: [
      AuditEventEntity(
        what: target.reference,
        lifecycle: Coding(
          system: FhirUri(lifecycleSystem),
          code: FhirCode(change == AccountChange.added ? '1' : '3'),
          display: FhirString(
            change == AccountChange.added
                ? 'Origination / Creation'
                : 'Amendment',
          ),
        ),
        detail: [
          AuditEventDetail(
            type: FhirString(changeDetailType),
            valueX: FhirString(change.name),
          ),
          // What they hold now, so the log says what was given or taken.
          if (change == AccountChange.rolesChanged ||
              change == AccountChange.added)
            AuditEventDetail(
              type: FhirString(rolesDetailType),
              // A FHIR string may not be empty (R4B string regex
              // `[ \r\n\t\S]+`): no role at all is written `none`.
              valueX: FhirString(
                target.roleCodes.isEmpty ? 'none' : target.roleCodes.join(' '),
              ),
            ),
          if (change == AccountChange.occupationChanged ||
              change == AccountChange.added)
            if (target.occupation case final o?)
              AuditEventDetail(
                type: FhirString(occupationDetailType),
                valueX: FhirString(
                  o.code == null ? o.title : '${o.code} ${o.title}',
                ),
              ),
          // A FHIR string may not be empty: no specialty is written `none`.
          if (change == AccountChange.specialtyChanged ||
              (change == AccountChange.added && target.specialty != null))
            AuditEventDetail(
              type: FhirString(specialtyDetailType),
              valueX: FhirString(switch (target.specialty) {
                final s? => '${s.code} ${s.english}',
                null => 'none',
              }),
            ),
        ],
      ),
    ],
  );

  /// [by] joined, or tried to join, the phone [deviceId] to the main server
  /// at [mainServer]; [failure] is why it did not, when it did not.
  static AuditEvent joinedMainServer({
    required DateTime at,
    required AuditPerson by,
    required String deviceId,
    required String mainServer,
    String? failure,
  }) => AuditEvent(
    type: _dcm('110113', 'Security Alert'),
    subtype: [_dcm(joinSubtype, 'Network Configuration')],
    action: AuditEventAction.e,
    recorded: FhirInstant.fromDateTime(at.toUtc()),
    outcome: failure == null
        ? AuditEventOutcome.value0
        : AuditEventOutcome.value4,
    outcomeDesc: failure == null ? null : FhirString(failure),
    agent: [user(by)],
    source: sourceOf(deviceId),
    entity: [
      AuditEventEntity(
        name: FhirString(mainServer),
        description: FhirString('The main server'),
      ),
    ],
  );

  /// The subtype of [joinedMainServer].
  static const joinSubtype = '110128';

  /// Whether [event] is a [joinedMainServer] entry.
  static bool isJoin(AuditEvent event) =>
      event.subtype?.any(
        (c) =>
            c.system?.valueString == dcm && c.code?.valueString == joinSubtype,
      ) ??
      false;

  /// `entity.detail.type` naming what changed: [AccountChange.name].
  static const changeDetailType = 'scarab-account-change';

  /// `entity.detail.type` for the roles the person holds after the change,
  /// space-separated: `addsPeople` and [ScarabRole.code]s, or `none`.
  static const rolesDetailType = 'scarab-roles';

  /// `entity.detail.type` for the person's occupation after the change.
  static const occupationDetailType = 'scarab-occupation';

  /// `entity.detail.type` for the person's specialty after the change:
  /// the SNOMED CT code and English term, or `none`.
  static const specialtyDetailType = 'scarab-specialty';

  static const lifecycleSystem =
      'http://terminology.hl7.org/CodeSystem/dicom-audit-lifecycle';

  /// The phone [deviceId] as the source of an entry: its id in
  /// `observer.identifier` (see AccountRegistry.deviceId), with the type
  /// Device, one of the targets R4B AuditEvent.source.observer allows
  /// (`hl7.fhir.r4b.core#4.3.0`, read 2026-12-05).
  static AuditEventSource sourceOf(String deviceId) => AuditEventSource(
    observer: Reference(
      type: FhirUri('Device'),
      identifier: PersonId.identifier(deviceId),
      display: FhirString('Scarab on this device'),
    ),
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

  /// The method of authentication (HL7 TI.2.1.2.2-08), through the phone's
  /// key store.
  static AuditEventEntity _method(SignInMethod method) => AuditEventEntity(
    detail: [
      AuditEventDetail(
        type: FhirString('authentication-method'),
        valueX: FhirString(method.code),
      ),
    ],
  );

  /// [person] as the one who acted: a human user who asked for it, with
  /// their roles and occupation when known (see the class comment).
  static AuditEventAgent user(AuditPerson person) => AuditEventAgent(
    type: CodeableConcept(
      coding: [
        Coding(
          system: FhirUri(
            'http://terminology.hl7.org/CodeSystem/extra-security-role-type',
          ),
          code: FhirCode('humanuser'),
          display: FhirString('Human User'),
        ),
      ],
    ),
    role: person.roleConcepts,
    who: person.reference,
    name: FhirString(person.name),
    requestor: FhirBoolean(true),
  );

  static Coding _dcm(String code, String display) => Coding(
    system: FhirUri(dcm),
    code: FhirCode(code),
    display: FhirString(display),
  );
}

/// How a sign-in attempt ended. A wrong PIN or password is [wrongPin]; a
/// fingerprint or face not matched is [wrongBiometric]; the one that
/// reached the limit is the `Stopped` kind.
enum SignInOutcome {
  success,
  wrongPin,
  pinStopped,
  wrongBiometric,
  biometricStopped,

  /// The phone no longer holds the key the PIN opens, with no stop
  /// recorded: 8 "Serious failure", an unexpected error, not a wrong try
  /// (`audit-event-outcome`).
  keyMissing,
}

/// How the person signed in, recorded in each sign-in event as HL7
/// TI.2.1.2.2-08 asks (see the class comment for the source).
enum SignInMethod {
  /// Their PIN and the phone's screen lock.
  pin('pin+device-screen-lock'),

  /// Their password and the phone's screen lock.
  password('password+device-screen-lock'),

  /// The phone's strong (Class 3) fingerprint or face match.
  biometric('biometric');

  const SignInMethod(this.code);

  final String code;
}

/// How a session ended (HL7 TI.2.1.2.5-08).
enum SessionEnd {
  /// The person locked the app or signed out.
  signedOut('signed-out', 'Signed out'),

  /// No touch for the idle limit.
  idle('idle-timeout', 'Inactivity timeout'),

  /// The overall limit since sign-in passed.
  overall('overall-timeout', 'Overall timeout'),

  /// The app went out of sight: another app, the home screen, or the
  /// phone's own lock (HIPAA risk analysis R12).
  background('background', 'Put in the background'),

  /// The app was closed, or failed, with the person signed in; found at
  /// the next start, so the time is when it was found, not when it ended.
  notRecorded('not-recorded', 'Ended without being recorded');

  const SessionEnd(this.code, this.display);

  final String code;
  final String display;
}

/// What someone signed in who can add people, or a person themselves,
/// changed.
enum AccountChange {
  /// A person was added.
  added,

  /// A PIN was set by someone else.
  pinReset,

  /// A person chose a new PIN for themselves.
  ownPin,

  /// Roles were given or taken, the ability to add people among them.
  rolesChanged,

  /// Their occupation was changed.
  occupationChanged,

  /// Their specialty was given, changed or taken away.
  specialtyChanged,

  /// Fingerprint or face sign-in was turned on.
  biometricOn,

  /// Fingerprint or face sign-in was turned off: by the person, or because
  /// a second person was added to the phone.
  biometricOff,
}

/// A person as a log entry names them: their Practitioner record on this
/// phone, their [PersonId] for every phone, and their name.
class AuditPerson {
  const AuditPerson({
    required this.practitionerId,
    required this.personId,
    required this.name,
    this.roles = const {},
    this.addsPeople = false,
    this.occupation,
    this.specialty,
  });

  AuditPerson.of(DeviceAccount account)
    : this(
        practitionerId: account.practitionerId,
        personId: account.personId,
        name: account.name,
        roles: account.roles,
        addsPeople: account.addsPeople,
        occupation: account.occupation,
        specialty: account.specialty,
      );

  final String practitionerId;
  final String personId;
  final String name;

  /// Their roles on this phone; empty when not known.
  final Set<ScarabRole> roles;
  final bool addsPeople;

  /// Their occupation, or null when not known.
  final Occupation? occupation;

  /// Their specialty, or null when they have none or it is not known.
  final Specialty? specialty;

  /// `addsPeople` and the role codes, in a fixed order.
  List<String> get roleCodes => [
    if (addsPeople) 'addsPeople',
    for (final r in ScarabRole.values)
      if (roles.contains(r)) r.code,
  ];

  /// `agent.role`: each Scarab role (the ability to add people among them)
  /// under
  /// [ScarabRole.system], then the occupation under [Occupation.system]
  /// (its own words as text when it has no code). Null when nothing is
  /// known.
  List<CodeableConcept>? get roleConcepts {
    final concepts = [
      for (final code in roleCodes)
        CodeableConcept(
          coding: [
            Coding(
              system: FhirUri(ScarabRole.system),
              code: FhirCode(code),
              display: FhirString(
                code == 'addsPeople'
                    ? 'Can add people and set PINs'
                    : ScarabRole.values.byName(code).display,
              ),
            ),
          ],
        ),
      if (occupation case Occupation(:final code?, :final title))
        CodeableConcept(
          coding: [
            Coding(
              system: FhirUri(Occupation.system),
              code: FhirCode(code),
              display: FhirString(title),
            ),
          ],
        )
      else if (occupation case Occupation(:final title))
        CodeableConcept(text: FhirString(title)),
    ];
    return concepts.isEmpty ? null : concepts;
  }

  /// Both the record on this phone and the person id. R4B
  /// Reference.identifier, comment (`hl7.fhir.r4b.core#4.3.0`, read
  /// 2026-12-05): "When both an identifier and a literal reference are
  /// provided, the literal reference is preferred"; R4B
  /// AuditEvent.agent.who, comment (same package): "Where a User ID is
  /// available it will go into who.identifier".
  Reference get reference => Reference(
    reference: FhirString('Practitioner/$practitionerId'),
    type: FhirUri('Practitioner'),
    identifier: PersonId.identifier(personId),
    display: FhirString(name),
  );
}
