import 'dart:convert';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
/// signed once (docStatus final, its signer as authenticator). A signed
/// note's words are never changed here; anything later is a new note.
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

  /// The record: a draft, or [signed] at [now].
  DocumentReference record(DateTime now, {bool signed = false}) =>
      DocumentReference(
        id: id == null ? null : FhirString(id),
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

/// Whether a record is test data (v3-ActReason HTEST).
bool isTestRecord(Resource r) =>
    (r.meta?.security ?? []).any((c) => c.code?.valueString == 'HTEST');
