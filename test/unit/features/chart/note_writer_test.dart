import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/copied_from_rule.dart';
import 'package:scarab/core/security/sign_in_audit.dart';
import 'package:scarab/features/chart/note_writer.dart';

void main() {
  const me = AuditPerson(
    practitionerId: 'pr-osei',
    personId: 'urn:uuid:00000000-0000-4000-8000-000000000001',
    name: 'Dr. B. Osei',
  );
  final at = DateTime.utc(2026, 12, 27, 14, 32);

  ProgressNote note({String? id = 'note-1', bool test = false}) => ProgressNote(
    id: id,
    patientId: 'p1',
    author: me,
    names: const ['Interval history', 'Physical exam', 'Assessment'],
    parts: const ['Slept.', '', ''],
    language: 'en',
    test: test,
  );

  group('the copied-from record made at signing', () {
    test('is exactly this: the signed note, its signer as author, each '
        'source quoted, no version in any reference', () {
      final p = note().copiedFrom(
        at,
        provenanceId: 'prov-1',
        sources: ['src-a', 'src-b'],
      );
      // The whole record, so nothing is added or missing (R4B Provenance;
      // the agent type from ValueSet/provenance-agent-type, which takes
      // all of provenance-participant-type).
      expect(p.toJson(), {
        'resourceType': 'Provenance',
        'id': 'prov-1',
        'target': [
          {'reference': 'DocumentReference/note-1'},
        ],
        'recorded': offsetTime(at),
        'agent': [
          {
            'type': {
              'coding': [
                {
                  'system':
                      'http://terminology.hl7.org/CodeSystem/'
                      'provenance-participant-type',
                  'code': 'author',
                  'display': 'Author',
                },
              ],
            },
            // The signer as the note names them (AuditPerson.reference).
            'who': me.reference.toJson(),
          },
        ],
        'entity': [
          {
            'role': 'quotation',
            'what': {'reference': 'DocumentReference/src-a'},
          },
          {
            'role': 'quotation',
            'what': {'reference': 'DocumentReference/src-b'},
          },
        ],
      });
      expect(Provenance.fromJson(p.toJson()).toJson(), p.toJson());
    });

    test('about a fake patient, it is marked test data as the note is', () {
      final p = note(
        test: true,
      ).copiedFrom(at, provenanceId: 'prov-1', sources: ['src-a']);
      expect(p.meta?.security?.map((c) => c.code?.valueString), ['HTEST']);
    });

    test('needs the note to have an id', () {
      expect(
        () => note(
          id: null,
        ).copiedFrom(at, provenanceId: 'prov-1', sources: ['src-a']),
        throwsStateError,
      );
    });

    test("is one the phone's rule takes from the note's signer", () async {
      final signed = note().record(at, signed: true);
      final source = note(id: 'src-a').record(at, signed: true);
      final p = note().copiedFrom(
        at,
        provenanceId: 'prov-1',
        sources: ['src-a'],
      );
      final held = {
        'DocumentReference/note-1': signed,
        'DocumentReference/src-a': source,
      };
      expect(
        await copiedFromRefusal(
          p,
          ownPractitioners: {'Practitioner/pr-osei'},
          find: (r) async => held[r],
        ),
        isNull,
      );
      // And refused from anyone else.
      expect(
        await copiedFromRefusal(
          p,
          ownPractitioners: {'Practitioner/pr-other'},
          find: (r) async => held[r],
        ),
        isNotNull,
      );
    });
  });

  group('a save over a stored draft keeps what the pane does not write '
      '(HIPAA item 17)', () {
    const other = 'Practitioner/pr-achieng';
    final label = Coding(
      system: FhirUri(
        'http://terminology.hl7.org/CodeSystem/v3-Confidentiality',
      ),
      code: FhirCode('R'),
    );
    // A draft as another system might hold it: everything the pane never
    // writes, set.
    DocumentReference held({List<Reference>? author}) => note()
        .record(DateTime.utc(2026, 12, 27, 9))
        .copyWith(
          meta: FhirMeta(
            profile: [FhirCanonical(noteProfile)],
            security: [label],
            tag: [Coding(code: FhirCode('ward-round'))],
          ),
          text: Narrative(
            status: NarrativeStatus.generated,
            div: FhirXhtml(
              '<div xmlns="http://www.w3.org/1999/xhtml">old words</div>',
            ),
          ),
          extension_: [
            FhirExtension(
              url: FhirUri('http://example.org/x'),
              valueString: FhirString('kept'),
            ),
          ],
          identifier: [Identifier(value: FhirString('id-1'))],
          author:
              author ?? [Reference(reference: FhirString(other)), me.reference],
          authenticator: Reference(reference: FhirString(other)),
          custodian: Reference(reference: FhirString('Organization/o1')),
          relatesTo: [
            DocumentReferenceRelatesTo(
              code: DocumentRelationshipType.appends,
              target: Reference(
                reference: FhirString('DocumentReference/older'),
              ),
            ),
          ],
          description: FhirString('Ward round'),
          securityLabel: [
            CodeableConcept(coding: [label]),
          ],
          type: CodeableConcept(
            coding: [
              Coding(
                system: FhirUri('http://loinc.org'),
                code: FhirCode('11506-3'),
              ),
              Coding(
                system: FhirUri('http://example.org/types'),
                code: FhirCode('ward'),
              ),
            ],
          ),
          category: [
            CodeableConcept(text: FhirString('Local category')),
          ],
          content: [
            DocumentReferenceContent(
              attachment: Attachment(
                contentType: FhirCode('text/plain; charset=utf-8'),
                data: FhirBase64Binary('b2xk'),
              ),
            ),
            DocumentReferenceContent(
              attachment: Attachment(
                contentType: FhirCode('application/pdf'),
                url: FhirUrl('Binary/scan'),
              ),
            ),
          ],
          context: DocumentReferenceContext(
            encounter: [
              Reference(reference: FhirString('Encounter/e1')),
              Reference(reference: FhirString('Encounter/e2')),
            ],
            period: Period(start: FhirDateTime.fromString('2026-12-27')),
          ),
        );

    test('everything but the words, the time and the narrative is as '
        'held', () {
      final before = held();
      final fresh = note().record(at);
      final after = note().record(at, held: before);
      final b = before.toJson();
      final a = after.toJson();
      // What the pane writes: the words (after them, the form it does
      // not write), the save time, and its category added to theirs.
      expect(a['content'], [
        ...(fresh.toJson()['content'] as List),
        (b['content'] as List)[1],
      ]);
      expect(a['date'], offsetTime(at));
      expect(a['category'], [
        ...(b['category'] as List),
        ...(fresh.toJson()['category'] as List),
      ]);
      // The narrative told the old words.
      expect(a.containsKey('text'), isFalse);
      // Nothing else differs, and nothing is added.
      for (final k in ['content', 'date', 'category', 'text']) {
        a.remove(k);
        b.remove(k);
      }
      expect(a, b);
      // By name, the ones measured or read as lost before.
      expect(after.description?.valueString, 'Ward round');
      expect(after.author!.map((r) => r.reference?.valueString), [
        other,
        'Practitioner/pr-osei',
      ]);
      expect(after.authenticator?.reference?.valueString, other);
      expect(after.context!.encounter, hasLength(2));
      expect(after.securityLabel, hasLength(1));
      expect(after.relatesTo, hasLength(1));
    });

    test('the person saving is added to the writers, once', () {
      final theirs = held(
        author: [Reference(reference: FhirString(other))],
      );
      final once = note().record(at, held: theirs);
      expect(once.author!.map((r) => r.reference?.valueString), [
        other,
        'Practitioner/pr-osei',
      ]);
      final twice = note().record(at, held: once);
      expect(twice.author, hasLength(2));
    });

    test('signed: final, the signer its authenticator, the rest as held', () {
      final signed = note().record(at, signed: true, held: held());
      expect(signed.docStatus?.valueString, 'final');
      expect(
        signed.authenticator?.reference?.valueString,
        'Practitioner/pr-osei',
      );
      expect(signed.description?.valueString, 'Ward round');
      expect(signed.author, hasLength(2));
    });

    test("a held draft with no stay takes the pane's; one with none of "
        "the note's codes or marks gets them", () {
      final bare = DocumentReference(
        id: FhirId('note-1'),
        status: DocumentReferenceStatus.current,
        description: FhirString('Bare'),
        content: [
          DocumentReferenceContent(
            attachment: Attachment(contentType: FhirCode('application/pdf')),
          ),
        ],
      );
      const n = ProgressNote(
        id: 'note-1',
        patientId: 'p1',
        author: me,
        names: ['Interval history', 'Physical exam', 'Assessment'],
        parts: ['Slept.', '', ''],
        language: 'en',
        encounter: 'Encounter/e9',
        test: true,
      );
      final fresh = n.record(at).toJson();
      final after = n.record(at, held: bare).toJson();
      expect(after['description'], 'Bare');
      expect(
        (after['content'] as List).last,
        (bare.toJson()['content'] as List)[0],
      );
      after
        ..remove('description')
        ..['content'] = (after['content'] as List).sublist(
          0,
          (after['content'] as List).length - 1,
        );
      expect(after, fresh);
    });

    test('namesAnotherWriter', () {
      expect(namesAnotherWriter(held(), me), isTrue);
      expect(namesAnotherWriter(note().record(at), me), isFalse);
    });
  });

  test('newRecordId makes a new version 4 UUID each time', () {
    final ids = {for (var i = 0; i < 1000; i++) newRecordId()};
    expect(ids, hasLength(1000));
    expect(
      ids.every(
        RegExp(
          '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-'
          r'[0-9a-f]{12}$',
        ).hasMatch,
      ),
      isTrue,
    );
  });
}
