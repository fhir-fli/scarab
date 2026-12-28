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
