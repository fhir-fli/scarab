import 'dart:convert';

import 'package:fhir_r4/fhir_r4.dart';

/// Why [next] may not replace [held], a stored note, or null when it may.
/// [next] null is a delete. [ownPractitioners] are the `Practitioner/<id>`
/// references that are the person's own on this phone. Who wrote or signed
/// the note is read from [held], never from the edit.
///
/// The main server's rule, which Grey approved (FHIRant session,
/// 2026-12-27); a phone has no administrator, so its exception is not here:
///
/// - A new note names the person as an author, and as its authenticator
///   if it has one.
/// - A stored note sent again unchanged (but for meta) is taken from
///   anyone: nothing about it changes.
/// - A draft is changed or deleted only by its author.
/// - A signed note (docStatus final or amended, R4B CompositionStatus) is
///   changed only by its signer (authenticator, else its authors), in
///   place, as a new version with docStatus amended that keeps the same
///   patient and signer and gives its reason in the HL7 extension
///   event-statusReason (context DocumentReference, value CodeableConcept:
///   the reason in .text; read 2026-12-27 in hl7.fhir.uv.extensions.r4#5.4.1
///   StructureDefinition-event-statusReason.json). Or the signer marks it
///   entered in error: status and docStatus both entered-in-error, with a
///   reason too, the content word for word as stored. Quoted verbatim from
///   hl7.fhir.r4b.core#4.3.0, read 2026-12-27: status is the modifier
///   ("the status contains the codes that mark the document or reference
///   as not currently valid", StructureDefinition-DocumentReference.json);
///   docStatus entered-in-error is "an amendment that marks that the
///   entire series should not be considered as valid"
///   (CodeSystem-composition-status.json).
/// - A note marked entered in error is never changed again.
/// - Nobody deletes a signed note.
///
/// Sources, read 2026-12-27:
///
/// - Only the note's own people change it. AHIMA, "Amendments in the
///   Electronic Health Record" (2012): "all clinical amendment requests
///   must be sent back to the provider for updates ... any amendments the
///   content of the health record must be approved by the provider". The
///   VA's TIU (user manual, patch TIU*1*234): signed documents "cannot be
///   edited regardless of business rules". HL7 EHR-S FM R2.1.1
///   RI.1.1.4#07 lets someone other than the author change a note only by
///   scope of practice or policy, e.g. a cosigner; one is added to
///   [_signer] when Scarab has trainees.
/// - Each change is a new, marked version, the old kept. EHR-S FM
///   RI.1.1.2#02-03 (keep every version unaltered; a new uniquely
///   identifiable version); CMS Program Integrity Manual 3.3.2.5 (rev.
///   12633): the change "clearly and permanently denoted".
/// - Never deleted: the same RI.1.1.2#02; AHIMA "does not permanently
///   erase the incorrect information".
/// - Stays about the same patient: a note on the wrong patient is
///   retracted and a correct copy made, never moved (AHIMA, same toolkit:
///   "The document should be retracted, and a correct copy without the
///   wrong patient's name should be placed in the record").
String? signedNoteRefusal(
  DocumentReference? held,
  Resource? next, {
  required Set<String> ownPractitioners,
}) {
  bool own(Iterable<String> people) => people.any(ownPractitioners.contains);
  if (held == null) {
    if (next is! DocumentReference) return null;
    if (!own(_authors(next))) {
      return 'A new note names the person as its author.';
    }
    final by = next.authenticator?.reference?.valueString;
    if (by != null && !ownPractitioners.contains(by)) {
      return 'A new note is authenticated only by the person.';
    }
    return null;
  }
  if (next is DocumentReference && _whole(next) == _whole(held)) return null;
  if (_retracted(held)) {
    return 'A note marked entered in error is never changed again.';
  }
  if (!isSigned(held)) {
    if (own(_authors(held))) return null;
    return 'A note not yet signed is changed or deleted only by its author.';
  }
  if (next == null) {
    return 'A signed note is never deleted: it is changed as an amended '
        'version, every version kept.';
  }
  if (!own(_signer(held))) {
    return 'A signed note is changed only by its signer (its '
        'authenticator, else its author).';
  }
  if (next is! DocumentReference) {
    return 'A signed note stays a DocumentReference.';
  }
  final retracting = _retracted(next);
  if (retracting &&
      (next.status.valueString != 'entered-in-error' ||
          next.docStatus?.valueString != 'entered-in-error')) {
    return 'A signed note is marked entered in error by setting status '
        'and docStatus both to entered-in-error.';
  }
  if (retracting && _content(next) != _content(held)) {
    return 'A signed note marked entered in error keeps its content word '
        'for word.';
  }
  if (!retracting && next.docStatus?.valueString != 'amended') {
    return 'A change to a signed note is saved with docStatus amended.';
  }
  if (next.subject?.reference?.valueString !=
      held.subject?.reference?.valueString) {
    return 'A signed note stays about the same patient.';
  }
  if (!_same(_signer(next), _signer(held))) {
    return 'A signed note keeps its signer.';
  }
  final reasons = _statusReasons(next);
  if (reasons.length != 1 || _reasonText(reasons.single) == null) {
    return 'A change to a signed note gives one reason (extension '
        '$statusReasonUrl, text).';
  }
  final before = _statusReasons(held);
  if (before.isNotEmpty &&
      jsonEncode(before.single.toJson()) ==
          jsonEncode(reasons.single.toJson())) {
    return 'A change to a signed note gives its own reason, not the one '
        'kept from the version before.';
  }
  return null;
}

