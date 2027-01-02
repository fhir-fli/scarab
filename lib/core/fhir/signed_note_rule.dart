import 'dart:convert';

import 'package:fhir_r4/fhir_r4.dart';

/// Whether a reference names the signed-in person's own Practitioner. Of
/// one being written, an identifier beside the reference has to be one
/// their record carries; [held], a reference in a note already stored, is
/// read by its reference alone (fhirant request_authorization.dart
/// `_isOwnPractitionerRef`).
typedef IsOwn = bool Function(Reference? reference, {bool held});

/// Why the person may not write [next] over [held], the stored note with
/// its id ([next] null is a delete), or null when they may. Who wrote or
/// signed the note is read from [held], never from the edit.
///
/// The main server's rule (fhirant #230, `_noteRefusal`, read at 0320ebe),
/// as it asks it of a clinician: what the phone takes and the server would
/// not is refused there at every sync, with nobody told why at the time of
/// writing. A phone has no administrator, so its exceptions are not here.
///
/// - Every note: one marked entered in error is so in status and docStatus
///   both; a signed one names its signer (authenticator) and holds its
///   words in itself (content.attachment.data, no url), where they cannot
///   change without the note changing.
/// - A new note names the person as an author and, signed (or withdrawn
///   with a signer named), as its signer. The id of a deleted draft is
///   used again only by that draft's author.
/// - A stored note sent again unchanged, or with other tags and security
///   labels only, is its writer's: a signed note's signer, a draft's
///   author.
/// - A draft is changed or deleted only by an author of it, who stays one,
///   and signed only as themselves, and not while another note says it
///   replaces it.
/// - A signed note (docStatus final or amended, R4B CompositionStatus) is
///   changed only by its signer, in place: docStatus amended, status
///   current, the same signer, authors, patient and visit. Or its signer
///   marks it entered in error, its content word for word as stored.
///   Quoted verbatim from hl7.fhir.r4b.core#4.3.0, read 2026-12-27:
///   status is the modifier ("the status contains the codes that mark the
///   document or reference as not currently valid",
///   StructureDefinition-DocumentReference.json); docStatus
///   entered-in-error is "an amendment that marks that the entire series
///   should not be considered as valid"
///   (CodeSystem-composition-status.json).
/// - An amended or withdrawn note gives its reason in the HL7 extension
///   event-statusReason (context DocumentReference, value CodeableConcept:
///   the reason in .text; read 2026-12-27 in hl7.fhir.uv.extensions.r4#5.4.1
///   StructureDefinition-event-statusReason.json), not the one the version
///   before gave.
/// - A note marked entered in error is never changed again.
/// - A note replaces (relatesTo) only a draft of the person's own.
/// - Nobody deletes a signed note.
///
/// [find] gives a record as the write being checked leaves it, or as
/// stored; [versions] every version held of the note with an id, oldest
/// first;
/// [replacing] the notes that say they replace the one with an id, as the
/// write leaves them.
///
/// A phone holds no marks of a server's sync (fhirant_db local_save.dart:
/// "a phone never carries them"), so none are looked for here as there.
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
///   scope of practice or policy, e.g. a cosigner; there is none until
///   Scarab has trainees.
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
Future<String?> signedNoteRefusal(
  DocumentReference? held,
  DocumentReference? next, {
  required IsOwn isOwn,
  required Future<Resource?> Function(String reference) find,
  required Future<List<DocumentReference>> Function(String id) versions,
  required Future<List<DocumentReference>> Function(String id) replacing,
}) async {
  bool authorOf(DocumentReference note, {bool held = false}) =>
      (note.author ?? const <Reference>[]).any((a) => isOwn(a, held: held));
  // The signer is the authenticator alone, never the authors in its place.
  bool signerOf(DocumentReference note, {bool held = false}) =>
      isOwn(note.authenticator, held: held);

  if (next == null) {
    if (held == null) return null;
    if (_retracted(held)) {
      return 'A note marked entered in error is never changed again.';
    }
    if (isSigned(held)) {
      return 'A signed note is never deleted: it is changed as an amended '
          'version, every version kept.';
    }
    if (authorOf(held, held: true)) return null;
    return 'A note not yet signed is changed or deleted only by its author.';
  }

  // A withdrawn note's writer is its signer if it was ever signed, else its
  // author.
  Future<bool> writerOfHeld(DocumentReference note) async {
    if (isSigned(note)) return signerOf(note, held: true);
    if (!_retracted(note)) return authorOf(note, held: true);
    final id = note.id?.valueString;
    final before = [
      for (final v in id == null ? <DocumentReference>[] : await versions(id))
        if (!_retracted(v)) v,
    ];
    final wasSigned = before.isEmpty
        ? note.authenticator != null
        : before.any(isSigned);
    return wasSigned ? signerOf(note, held: true) : authorOf(note, held: true);
  }

  if (held != null && _content(held) == _content(next)) {
    if (await writerOfHeld(held)) return null;
    return 'A note is sent again unchanged only by its writer.';
  }

  final shape = _shapeRefusal(next);
  if (shape != null) return shape;
  final replaces = await _replacesRefusal(next, authorOf: authorOf, find: find);
  if (replaces != null) return replaces;

  final retracting = _retracted(next);
  final amending = next.docStatus?.valueString == 'amended';
  String? reasonRefusal() {
    if (!retracting && !amending) return null;
    final reason = _reason(next);
    if (reason == null) {
      return 'A note amended or marked entered in error gives one reason '
          '(extension $statusReasonUrl, text).';
    }
    if (held != null && reason == _reason(held)) {
      return 'A change to a signed note gives its own reason, not the one '
          'kept from the version before.';
    }
    return null;
  }

  Future<String?> signingRefusal() async {
    // A withdrawn note's signer is its writer, so one written withdrawn
    // names no colleague there either.
    final names = isSigned(next) || (retracting && next.authenticator != null);
    if (names && !signerOf(next)) {
      return 'A note is signed only by the person: its authenticator is '
          'their own Practitioner.';
    }
    final id = next.id?.valueString;
    if (!isSigned(next) || id == null) return null;
    if ((await replacing(id)).any((n) => n.id?.valueString != id)) {
      return 'Another note says it replaces this draft, and a signed note '
          'is not replaced.';
    }
    return null;
  }

  if (held == null) {
    if (reasonRefusal() case final reason?) return reason;
    final id = next.id?.valueString;
    if (id != null) {
      final was = (await versions(id)).lastOrNull;
      if (was != null && !authorOf(was, held: true)) {
        return 'The id of a deleted draft is used again only by that '
            "draft's author.";
      }
    }
    if (!authorOf(next)) {
      return 'A new note names the person as its author.';
    }
    return signingRefusal();
  }
  if (_content(held, labels: false) == _content(next, labels: false)) {
    if (await writerOfHeld(held)) return null;
    return 'The tags and security labels of a note are changed only by its '
        'writer.';
  }
  if (_retracted(held)) {
    return 'A note marked entered in error is never changed again.';
  }
  if (!isSigned(held)) {
    if (!authorOf(held, held: true) || !authorOf(next)) {
      return 'A note not yet signed is changed or deleted only by its '
          'author, who stays one.';
    }
    return await signingRefusal() ?? reasonRefusal();
  }
  if (!signerOf(held, held: true)) {
    return 'A signed note is changed only by its signer (its '
        'authenticator).';
  }
  if (retracting) {
    if (_content(held, labels: false, standing: false) !=
        _content(next, labels: false, standing: false)) {
      return 'A signed note marked entered in error keeps its content word '
          'for word.';
    }
    return reasonRefusal();
  }
  if (!amending || next.status.valueString != 'current') {
    return 'A change to a signed note is saved with docStatus amended, '
        'status current.';
  }
  if (_json(next.authenticator) != _json(held.authenticator) ||
      _inAnyOrder(next.author) != _inAnyOrder(held.author)) {
    return 'A signed note keeps its signer and its authors.';
  }
  if (_json(next.subject) != _json(held.subject) ||
      _json(next.context?.sourcePatientInfo) !=
          _json(held.context?.sourcePatientInfo) ||
      _inAnyOrder(next.context?.encounter) !=
          _inAnyOrder(held.context?.encounter)) {
    return 'A signed note stays about the same patient and visit.';
  }
  return reasonRefusal();
}

