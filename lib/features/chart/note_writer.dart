import 'dart:convert';
import 'dart:math' show Random;

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scarab/core/fhir/copied_from_rule.dart'
    show participantTypeSystem;
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/fhir/note_xhtml.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/security/sign_in_audit.dart';

/// Who is writing: the person signed in on this phone. Null when nobody
/// is (the chart is not open then).
final noteAuthorProvider = Provider<AuditPerson?>((ref) {
  final session = ref.watch(sessionProvider);
  return session is SessionUnlocked ? AuditPerson.of(session.account) : null;
});

/// bumblebee's note profile, BumblebeeNote (ig/input/fsh/continuity.fsh,
/// bumblebee main 5f44cd3): its docStatus is "preliminary while still
/// being written; final once signed."
const noteProfile =
    'http://fhir-fli.dev/bumblebee/StructureDefinition/bumblebee-note';

/// A progress note written in the note pane (the-tinkering visit-v50,
/// accepted 2026-12-12): saved as it is typed (docStatus preliminary),
/// signed once (docStatus final, its signer as authenticator). This pane
/// never changes a signed note. Only its signer may, in place, as a new
/// version: marked amended, or marked entered in error with its words kept,
/// either with a reason (signed_note_rule.dart, Scarab #104); the screens
/// for that are not built yet.
///
/// The words are saved twice, the same note in two formats: as XHTML with
/// the writer's formatting (application/xhtml+xml, each part a div under
/// its name: note_xhtml.dart), then as plain text, each part under its
/// name, for a reader that takes only text. Empty parts are left out of
/// both. The parts are not attachments of their own: in R4 each content
/// repetition is the whole document in another format
/// (StructureDefinition-DocumentReference.json 4.0.1, read 2026-12-12:
/// "There may be multiple content element repetitions, each with a
/// different format"). US Core's clinical notes: "systems use text,
/// XHTML, PDF, and CDA".
class ProgressNote {
  const ProgressNote({
    required this.patientId,
    required this.author,
    required this.names,
    required this.parts,
    required this.language,
    this.formatted,
    this.id,
    this.encounter,
    this.test = false,
  });

  /// The record's id, once it has one.
  final String? id;
  final String patientId;

  /// The stay it belongs to ("Encounter/id"), if one is under way.
  final String? encounter;
  final AuditPerson author;

  /// The parts' names, in the writer's language (Interval history,
  /// Physical exam, Assessment and plan).
  final List<String> names;
  final List<String> parts;

  /// Each part as the editor keeps it (Quill Delta operations), with its
  /// formatting; null when the parts are plain words only.
  final List<List<Map<String, dynamic>>>? formatted;

  /// The note as XHTML: [formatted] where given, else the plain words.
  ///
  /// Null if the converter refuses it: the pane keeps only formats it
  /// writes (noteOpsKept), so this is a last guard, and the plain copy is
  /// saved alone rather than the words not at all.
  String? get xhtml {
    try {
      return notePartsToXhtml([
        for (final (i, name) in names.indexed)
          (
            name: name,
            ops:
                formatted?[i] ??
                [
                  {'insert': '${parts[i].trim()}\n'},
                ],
          ),
      ]);
    } on NoteXhtmlRefusal {
      return null;
    }
  }

  /// The writer's language (BCP-47): the attachment's language.
  final String language;

  /// Written about a fake patient: marked test data too (v3-ActReason
  /// HTEST), so a fake chart's notes are never taken for real ones.
  final bool test;

  /// The words as stored: each written part under its name.
  String get text => [
    for (final (i, p) in parts.indexed)
      if (p.trim().isNotEmpty) '${names[i]}\n${kept(p)}',
  ].join('\n\n');

  /// [words] without blank lines before them or space after: the first
  /// line keeps its indent (an indented list item, notePlainText).
  static String kept(String words) =>
      words.replaceFirst(RegExp(r'^([ \t]*\n)+'), '').trimRight();

  bool get isEmpty => text.isEmpty;