/// The HL7 extension that carries why a signed note was changed.
const statusReasonUrl =
    'http://hl7.org/fhir/StructureDefinition/event-statusReason';

/// Whether [note] is signed: docStatus final or amended.
bool isSigned(DocumentReference note) => switch (note.docStatus?.valueString) {
  'final' || 'amended' => true,
  _ => false,
};

/// [note]'s event-statusReason extensions: "Reason for current status",
/// at most one (0..1; read 2026-12-27 in hl7.fhir.uv.extensions.r4#5.4.1
/// StructureDefinition-event-statusReason.json). Each version gives the
/// reason for its own status, so one kept from the version before is not
/// a reason for this change.
List<FhirExtension> _statusReasons(DocumentReference note) => [
  for (final e in note.extension_ ?? const <FhirExtension>[])
    if (e.url.valueString == statusReasonUrl) e,
];

/// The reason's text, or null when it has none.
String? _reasonText(FhirExtension reason) {
  final value = reason.valueX;
  if (value is! CodeableConcept) return null;
  final text = value.text?.valueString?.trim();
  return text == null || text.isEmpty ? null : text;
}

/// [note] as JSON without its meta: a note sent again unchanged matches.
String _whole(DocumentReference note) =>
    jsonEncode(note.toJson()..remove('meta'));

/// Whether [note] is marked entered in error, by either status.
bool _retracted(DocumentReference note) =>
    note.status.valueString == 'entered-in-error' ||
    note.docStatus?.valueString == 'entered-in-error';

/// [note] as JSON without what marking it entered in error changes.
String _content(DocumentReference note) {
  final json = note.toJson()
    ..remove('status')
    ..remove('docStatus')
    ..remove('meta');
  final kept = [
    for (final e in (json['extension'] as List<dynamic>?) ?? const <dynamic>[])
      if ((e as Map<String, dynamic>)['url'] != statusReasonUrl) e,
  ];
  if (kept.isEmpty) {
    json.remove('extension');
  } else {
    json['extension'] = kept;
  }
  return jsonEncode(json);
}

Iterable<String> _authors(DocumentReference note) => [
  for (final a in note.author ?? const <Reference>[])
    if (a.reference?.valueString != null) a.reference!.valueString!,
];

/// Who signed [note]: its authenticator, else its authors.
Set<String> _signer(DocumentReference note) {
  final by = note.authenticator?.reference?.valueString;
  return by != null ? {by} : _authors(note).toSet();
}

bool _same(Set<String> a, Set<String> b) =>
    a.length == b.length && a.containsAll(b);
