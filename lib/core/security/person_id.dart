import 'dart:math';

import 'package:fhir_r4/fhir_r4.dart';

/// The one identifier a person keeps on every phone they sign in on.
///
/// Each phone makes its own account and its own Practitioner record, so
/// without a shared identifier one clinician on three phones is three
/// strangers to the log (ACCESS-ROLES.md, "One person, one identity, on
/// every phone"). HIPAA asks for a unique name or number "for identifying
/// and tracking user identity" (45 CFR 164.312(a)(2)(i)).
///
/// It is a random UUID written as a URN, `urn:uuid:...`. FHIR, R4B
/// Identifier.value (comment, `hl7.fhir.r4b.core#4.3.0`, read 2026-12-05):
/// "If the value is a full URI, then the system SHALL be
/// urn:ietf:rfc:3986." The URN form and the text form are RFC 9562 §4
/// (Figure 4: `urn:uuid:f81d4fae-...`); the letters "may be all uppercase,
/// all lowercase, or mixed case" (same section), so input in any case is
/// accepted and kept in lowercase, the form made here.
///
/// It goes in `Practitioner.identifier` ("An identifier that applies to
/// this person in this role", R4B) and in every log entry's
/// `agent.who.identifier` (R4B AuditEvent.agent.who, comment: "Where a User
/// ID is available it will go into who.identifier").
///
/// It is not a secret: it names a person, it does not let anyone sign in.
abstract final class PersonId {
  /// R4B Identifier.value, comment (see the class comment).
  static const system = 'urn:ietf:rfc:3986';

  static const _prefix = 'urn:uuid:';

  // Only the kind [generate] makes: version 4 (RFC 9562 §5.4, the "ver"
  // field is 0b0100) with the RFC variant (§4.1, "var" is 0b10, so the
  // first digit of the fourth group is 8, 9, a or b). Any other UUID, the
  // all-zero Nil UUID (§5.9) and the all-f Max UUID (§5.10) included, was
  // not made by Scarab and is no person's code.
  static final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );

  static final _random = Random.secure();

  /// A new person id: a version 4 UUID (RFC 9562 §5.4), as a URN.
  static String generate() {
    final b = List<int>.generate(16, (_) => _random.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '$_prefix${h.substring(0, 8)}-${h.substring(8, 12)}-'
        '${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  /// [input] as a person id, from a scanned code or typed by hand: with or
  /// without `urn:uuid:`, any case, spaces around it ignored. Null when it
  /// is not a version 4 UUID.
  static String? parse(String input) {
    var s = input.trim().toLowerCase();
    if (s.startsWith(_prefix)) s = s.substring(_prefix.length);
    return _uuid.hasMatch(s) ? '$_prefix$s' : null;
  }

  /// The id of [personId]'s one Practitioner record: the UUID itself,
  /// without `urn:uuid:` (36 letters, digits and dashes: a FHIR id,
  /// R4B datatypes.html#id, at most 64). Every phone that makes the
  /// person's record makes it under this id, so two phones that each make
  /// it before either has synced make one record, not two: the main
  /// server keeps one Practitioner per person id (fhirant #215) and
  /// refuses a second.
  static String practitionerId(String personId) =>
      personId.substring(_prefix.length);

  /// The person id as a FHIR Identifier.
  static Identifier identifier(String personId) =>
      Identifier(system: FhirUri(system), value: FhirString(personId));

  /// The search value for [personId]: `system|value` (R4B search.html,
  /// token).
  static String token(String personId) => '$system|$personId';

  /// The person id in [identifiers], or null when there is none.
  static String? find(List<Identifier>? identifiers) => identifiers
      ?.where(
        (i) =>
            i.system?.valueString == system &&
            parse(i.value?.valueString ?? '') != null,
      )
      .map((i) => parse(i.value!.valueString!))
      .firstOrNull;
}