  /// The record of the notes copied into this one (whose [id] is set),
  /// made as it is signed at [now]: a Provenance with id [provenanceId]
  /// naming each note in [sources] (their ids) as quoted. Grey
  /// 2026-12-27; the copy-paste task force: "Ensure the provenance of copy
  /// and paste material is readily available" (Tsou 2017, PMID 28074211,
  /// recommendation 2).
  ///
  /// The shape the phone and the main server take from a clinician
  /// (copied_from_rule.dart; fhirant #227): target this note; one agent,
  /// the signer, type author ("An agent that originates, or significant
  /// changes to, the entity and therefore has responsibility for the
  /// information given in the entity", hl7.terminology.r4 7.5.0
  /// CodeSystem-provenance-participant-type.json), acting for no one
  /// else; each source a DocumentReference, role quotation ("The repeat
  /// of (some or all of) an entity, such as text or image, by someone who
  /// might or might not be its original author", hl7.fhir.r4b.core 4.3.0
  /// CodeSystem-provenance-entity-role.json). References are relative and
  /// name no version: each server numbers its own versions.
  ///
  /// Not US Core Provenance: its provenance-1 ("onBehalfOf SHALL be
  /// present when Provenance.agent.who is a Practitioner or Device", US
  /// Core 8.0.0 StructureDefinition-us-core-provenance.json) the rule
  /// refuses; raised with Grey 2026-12-27. Valid base R4B Provenance,
  /// which has no such rule.
  Provenance copiedFrom(
    DateTime now, {
    required String provenanceId,
    required List<String> sources,
  }) {
    final note = id;
    if (note == null) throw StateError('the note has no id yet');
    return Provenance(
      id: FhirId(provenanceId),
      meta: test
          ? FhirMeta(
              security: [
                Coding(
                  system: FhirUri(
                    'http://terminology.hl7.org/CodeSystem/v3-ActReason',
                  ),
                  code: FhirCode('HTEST'),
                  display: FhirString('test health data'),
                ),
              ],
            )
          : null,
      target: [Reference(reference: FhirString('DocumentReference/$note'))],
      recorded: FhirInstant.fromString(offsetTime(now)),
      agent: [
        ProvenanceAgent(
          type: CodeableConcept(
            coding: [
              Coding(
                system: FhirUri(participantTypeSystem),
                code: FhirCode('author'),
                display: FhirString('Author'),
              ),
            ],
          ),
          who: author.reference,
        ),
      ],
      entity: [
        for (final source in sources)
          ProvenanceEntity(
            role: ProvenanceEntityRole.quotation,
            what: Reference(
              reference: FhirString('DocumentReference/$source'),
            ),
          ),
      ],
    );
  }