/// Why no main server stores [note], whoever sends it, or null (fhirant
/// `_noteShapeRefusal`).
String? _shapeRefusal(DocumentReference note) {
  if (_retracted(note) &&
      (note.status.valueString != 'entered-in-error' ||
          note.docStatus?.valueString != 'entered-in-error')) {
    return 'A note is marked entered in error by setting status and '
        'docStatus both to entered-in-error.';
  }
  if (!isSigned(note)) return null;
  if (note.authenticator?.reference?.valueString?.isEmpty ?? true) {
    return 'A signed note names its signer: its authenticator.';
  }
  final inline =
      note.content.isNotEmpty &&
      note.content.every(
        (c) =>
            (c.attachment.data?.valueString?.isNotEmpty ?? false) &&
            c.attachment.url == null,
      );
  if (!inline) {
    return 'A signed note holds its words (content.attachment.data); it '
        'does not point to them (content.attachment.url).';
  }
  return null;
}

/// Why [note] may not say it replaces what it does (relatesTo, code
/// replaces), or null: a signed note is amended in place, and a draft is
/// replaced by its own author.
Future<String?> _replacesRefusal(
  DocumentReference note, {
  required bool Function(DocumentReference note, {bool held}) authorOf,
  required Future<Resource?> Function(String reference) find,
}) async {
  for (final r in note.relatesTo ?? const <DocumentReferenceRelatesTo>[]) {
    if (r.code.valueString != 'replaces') continue;
    final target = r.target.reference?.valueString ?? '';
    final parts = target.split('/');
    if (parts.length != 2 ||
        parts.first != 'DocumentReference' ||
        parts.last.isEmpty) {
      return 'A note names the one it replaces as DocumentReference/<id>.';
    }
    if (parts.last == note.id?.valueString) continue;
    final other = await find(target);
    if (other is! DocumentReference) continue;
    if (isSigned(other) || _retracted(other)) {
      return 'A signed note is amended in place; another note does not '
          'replace it.';
    }
    if (!authorOf(other, held: true)) {
      return 'A note replaces only a draft its own author wrote.';
    }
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

/// The reason [note] gives (event-statusReason: "Reason for current
/// status", at most one: 0..1; read 2026-12-27 in
/// hl7.fhir.uv.extensions.r4#5.4.1
/// StructureDefinition-event-statusReason.json), or null when it gives
/// none, a blank one or more than one. Each version gives the reason for
/// its own status, so one kept from the version before is not a reason for
/// this change.
String? _reason(DocumentReference note) {
  final reasons = [
    for (final e in note.extension_ ?? const <FhirExtension>[])
      if (e.url.valueString == statusReasonUrl) e,
  ];
  if (reasons.length != 1) return null;
  final value = reasons.single.valueX;
  if (value is! CodeableConcept) return null;
  final text = value.text?.valueString?.trim();
  return text == null || text.isEmpty ? null : text;
}

/// Whether [note] is marked entered in error, by either status.
bool _retracted(DocumentReference note) =>
    note.status.valueString == 'entered-in-error' ||
    note.docStatus?.valueString == 'entered-in-error';

/// What [note] says, as text that is equal exactly when it is: without
/// its version and time, which a store writes. Not
/// [labels]: without its tags and security labels too, which R4B says "can
/// be updated without changing the stated version of the resource"
/// (Meta.tag, Meta.security); it says no such thing of meta.profile. Not
/// [standing]: without what marking it entered in error changes too.
String _content(
  DocumentReference note, {
  bool labels = true,
  bool standing = true,
}) {
  final json = note.toJson();
  if (json['meta'] case final Map<String, dynamic> held) {
    final meta = {...held}
      ..remove('versionId')
      ..remove('lastUpdated');
    if (!labels) {
      meta
        ..remove('tag')
        ..remove('security');
    }
    json['meta'] = meta;
    if (meta.isEmpty) json.remove('meta');
  }
  if (!standing) {
    json
      ..remove('status')
      ..remove('docStatus');
    final kept = [
      for (final e
          in (json['extension'] as List<dynamic>?) ?? const <dynamic>[])
        if ((e as Map<String, dynamic>)['url'] != statusReasonUrl) e,
    ];
    json['extension'] = kept;
    if (kept.isEmpty) json.remove('extension');
  }
  return jsonEncode(_ordered(json));
}

/// [x] as text, '' for none: the whole element, its display and identifier
/// with its reference.
String _json(FhirBase? x) => x == null ? '' : jsonEncode(_ordered(x.toJson()));

String _inAnyOrder(List<Reference>? references) => ([
  for (final r in references ?? const <Reference>[]) _json(r),
]..sort()).join('|');

/// [value] with every map's keys in order, so equal content encodes alike.
Object? _ordered(Object? value) => switch (value) {
  final Map<String, dynamic> map => {
    for (final key in map.keys.toList()..sort()) key: _ordered(map[key]),
  },
  final List<dynamic> list => [for (final v in list) _ordered(v)],
  _ => value,
};
