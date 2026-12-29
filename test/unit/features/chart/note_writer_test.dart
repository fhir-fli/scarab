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
    DocumentReference held({
      List<Reference>? author,
      NarrativeStatus narrative = NarrativeStatus.generated,
    }) => note()
        .record(DateTime.utc(2026, 12, 27, 9))
        .copyWith(
          meta: FhirMeta(
            versionId: FhirId('4'),
            lastUpdated: FhirInstant.fromString('2026-12-27T09:00:00Z'),
            source: FhirUri('http://example.org/source'),
            profile: [FhirCanonical(noteProfile)],
            security: [label],
            tag: [Coding(code: FhirCode('ward-round'))],
          ),
          implicitRules: FhirUri('http://example.org/rules'),
          language: CommonLanguages('en'),
          text: Narrative(
            status: narrative,
            div: FhirXhtml(
              '<div xmlns="http://www.w3.org/1999/xhtml">old words</div>',
            ),
          ),
          contained: [Organization(id: FhirId('o'))],
          modifierExtension: [
            FhirExtension(
              url: FhirUri('http://example.org/m'),
              valueBoolean: FhirBoolean(true),
            ),
          ],
          masterIdentifier: Identifier(value: FhirString('master-1')),
          subject: Reference(
            reference: FhirString('Patient/p1'),
            display: FhirString('A, B'),
            identifier: Identifier(value: FhirString('mrn-1')),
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
            event: [CodeableConcept(text: FhirString('Round'))],
            period: Period(start: FhirDateTime.fromString('2026-12-27')),
            facilityType: CodeableConcept(text: FhirString('Ward')),
            practiceSetting: CodeableConcept(text: FhirString('Medicine')),
            sourcePatientInfo: Reference(
              reference: FhirString('Patient/p1/_history/1'),
            ),
            related: [Reference(reference: FhirString('Observation/o1'))],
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

    test('every field a DocumentReference can carry is set in the held '
        'draft of these tests', () {
      // fhir_r4 0.19.0 DocumentReference: 24 elements. So "nothing else
      // differs" above compares none of them absent with absent.
      expect(held().toJson().keys.toSet(), {
        'resourceType',
        'id',
        'meta',
        'implicitRules',
        'language',
        'text',
        'contained',
        'extension',
        'modifierExtension',
        'masterIdentifier',
        'identifier',
        'status',
        'docStatus',
        'type',
        'category',
        'subject',
        'date',
        'author',
        'authenticator',
        'custodian',
        'relatesTo',
        'description',
        'securityLabel',
        'content',
        'context',
      });
      expect(
        (held().toJson()['context'] as Map).keys.toSet(),
        {
          'encounter',
          'event',
          'period',
          'facilityType',
          'practiceSetting',
          'sourcePatientInfo',
          'related',
        },
      );
    });

    test('a narrative a person wrote is kept; one made from the data is '
        'not', () {
      for (final (status, kept) in [
        (NarrativeStatus.generated, false),
        (NarrativeStatus.extensions, false),
        (NarrativeStatus.additional, true),
        (NarrativeStatus.empty_, true),
      ]) {
        final before = held(narrative: status);
        final after = note().record(at, held: before);
        expect(
          after.text?.toJson(),
          kept ? before.text!.toJson() : null,
          reason: '$status',
        );
      }
    });

    test('the held copies of the words are replaced however their type is '
        'spelled; other forms are kept', () {
      DocumentReferenceContent of(String? type, {bool data = true}) =>
          DocumentReferenceContent(
            attachment: Attachment(
              contentType: type == null ? null : FhirCode(type),
              data: data ? FhirBase64Binary('b2xk') : null,
              url: data ? null : FhirUrl('Binary/b'),
            ),
          );
      final fresh = note().record(at).content.length;
      for (final type in [
        'text/plain',
        'Text/Plain',
        'TEXT/PLAIN; charset=utf-8',
        'application/xhtml+xml',
        'application/xhtml+xml; charset=utf-8',
        'Application/XHTML+XML',
        null,
      ]) {
        final after = note().record(
          at,
          held: held().copyWith(content: [of(type)]),
        );
        expect(after.content, hasLength(fresh), reason: '$type');
      }
      // Not a copy of the words: a PDF, and a link with no type.
      for (final other in [of('application/pdf'), of(null, data: false)]) {
        final after = note().record(
          at,
          held: held().copyWith(content: [other]),
        );
        expect(after.content, hasLength(fresh + 1));
        expect(after.content.last.toJson(), other.toJson());
      }
    });

    test('a held type with other codes only gets the note code first; a '
        'held clinical-note category is not written twice; a held context '
        "with no stay gets the pane's and keeps the rest; another patient "
        'as subject is not kept', () {
      const n = ProgressNote(
        id: 'note-1',
        patientId: 'p1',
        author: me,
        names: ['Interval history', 'Physical exam', 'Assessment'],
        parts: ['Slept.', '', ''],
        language: 'en',
        encounter: 'Encounter/e9',
      );
      final fresh = n.record(at);
      final before = held().copyWith(
        type: CodeableConcept(
          coding: [
            Coding(
              system: FhirUri('http://example.org/types'),
              code: FhirCode('ward'),
            ),
          ],
          text: FhirString('Ward note'),
        ),
        category: fresh.category,
        context: DocumentReferenceContext(
          facilityType: CodeableConcept(text: FhirString('Ward')),
        ),
        subject: Reference(
          reference: FhirString('Patient/other'),
          display: FhirString('Someone else'),
        ),
      );
      final after = n.record(at, held: before);
      expect(
        [for (final c in after.type!.coding!) c.code?.valueString],
        ['11506-3', 'ward'],
      );
      expect(after.type!.text?.valueString, 'Ward note');
      expect(after.category, hasLength(1));
      expect(after.context!.toJson(), {
        'encounter': [
          {'reference': 'Encounter/e9'},
        ],
        'facilityType': {'text': 'Ward'},
      });
      expect(after.subject!.toJson(), {'reference': 'Patient/p1'});
    });

    test('namesAnotherWriter: another person, or an author with no '
        'reference; not the person under any of their own records, a '
        'device or an organisation', () {
      const own = {'Practitioner/pr-osei', 'Practitioner/pr-osei-main'};
      bool named(List<Reference> authors) => namesAnotherWriter(
        note().record(at).copyWith(author: authors),
        own,
      );
      Reference ref(String r) => Reference(reference: FhirString(r));
      expect(named([ref('Practitioner/pr-osei')]), isFalse);
      expect(
        named([
          ref('Practitioner/pr-osei'),
          ref('Practitioner/pr-osei-main'),
        ]),
        isFalse,
      );
      expect(named([ref('Practitioner/pr-osei'), ref('Device/d1')]), isFalse);
      expect(
        named([ref('Practitioner/pr-osei'), ref('Organization/o1')]),
        isFalse,
      );
      expect(named([]), isFalse);
      expect(named([ref('Practitioner/pr-osei'), ref(other)]), isTrue);
      expect(
        named([ref('Practitioner/pr-osei'), ref('PractitionerRole/r1')]),
        isTrue,
      );
      expect(
        named([ref('Practitioner/pr-osei'), ref('RelatedPerson/rp1')]),
        isTrue,
      );
      expect(
        named([
          ref('Practitioner/pr-osei'),
          Reference(display: FhirString('Someone')),
        ]),
        isTrue,
      );
      expect(
        named([
          ref('Practitioner/pr-osei'),
          Reference(identifier: Identifier(value: FhirString('x'))),
        ]),
        isTrue,
      );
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