  /// The record: a draft, or [signed] at [now].
  ///
  /// With [held], the stored draft these words are saved over, the record
  /// is that draft with only what the pane writes changed, so what it
  /// does not write is kept (HIPAA item 17, 164.312(c)(1); measured
  /// 2026-12-28: a description put on a draft elsewhere was gone after
  /// the next save).
  ///
  /// The pane writes: the status and docStatus, the time, and the two
  /// copies of the words (XHTML and plain text), whole, in place of the
  /// held copies. Kept as held: its other authors (the person saving is
  /// added if not yet one), its type and categories (the note's own
  /// added if missing), its subject as written, every stay it names,
  /// attachments in other forms, an authenticator on a draft, and every
  /// element the pane never sets (description, relatesTo, identifiers,
  /// custodian, securityLabel, extensions on the record).
  ///
  /// The narrative is kept only if a person wrote it (status additional
  /// or empty). One made from the record's data (generated, extensions)
  /// told the old words and cannot be rewritten here: "If narrative is
  /// present with a status other than 'empty', it SHALL reflect all
  /// content needed for a human to understand the essential clinical and
  /// business information for the resource" (FHIR R4B narrative.html,
  /// read 2026-12-28). For a change that cannot rewrite one the
  /// specification's options are a server's, for PATCH: "The server could
  /// delete the narrative, on the basis that some later process will be
  /// able to populate it correctly", and "If the existing narrative has a
  /// status != `generated`, the server could reject" the change
  /// (http.html 3.1.0.6, read 2026-12-28). It says nothing for a client's
  /// update: keeping a person's narrative is this app's choice.
  DocumentReference record(
    DateTime now, {
    bool signed = false,
    DocumentReference? held,
  }) {
    final made = _made(now, signed: signed);
    if (held == null) return made;
    bool has(List<Coding>? codes, Coding c) => (codes ?? const []).any(
      (x) =>
          x.system?.valueString == c.system?.valueString &&
          x.code?.valueString == c.code?.valueString,
    );
    final loinc = made.type!.coding!.single;
    final note = made.category!.single;
    final mine = author.reference.reference?.valueString;
    final stays = held.context?.encounter ?? const <Reference>[];
    final context = stays.isNotEmpty
        ? held.context
        : made.context == null
        ? held.context
        : (held.context ?? const DocumentReferenceContext()).copyWith(
            encounter: made.context!.encounter,
          );
    // The copies of the words, told as the readers tell them (noteXhtml
    // and noteText, chart_data.dart): the pane's new copies take their
    // place, however the held ones spell their type.
    bool ours(DocumentReferenceContent c) {
      final a = c.attachment;
      final type = (a.contentType?.valueString ?? '').toLowerCase().trim();
      if (type.startsWith(noteXhtmlType) || type.startsWith('text/plain')) {
        return true;
      }
      return type.isEmpty && a.data != null;
    }

    // A narrative made from the record's data told the old words. One a
    // person wrote beside the data (status additional) is theirs.
    final narrative = held.text?.status.valueString;
    final text = narrative == 'generated' || narrative == 'extensions'
        ? null
        : held.text;
    final same =
        held.subject?.reference?.valueString ==
        made.subject?.reference?.valueString;

    return DocumentReference(
      id: made.id,
      meta: (held.meta ?? const FhirMeta()).copyWith(
        profile: [
          ...?held.meta?.profile,
          for (final p in made.meta!.profile!)
            if (!(held.meta?.profile ?? const []).any(
              (h) => h.valueString == p.valueString,
            ))
              p,
        ],
        security: [
          ...?held.meta?.security,
          for (final c in made.meta?.security ?? const <Coding>[])
            if (!has(held.meta?.security, c)) c,
        ],
      ),
      implicitRules: held.implicitRules,
      text: text,
      language: held.language,
      contained: held.contained,
      extension_: held.extension_,
      modifierExtension: held.modifierExtension,
      masterIdentifier: held.masterIdentifier,
      identifier: held.identifier,
      status: made.status,
      docStatus: made.docStatus,
      type: held.type == null
          ? made.type
          : has(held.type!.coding, loinc)
          ? held.type
          : held.type!.copyWith(coding: [loinc, ...?held.type!.coding]),
      category: [
        ...?held.category,
        if (!(held.category ?? const []).any(
          (c) => has(c.coding, note.coding!.single),
        ))
          note,
      ],
      subject: same ? held.subject : made.subject,
      date: made.date,
      author: [
        ...?held.author,
        if (!(held.author ?? const []).any(
          (a) => a.reference?.valueString == mine,
        ))
          author.reference,
      ],
      authenticator: signed ? made.authenticator : held.authenticator,
      custodian: held.custodian,
      relatesTo: held.relatesTo,
      description: held.description,
      securityLabel: held.securityLabel,
      content: [
        ...made.content,
        for (final c in held.content)
          if (!ours(c)) c,
      ],
      context: context,
    );
  }

  DocumentReference _made(DateTime now, {required bool signed}) =>
      DocumentReference(
        id: id == null ? null : FhirId(id),
        meta: FhirMeta(
          profile: [FhirCanonical(noteProfile)],
          security: test
              ? [
                  Coding(
                    system: FhirUri(
                      'http://terminology.hl7.org/CodeSystem/v3-ActReason',
                    ),
                    code: FhirCode('HTEST'),
                    display: FhirString('test health data'),
                  ),
                ]
              : null,
        ),
        status: DocumentReferenceStatus.current,
        docStatus: signed
            ? CompositionStatus.final_
            : CompositionStatus.preliminary,
        type: CodeableConcept(
          coding: [
            Coding(
              system: FhirUri('http://loinc.org'),
              code: FhirCode('11506-3'),
              display: FhirString('Progress Note'),
            ),
          ],
          text: FhirString('Progress note'),
        ),
        category: [
          CodeableConcept(
            coding: [
              Coding(
                system: FhirUri(
                  'http://hl7.org/fhir/us/core/CodeSystem/'
                  'us-core-documentreference-category',
                ),
                code: FhirCode('clinical-note'),
                display: FhirString('Clinical Note'),
              ),
            ],
          ),
        ],
        subject: Reference(reference: FhirString('Patient/$patientId')),
        // The last time the words were saved; the signing time once signed.
        // R4 DocumentReference.date is "When the document reference was
        // created" (StructureDefinition-DocumentReference.json 4.0.1).
        date: FhirInstant.fromString(offsetTime(now)),
        author: [author.reference],
        // The signer. R4 DocumentReference.authenticator is "Which person
        // or organization authenticates that this document is valid"
        // (StructureDefinition-DocumentReference.json 4.0.1).
        authenticator: signed ? author.reference : null,
        content: [
          if (xhtml case final x?)
            DocumentReferenceContent(
              attachment: Attachment(
                contentType: FhirCode(noteXhtmlType),
                language: CommonLanguages(language),
                data: FhirBase64Binary(base64.encode(utf8.encode(x))),
              ),
            ),
          DocumentReferenceContent(
            attachment: Attachment(
              contentType: FhirCode('text/plain; charset=utf-8'),
              language: CommonLanguages(language),
              data: FhirBase64Binary(base64.encode(utf8.encode(text))),
            ),
          ),
        ],
        context: encounter == null
            ? null
            : DocumentReferenceContext(
                encounter: [Reference(reference: FhirString(encounter))],
              ),
      );

  /// The parts read back from a stored draft written here: the text split
  /// at the lines that are the parts' names, in order. Text before the
  /// first name (a draft written elsewhere) goes in the first part.
  static List<String> partsOf(String text, List<String> names) {
    final parts = List.filled(names.length, '');
    var at = 0;
    var started = false;
    var blank = true;
    final lines = <String>[];
    void put() {
      final words = kept(lines.join('\n'));
      if (words.isNotEmpty) {
        parts[at] = parts[at].isEmpty ? words : '${parts[at]}\n$words';
      }
      lines.clear();
    }

    for (final line in text.split('\n')) {
      final next = names.indexOf(line.trim());
      // A name starts its part only as [text] writes it: in order, once,
      // at the start or after a blank line. Words that happen to read
      // "Physical exam" inside a part stay words.
      final opens =
          blank && (next > at || (next == 0 && !started && lines.isEmpty));
      blank = line.trim().isEmpty;
      if (opens) {
        put();
        at = next;
        started = true;
        continue;
      }
      lines.add(line);
    }
    put();
    return parts;
  }
}

/// The XHTML copy's media type (RFC 3236).
const noteXhtmlType = 'application/xhtml+xml';

/// [t] as an R4 instant in the phone's own time zone
/// ("2026-12-08T07:40:00-06:00"), as the chart's other records are written.
String offsetTime(DateTime t) {
  final local = t.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  final o = local.timeZoneOffset;
  final sign = o.isNegative ? '-' : '+';
  final m = o.inMinutes.abs();
  return '${local.year.toString().padLeft(4, '0')}-${two(local.month)}-'
      '${two(local.day)}T${two(local.hour)}:${two(local.minute)}:'
      '${two(local.second)}$sign${two(m ~/ 60)}:${two(m % 60)}';
}

/// This person's unsigned progress note about this patient, if there is
/// one: the newest, so the pane reopens where it was left.
Future<DocumentReference?> findDraft(
  FhirStore store,
  String patientId,
  AuditPerson author,
) async {
  final mine = 'Practitioner/${author.practitionerId}';
  final drafts = [
    for (final r in await store.search(
      resourceType: 'DocumentReference',
      parameters: {
        'subject': ['Patient/$patientId'],
      },
    ))
      if (r is DocumentReference &&
          r.status.valueString == 'current' &&
          r.docStatus?.valueString == 'preliminary' &&
          (r.type?.coding ?? []).any((c) => c.code?.valueString == '11506-3') &&
          (r.author ?? []).any((a) => a.reference?.valueString == mine))
        r,
  ];
  DateTime at(DocumentReference d) => d.date?.valueDateTime ?? DateTime.utc(0);
  drafts.sort((a, b) => at(b).compareTo(at(a)));
  return drafts.firstOrNull;
}

/// Whether [note] names a writer who is not the person, whose own
/// Practitioners are [own] (FhirStore.ownPractitioners): such a draft is
/// theirs too, and is not deleted by one of them alone. An author named
/// without a reference (an identifier or a name only) may be someone
/// else, and counts. A device or an organisation named as author (R4B
/// DocumentReference.author takes both) is not another writer.
bool namesAnotherWriter(DocumentReference note, Set<String> own) =>
    (note.author ?? const <Reference>[]).any((a) {
      final who = a.reference?.valueString;
      if (who == null) return true;
      if (who.startsWith('Device/') || who.startsWith('Organization/')) {
        return false;
      }
      return !own.contains(who);
    });

/// Whether a record is test data (v3-ActReason HTEST).
bool isTestRecord(Resource r) =>
    (r.meta?.security ?? []).any((c) => c.code?.valueString == 'HTEST');

final _random = Random.secure();

/// A new record's id: a random (version 4) UUID, a FHIR id (36 letters,
/// digits and dashes), made here when a record must be named before it
/// is stored (a note and the record of what was copied into it, saved
/// together).
String newRecordId() {
  final b = List<int>.generate(16, (_) => _random.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-'
      '${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}
