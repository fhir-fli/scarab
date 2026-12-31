import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/security/access.dart';
import 'package:scarab/core/security/roles.dart';
import 'package:scarab/core/security/sign_in_audit.dart';
import 'package:scarab/features/chart/allergy_record.dart';
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/features/chart/note_writer.dart';
import 'package:scarab/shared/providers/store_provider.dart';

import '../../../helpers/fhir_builders.dart';
import '../../../helpers/riverpod_helpers.dart';
import '../../../helpers/session_helpers.dart';
import '../../../helpers/store_helpers.dart';

const _clinical =
    'http://terminology.hl7.org/CodeSystem/allergyintolerance-clinical';
const _verification =
    'http://terminology.hl7.org/CodeSystem/allergyintolerance-verification';
const _allergyProfile =
    'http://fhir-fli.dev/bumblebee/StructureDefinition/bumblebee-allergy';
const _listProfile =
    'http://fhir-fli.dev/bumblebee/StructureDefinition/bumblebee-allergy-list';
const _noneNote = 'An allergy was recorded';

Map<String, dynamic> _status(String system, String code) => {
  'coding': [
    {'system': system, 'code': code},
  ],
};

void main() {
  const me = AuditPerson(
    practitionerId: 'pr-osei',
    personId: testPersonId,
    name: 'Dr. B. Osei',
  );
  final at = DateTime.utc(2026, 12, 8, 14, 32);
  final later = DateTime.utc(2026, 12, 9, 9, 5);

  AllergyIntolerance allergy(
    String id, {
    String text = 'Penicillin',
    String? clinical = 'active',
    String? verification,
    String? code,
    String? recorded,
    String patient = 'p1',
  }) => AllergyIntolerance(
    id: FhirId(id),
    clinicalStatus: clinical == null
        ? null
        : CodeableConcept.fromJson(_status(_clinical, clinical)),
    verificationStatus: verification == null
        ? null
        : CodeableConcept.fromJson(_status(_verification, verification)),
    code: CodeableConcept(
      coding: code == null
          ? null
          : [
              Coding(
                system: FhirUri('http://snomed.info/sct'),
                code: FhirCode(code),
              ),
            ],
      text: FhirString(text),
    ),
    patient: Reference(reference: FhirString('Patient/$patient')),
    recordedDate: recorded == null ? null : FhirDateTime.fromString(recorded),
  );

  FhirList list(
    String id, {
    List<String> entries = const [],
    String? reason,
    String? why,
    String date = '2026-12-06T08:20:00+00:00',
    String code = '52472-8',
    String status = 'current',
  }) => FhirList.fromJson({
    'resourceType': 'List',
    'id': id,
    'status': status,
    'mode': 'working',
    'code': {
      'coding': [
        {'system': 'http://loinc.org', 'code': code},
      ],
    },
    'subject': {'reference': 'Patient/p1'},
    'date': date,
    'source': {'reference': 'Practitioner/pr-mensah'},
    if (entries.isNotEmpty)
      'entry': [
        for (final e in entries)
          {
            'item': {'reference': 'AllergyIntolerance/$e'},
          },
      ],
    if (reason != null)
      'emptyReason': {
        'coding': [
          {
            'system': 'http://terminology.hl7.org/CodeSystem/list-empty-reason',
            'code': reason,
          },
        ],
        'text': ?why,
      },
  });

  Future<AllergyRecord> read(FhirStore store, [String patient = 'p1']) =>
      readAllergyRecord(store, patient);

  var made = 0;
  setUp(() => made = 0);
  AllergyWriter writer(
    AllergyRecord record, {
    String? encounter,
    bool test = false,
  }) => AllergyWriter(
    record: record,
    person: me,
    noneKnownNote: _noneNote,
    encounter: encounter,
    test: test,
    newId: () => 'new-${++made}',
  );

  /// What the store holds, with what the store itself adds taken off.
  Map<String, dynamic> stored(Resource? r) {
    final json = r!.toJson();
    final meta = (json['meta'] as Map?)?.cast<String, dynamic>() ?? {}
      ..remove('versionId')
      ..remove('lastUpdated');
    if (meta.isEmpty) {
      json.remove('meta');
    } else {
      json['meta'] = meta;
    }
    return json;
  }

  Future<Map<String, dynamic>> held(
    FhirStore store,
    String type,
    String id,
  ) async => stored(await store.read(resourceType: type, id: id));

  List<String> entriesOf(Map<String, dynamic> list) => [
    for (final e in (list['entry'] as List?) ?? const [])
      ((e as Map)['item'] as Map)['reference'] as String,
  ];

  group('the record as read', () {
    test('nothing stored: nobody has asked, and nobody confirmed', () {
      final r = AllergyRecord.of('p1', const [], const []);
      expect(r.state, AllergyState.notAsked);
      expect(r.confirmed, isNull);
      expect(r.list, isNull);
      expect(r.couldNotAskWhy, isNull);
    });

    test('allergies in force with no list: listed, oldest recorded first, '
        'not confirmed', () {
      final r = AllergyRecord.of('p1', [
        allergy('b', text: 'Latex', recorded: '2024-07-02'),
        allergy('a', text: 'Sulfa', recorded: '2019-11-18'),
        allergy('c', text: 'Egg', clinical: null),
      ], const []);
      expect(r.state, AllergyState.listed);
      // One with no recorded date sorts first; one with no status is in
      // force.
      expect(r.active.map((a) => a.id?.valueString), ['c', 'a', 'b']);
      expect(r.confirmed, isNull);
    });

    test('no known allergy, or no known drug allergy, reads none known', () {
      for (final code in ['716186003', '409137002']) {
        final r = AllergyRecord.of('p1', [
          allergy('n', code: code),
        ], const []);
        expect(r.state, AllergyState.noneKnown, reason: code);
        expect(r.active, isEmpty);
        expect(r.noneKnown, hasLength(1));
      }
    });

    test('no known food, environmental or latex allergy is neither an '
        'allergy nor none known', () {
      for (final code in ['429625007', '428607008', '716184000']) {
        final r = AllergyRecord.of('p1', [
          allergy('n', code: code),
        ], const []);
        expect(r.state, AllergyState.notAsked, reason: code);
        expect(r.active, isEmpty);
        expect(r.noneKnown, isEmpty);
        expect(r.oneKind, hasLength(1));
      }
    });

    test('an allergy beside a none-known record: listed', () {
      final r = AllergyRecord.of('p1', [
        allergy('n', code: '716186003'),
        allergy('a'),
      ], const []);
      expect(r.state, AllergyState.listed);
    });

    test('inactive, resolved, refuted and entered in error are not in '
        'force, and none is dropped', () {
      final r = AllergyRecord.of('p1', [
        allergy('i', clinical: 'inactive'),
        allergy('r', clinical: 'resolved'),
        allergy('f', verification: 'refuted'),
        allergy('e', clinical: null, verification: 'entered-in-error'),
        allergy('u', verification: 'unconfirmed'),
      ], const []);
      expect(r.active.map((a) => a.id?.valueString), ['u']);
      expect(
        r.notActive.map((a) => a.id?.valueString),
        unorderedEquals(['i', 'r', 'f', 'e']),
      );
    });

    test('an allergy the list does not name is still in force', () {
      final r = AllergyRecord.of(
        'p1',
        [allergy('a'), allergy('b', text: 'Latex')],
        [
          list('allergies-p1', entries: ['a']),
        ],
      );
      expect(r.active, hasLength(2));
      expect(r.confirmed?.at, DateTime.utc(2026, 12, 6, 8, 20));
      expect(
        r.confirmed?.by?.reference?.valueString,
        'Practitioner/pr-mensah',
      );
    });

    test('an empty list that says unavailable: could not ask, with why, '
        'when and who', () {
      final r = AllergyRecord.of('p1', const [], [
        list('allergies-p1', reason: 'unavailable', why: 'unconscious'),
      ]);
      expect(r.state, AllergyState.couldNotAsk);
      expect(r.couldNotAskWhy, 'unconscious');
      expect(r.confirmed?.at, DateTime.utc(2026, 12, 6, 8, 20));
    });

    test('an empty list that says not asked, or names only records no '
        'longer in force: nobody has asked, and no confirmation shown', () {
      for (final l in [
        list('allergies-p1', reason: 'notasked'),
        list('allergies-p1', entries: ['i']),
      ]) {
        final r = AllergyRecord.of(
          'p1',
          [
            allergy('i', clinical: 'inactive'),
          ],
          [l],
        );
        expect(r.state, AllergyState.notAsked);
        expect(r.confirmed, isNull);
        expect(r.couldNotAskWhy, isNull);
      }
    });

    test('the list: the one this app makes before a newer one from elsewhere; '
        'the newest of others; never another kind of list or one entered '
        'in error', () {
      AllergyRecord of(List<FhirList> lists) =>
          AllergyRecord.of('p1', const [], lists);
      expect(
        of([
          list('other', date: '2026-12-07T00:00:00+00:00'),
          list('allergies-p1'),
        ]).list?.id?.valueString,
        'allergies-p1',
      );
      expect(
        of([
          list('old', date: '2026-12-01T00:00:00+00:00'),
          list('new', date: '2026-12-07T00:00:00+00:00'),
        ]).list?.id?.valueString,
        'new',
      );
      expect(
        of([
          list('medicines', code: '10160-0'),
          list('wrong', status: 'entered-in-error'),
        ]).list,
        isNull,
      );
    });
  });

  group('the list id', () {
    test('is worked out from the patient id, the same every time', () {
      expect(allergyListId('p1'), 'allergies-p1');
      const uuid = '5b1c2f0e-8c1d-4f6a-9a3e-0d2b7c4e9f10';
      expect(allergyListId(uuid), 'allergies-$uuid');
      expect(FhirId(allergyListId(uuid)).valueString, hasLength(46));
    });

    test('a patient id too long to carry is carried as a hash: a valid '
        'id, different for different patients', () {
      final a = allergyListId('a' * 64);
      final b = allergyListId('${'a' * 63}b');
      expect(a, matches(RegExp(r'^[A-Za-z0-9\-\.]{1,64}$')));
      expect(a, hasLength(64));
      expect(a, isNot(b));
      expect(allergyListId('a' * 64), a);
      // 54 characters is the longest carried whole.
      expect(allergyListId('p' * 54), 'allergies-${'p' * 54}');
      expect(allergyListId('p' * 55), isNot(contains('ppp')));
    });
  });

  group('none known', () {
    test('writes exactly the no-known-allergy record and the list that '
        'names it', () async {
      final store = await memoryStore(seed: [buildPatient(id: 'p1')]);
      await saveAllergies(
        store,
        writer(await read(store), encounter: 'Encounter/e1').noneKnown(at),
      );
      final record = await held(store, 'AllergyIntolerance', 'new-1');
      expect(record, {
        'resourceType': 'AllergyIntolerance',
        'id': 'new-1',
        'meta': {
          'profile': [_allergyProfile],
        },
        'clinicalStatus': _status(_clinical, 'active'),
        'verificationStatus': _status(_verification, 'confirmed'),
        'code': {
          'coding': [
            {
              'system': 'http://snomed.info/sct',
              'code': '716186003',
              'display': 'No known allergy',
            },
          ],
        },
        'patient': {'reference': 'Patient/p1'},
        'encounter': {'reference': 'Encounter/e1'},
        'recordedDate': offsetTime(at),
        'recorder': me.reference.toJson(),
      });
      final l = await held(store, 'List', 'allergies-p1');
      expect(l, {
        'resourceType': 'List',
        'id': 'allergies-p1',
        'meta': {
          'profile': [_listProfile],
        },
        'status': 'current',
        'mode': 'working',
        'code': {
          'coding': [
            {
              'system': 'http://loinc.org',
              'code': '52472-8',
              'display': 'Allergies and Adverse Drug Reactions',
            },
          ],
        },
        'subject': {'reference': 'Patient/p1'},
        'encounter': {'reference': 'Encounter/e1'},
        'date': offsetTime(at),
        'source': me.reference.toJson(),
        'entry': [
          {
            'item': {'reference': 'AllergyIntolerance/new-1'},
          },
        ],
      });

      // Against bumblebee's own examples (ig/input/fsh/examples.fsh, main
      // de5dba8: example-no-known-allergy and example-allergy-list), both
      // ways: every element an example has, we write with its value; and
      // what we write beyond them is named here.
      const exampleRecord = {
        'clinicalStatus': {
          'coding': [
            {'system': _clinical, 'code': 'active'},
          ],
        },
        'verificationStatus': {
          'coding': [
            {'system': _verification, 'code': 'confirmed'},
          ],
        },
        'code': {
          'coding': [
            {
              'system': 'http://snomed.info/sct',
              'code': '716186003',
              'display': 'No known allergy',
            },
          ],
        },
      };
      for (final MapEntry(:key, :value) in exampleRecord.entries) {
        expect(record[key], value, reason: key);
      }
      expect(
        record.keys.toSet().difference({
          ...exampleRecord.keys,
          'resourceType',
          'id',
          'patient',
          'recordedDate',
        }),
        {'meta', 'encounter', 'recorder'},
      );
      const exampleList = {
        'status': 'current',
        'mode': 'working',
      };
      for (final MapEntry(:key, :value) in exampleList.entries) {
        expect(l[key], value, reason: key);
      }
      expect(((l['code'] as Map)['coding'] as List).single, {
        'system': 'http://loinc.org',
        'code': '52472-8',
        // The example list has no display; FHIR's own example list does.
        'display': 'Allergies and Adverse Drug Reactions',
      });
      expect(
        l.keys.toSet().difference({
          ...exampleList.keys,
          'resourceType',
          'id',
          'code',
          'subject',
          'date',
          'entry',
        }),
        {'meta', 'encounter', 'source'},
      );

      final after = await read(store);
      expect(after.state, AllergyState.noneKnown);
      expect(after.confirmed?.at, at);
      expect(
        after.confirmed?.by?.reference?.valueString,
        'Practitioner/pr-osei',
      );
    });

    test(
      'with a none-known record already in force, makes no second one',
      () async {
        final store = await memoryStore(
          seed: [
            buildPatient(id: 'p1'),
            allergy('n', code: '716186003'),
            list('allergies-p1', entries: ['n']),
          ],
        );
        await saveAllergies(store, writer(await read(store)).noneKnown(at));
        final after = await read(store);
        expect(after.noneKnown.map((a) => a.id?.valueString), ['n']);
        expect(entriesOf(stored(after.list)), ['AllergyIntolerance/n']);
        // Said again: the confirmation moves to now.
        expect(after.confirmed?.at, at);
        expect(made, 0);
      },
    );

    test('is refused while an allergy is in force', () {
      expect(
        () => writer(
          AllergyRecord.of('p1', [allergy('a')], const []),
        ).noneKnown(at),
        throwsA(
          isA<AllergyRefused>().having(
            (e) => e.why,
            'why',
            AllergyRefusal.notNow,
          ),
        ),
      );
    });

    test('takes the place of could not ask: the reason goes', () async {
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          list('allergies-p1', reason: 'unavailable', why: 'unconscious'),
        ],
      );
      await saveAllergies(store, writer(await read(store)).noneKnown(at));
      final l = await held(store, 'List', 'allergies-p1');
      expect(l.containsKey('emptyReason'), isFalse);
      expect(entriesOf(l), ['AllergyIntolerance/new-1']);
      expect(l['date'], offsetTime(at));
    });
  });

  group('confirm, nothing new', () {
    test('moves the date, who and the stay; the contents stay', () async {
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          allergy('a'),
          list('allergies-p1', entries: ['a']),
        ],
      );
      await saveAllergies(
        store,
        writer(await read(store), encounter: 'Encounter/e2').confirm(later),
      );
      final l = await held(store, 'List', 'allergies-p1');
      expect(l['date'], offsetTime(later));
      expect(l['source'], me.reference.toJson());
      expect(l['encounter'], {'reference': 'Encounter/e2'});
      expect(entriesOf(l), ['AllergyIntolerance/a']);
      // Every confirmation stays on record: the earlier version is kept.
      final versions = await store.history(
        resourceType: 'List',
        id: 'allergies-p1',
      );
      expect(versions, hasLength(2));
      expect(
        (versions.first as FhirList).source?.reference?.valueString,
        'Practitioner/pr-mensah',
      );
    });

    test('with no list yet, makes it, naming every allergy in force', () async {
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          allergy('a'),
          allergy('b', text: 'Latex'),
          allergy('i', text: 'Egg', clinical: 'inactive'),
        ],
      );
      await saveAllergies(store, writer(await read(store)).confirm(at));
      expect(
        entriesOf(await held(store, 'List', 'allergies-p1')),
        unorderedEquals(['AllergyIntolerance/a', 'AllergyIntolerance/b']),
      );
    });

    test('puts a list right that a sync left short or long', () async {
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          allergy('a'),
          allergy('b', text: 'Latex'),
          allergy('i', text: 'Egg', clinical: 'inactive'),
          list('allergies-p1', entries: ['i', 'a']),
        ],
      );
      await saveAllergies(store, writer(await read(store)).confirm(at));
      expect(entriesOf(await held(store, 'List', 'allergies-p1')), [
        'AllergyIntolerance/a',
        'AllergyIntolerance/b',
      ]);
    });

    test('is refused with nothing to confirm', () {
      for (final lists in [
        const <FhirList>[],
        [list('allergies-p1', reason: 'unavailable', why: 'no time')],
      ]) {
        expect(
          () => writer(AllergyRecord.of('p1', const [], lists)).confirm(at),
          throwsA(isA<AllergyRefused>()),
        );
      }
    });

    test(
      'changes a list from elsewhere in place, making no second list',
      () async {
        final store = await memoryStore(
          seed: [
            buildPatient(id: 'p1'),
            allergy('a'),
            list('from-elsewhere', entries: ['a']),
          ],
        );
        await saveAllergies(store, writer(await read(store)).confirm(later));
        expect(
          await store.read(resourceType: 'List', id: 'allergies-p1'),
          null,
        );
        expect(
          (await held(store, 'List', 'from-elsewhere'))['date'],
          offsetTime(later),
        );
      },
    );
  });

  group('could not ask', () {
    test('writes the empty list with its reason, when and who', () async {
      final store = await memoryStore(seed: [buildPatient(id: 'p1')]);
      await saveAllergies(
        store,
        writer(await read(store)).couldNotAsk(at, ' unconscious '),
      );
      final l = await held(store, 'List', 'allergies-p1');
      expect(l.containsKey('entry'), isFalse);
      expect(l['emptyReason'], {
        'coding': [
          {
            'system': 'http://terminology.hl7.org/CodeSystem/list-empty-reason',
            'code': 'unavailable',
            'display': 'Unavailable',
          },
        ],
        'text': 'unconscious',
      });
      expect(l['date'], offsetTime(at));
      expect(l['source'], me.reference.toJson());
      final after = await read(store);
      expect(after.state, AllergyState.couldNotAsk);
      expect(after.couldNotAskWhy, 'unconscious');
    });

    test('is refused with no reason, with an allergy in force, and with '
        'none known in force', () {
      AllergyRefusal? refusal(AllergyRecord r, String why) {
        try {
          writer(r).couldNotAsk(at, why);
        } on AllergyRefused catch (e) {
          return e.why;
        }
        return null;
      }

      expect(
        refusal(AllergyRecord.of('p1', const [], const []), '  '),
        AllergyRefusal.noReason,
      );
      expect(
        refusal(AllergyRecord.of('p1', [allergy('a')], const []), 'no time'),
        AllergyRefusal.notNow,
      );
      expect(
        refusal(
          AllergyRecord.of('p1', [
            allergy('n', code: '716186003'),
          ], const []),
          'no time',
        ),
        AllergyRefusal.notNow,
      );
    });
  });

  group('a new allergy', () {
    const full = AllergyEntry(
      substance: ' Penicillin ',
      reactions: [
        (text: 'Hives', snomed: '247472004'),
        (text: 'my own words', snomed: null),
        (text: '  ', snomed: null),
      ],
      severity: 'severe',
      when: '2010',
      who: WhoSaid.patient,
      confirmed: true,
    );

    test('writes exactly this record, and the list with it as its first '
        'entry, confirmed now', () async {
      final store = await memoryStore(seed: [buildPatient(id: 'p1')]);
      await saveAllergies(
        store,
        writer(
          await read(store),
          encounter: 'Encounter/e1',
        ).add(at, full),
      );
      expect(await held(store, 'AllergyIntolerance', 'new-1'), {
        'resourceType': 'AllergyIntolerance',
        'id': 'new-1',
        'meta': {
          'profile': [_allergyProfile],
        },
        'clinicalStatus': _status(_clinical, 'active'),
        'verificationStatus': _status(_verification, 'confirmed'),
        'code': {'text': 'Penicillin'},
        'patient': {'reference': 'Patient/p1'},
        'encounter': {'reference': 'Encounter/e1'},
        'onsetDateTime': '2010',
        'recordedDate': offsetTime(at),
        'recorder': me.reference.toJson(),
        'asserter': {'reference': 'Patient/p1'},
        'reaction': [
          {
            'manifestation': [
              {
                'coding': [
                  {
                    'system': 'http://snomed.info/sct',
                    'code': '247472004',
                    'display': 'Hives',
                  },
                ],
                'text': 'Hives',
              },
              {'text': 'my own words'},
            ],
            'severity': 'severe',
          },
        ],
      });
      final l = await held(store, 'List', 'allergies-p1');
      expect(entriesOf(l), ['AllergyIntolerance/new-1']);
      expect(l['date'], offsetTime(at));
      expect(l.containsKey('emptyReason'), isFalse);
      final after = await read(store);
      expect(after.state, AllergyState.listed);
      expect(after.confirmed?.at, at);
    });

    test('with only a substance: reported, not confirmed, and nothing '
        'else made up', () async {
      final store = await memoryStore(seed: [buildPatient(id: 'p1')]);
      await saveAllergies(
        store,
        writer(await read(store))
            .add(at, const AllergyEntry(substance: 'a rash from an injection')),
      );
      final record = await held(store, 'AllergyIntolerance', 'new-1');
      expect(record.keys.toSet(), {
        'resourceType',
        'id',
        'meta',
        'clinicalStatus',
        'verificationStatus',
        'code',
        'patient',
        'recordedDate',
        'recorder',
      });
      expect(
        record['verificationStatus'],
        _status(_verification, 'unconfirmed'),
      );
      // bumblebee's example-allergy (examples.fsh): active, unconfirmed,
      // the substance as text only.
      expect(record['clinicalStatus'], _status(_clinical, 'active'));
      expect(record['code'], {'text': 'a rash from an injection'});
    });

    test('when it happened: a year, month or day is a date; anything else '
        'is kept word for word', () async {
      final store = await memoryStore(seed: [buildPatient(id: 'p1')]);
      final cases = <String, MapEntry<String, String>>{
        '2010': const MapEntry('onsetDateTime', '2010'),
        '2010-06': const MapEntry('onsetDateTime', '2010-06'),
        ' 2010-06-12 ': const MapEntry('onsetDateTime', '2010-06-12'),
        'age 6 (about 1988)': const MapEntry(
          'onsetString',
          'age 6 (about 1988)',
        ),
        'about 2010': const MapEntry('onsetString', 'about 2010'),
        '2010-13': const MapEntry('onsetString', '2010-13'),
        '2010-02-31': const MapEntry('onsetString', '2010-02-31'),
        '20100': const MapEntry('onsetString', '20100'),
      };
      var n = 0;
      for (final MapEntry(key: words, value: want) in cases.entries) {
        n++;
        await saveAllergies(
          store,
          writer(await read(store))
              .add(at, AllergyEntry(substance: 'Substance $n', when: words)),
        );
        final record = await held(store, 'AllergyIntolerance', 'new-$n');
        expect(record[want.key], want.value, reason: words);
        expect(
          record.keys.where((k) => k.startsWith('onset')),
          [want.key],
          reason: words,
        );
      }
    });

    test('who said so: the patient by their record; family or a health '
        'worker by kind and words', () async {
      final store = await memoryStore(seed: [buildPatient(id: 'p1')]);
      await saveAllergies(
        store,
        writer(await read(store)).add(
          at,
          const AllergyEntry(
            substance: 'Egg',
            who: WhoSaid.family,
            whoWords: 'Family or carer',
          ),
        ),
      );
      await saveAllergies(
        store,
        writer(await read(store)).add(
          at,
          const AllergyEntry(
            substance: 'Latex',
            who: WhoSaid.healthWorker,
            whoWords: 'Health worker',
          ),
        ),
      );
      expect((await held(store, 'AllergyIntolerance', 'new-1'))['asserter'], {
        'type': 'RelatedPerson',
        'display': 'Family or carer',
      });
      expect((await held(store, 'AllergyIntolerance', 'new-2'))['asserter'], {
        'type': 'Practitioner',
        'display': 'Health worker',
      });
      expect(
        () => writer(AllergyRecord.of('p1', const [], const []))
            .add(at, const AllergyEntry(substance: 'Egg', who: WhoSaid.family)),
        throwsArgumentError,
      );
    });

    test('after none known: that record is made inactive with a note, '
        'and leaves the list; the confirmation does not move', () async {
      final store = await memoryStore(seed: [buildPatient(id: 'p1')]);
      await saveAllergies(store, writer(await read(store)).noneKnown(at));
      await saveAllergies(
        store,
        writer(await read(store))
            .add(later, const AllergyEntry(substance: 'Penicillin')),
      );
      final none = await held(store, 'AllergyIntolerance', 'new-1');
      expect(none['clinicalStatus'], _status(_clinical, 'inactive'));
      expect(none['verificationStatus'], _status(_verification, 'confirmed'));
      expect(none['note'], [
        {
          'authorReference': me.reference.toJson(),
          'time': offsetTime(later),
          'text': _noneNote,
        },
      ]);
      final l = await held(store, 'List', 'allergies-p1');
      expect(entriesOf(l), ['AllergyIntolerance/new-2']);
      // The list had an entry: adding is not a confirmation.
      expect(l['date'], offsetTime(at));
      final after = await read(store);
      expect(after.state, AllergyState.listed);
      expect(after.noneKnown, isEmpty);
      expect(after.notActive.map((a) => a.id?.valueString), ['new-1']);
    });

    test('to a list that has entries: date and who do not move; to an '
        'empty one they do, and its reason goes', () async {
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          allergy('a'),
          list('allergies-p1', entries: ['a']),
        ],
      );
      await saveAllergies(
        store,
        writer(await read(store))
            .add(later, const AllergyEntry(substance: 'Latex')),
      );
      var l = await held(store, 'List', 'allergies-p1');
      expect(l['date'], '2026-12-06T08:20:00+00:00');
      expect(l['source'], {'reference': 'Practitioner/pr-mensah'});
      expect(entriesOf(l), [
        'AllergyIntolerance/a',
        'AllergyIntolerance/new-1',
      ]);

      final empty = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          list('allergies-p1', reason: 'notasked'),
        ],
      );
      await saveAllergies(
        empty,
        writer(await read(empty))
            .add(later, const AllergyEntry(substance: 'Latex')),
      );
      l = await held(empty, 'List', 'allergies-p1');
      expect(l['date'], offsetTime(later));
      expect(l['source'], me.reference.toJson());
      expect(l.containsKey('emptyReason'), isFalse);
    });

    test('a list this app wrote as not asked is written again by every '
        'save, so a second save from one reading is refused', () async {
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          allergy('a'),
        ],
      );
      AllergySave dust(AllergyRecord r) =>
          writer(r).add(later, const AllergyEntry(substance: 'Dust'));
      await saveAllergies(
        store,
        writer(await read(store))
            .add(later, const AllergyEntry(substance: 'Egg')),
      );
      final r = await read(store);
      final save = dust(r);
      final again = dust(r);
      await saveAllergies(store, save);
      await expectLater(
        saveAllergies(store, again),
        throwsA(
          isA<AllergyRefused>().having(
            (e) => e.why,
            'why',
            AllergyRefusal.changedSince,
          ),
        ),
      );
      expect((await read(store)).active, hasLength(3));
    });

    test('two saves at once, with no list yet: one is refused', () async {
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          allergy('a'),
        ],
      );
      Future<bool> dust() => writeAllergies(
        store: store,
        patient: buildPatient(id: 'p1'),
        person: me,
        noneKnownNote: _noneNote,
        change: (w, _) => w.add(later, const AllergyEntry(substance: 'Dust')),
      ).then((_) => true, onError: (Object _) => false);
      final saved = await Future.wait([dust(), dust()]);
      expect(saved.where((x) => x), hasLength(1));
      expect((await read(store)).active, hasLength(2));
    });

    test('ending the only allergy the list names does not confirm the '
        'others', () async {
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          allergy('a'),
          allergy('b', text: 'Latex'),
          list('allergies-p1', entries: ['a']),
        ],
      );
      final r = await read(store);
      final a = r.active.firstWhere((x) => x.id?.valueString == 'a');
      await saveAllergies(store, writer(r).noLongerActive(later, a, 'Tested'));
      final after = await read(store);
      expect(after.state, AllergyState.listed);
      expect(after.confirmed, isNull);
    });

    // BumblebeeAllergyList.date is "Last confirmed": a save about one
    // allergy says nothing of the others nobody has confirmed.
    for (final (name, lists) in [
      ('no list', <FhirList>[]),
      (
        'a list that says not asked',
        [list('allergies-p1', reason: 'notasked')],
      ),
      (
        'a list that says none known',
        [list('allergies-p1', reason: 'nilknown')],
      ),
      (
        'a list that says could not ask',
        [list('allergies-p1', reason: 'unavailable')],
      ),
      (
        'a list of another allergy no longer in force',
        [
          list('allergies-p1', entries: ['i']),
        ],
      ),
    ]) {
      test('beside allergies nobody confirmed, with $name: no save but a '
          'confirmation confirms them', () async {
        for (final save in <AllergySave Function(AllergyWriter, AllergyRecord)>[
          (w, r) => w.add(later, const AllergyEntry(substance: 'Dust')),
          (w, r) => w.change(
            later,
            r.active.first,
            const AllergyEntry(substance: 'Penicillin', when: '2010'),
          ),
          (w, r) => w.noLongerActive(later, r.active.first, 'Tested'),
          (w, r) => w.activeAgain(later, r.notActive.first, note: 'Again'),
        ]) {
          final store = await memoryStore(
            seed: [
              buildPatient(id: 'p1'),
              allergy('a'),
              allergy('b', text: 'Latex'),
              allergy('i', text: 'Egg', clinical: 'inactive'),
              ...lists,
            ],
          );
          final r = await read(store);
          expect(r.confirmed, isNull);
          await saveAllergies(store, save(writer(r, encounter: 'e1'), r));
          var after = await read(store);
          expect(after.confirmed, isNull);
          // Whatever it said before must not come back as the patient's
          // state once these allergies are ended.
          final l = await held(store, 'List', 'allergies-p1');
          expect(l.containsKey('entry'), isFalse);
          expect(
            (((l['emptyReason'] as Map)['coding'] as List).single
                as Map)['code'],
            'notasked',
          );
          // Who confirmed it and at which visit: nobody, at none.
          if (lists.isEmpty) {
            expect(l.containsKey('source'), isFalse);
            expect(l.containsKey('encounter'), isFalse);
          }
          // Another save from the same reading is refused.
          await expectLater(
            saveAllergies(
              store,
              writer(r).add(later, const AllergyEntry(substance: 'Dust')),
            ),
            throwsA(anything),
          );
          expect((await read(store)).active.length, after.active.length);
          await saveAllergies(store, writer(after).confirm(later));
          after = await read(store);
          expect(after.confirmed?.at, later);
          expect(
            entriesOf(await held(store, 'List', 'allergies-p1')),
            unorderedEquals([
              for (final a in after.active)
                'AllergyIntolerance/${a.id!.valueString}',
            ]),
          );
        }
      });
    }

    test('is refused with no substance, with one already in force '
        '(whatever its case), and with a severity and no reaction', () {
      final r = AllergyRecord.of('p1', [allergy('a')], const []);
      AllergyRefusal? refusal(AllergyEntry e) {
        try {
          writer(r).add(at, e);
        } on AllergyRefused catch (x) {
          return x.why;
        }
        return null;
      }

      expect(
        refusal(const AllergyEntry(substance: '  ')),
        AllergyRefusal.noSubstance,
      );
      expect(
        refusal(const AllergyEntry(substance: ' PENICILLIN ')),
        AllergyRefusal.alreadyListed,
      );
      expect(
        refusal(const AllergyEntry(substance: 'Egg', severity: 'mild')),
        AllergyRefusal.severityWithoutReaction,
      );
      expect(
        refusal(
          const AllergyEntry(
            substance: 'Egg',
            severity: 'mild',
            reactions: [(text: ' ', snomed: null)],
          ),
        ),
        AllergyRefusal.severityWithoutReaction,
      );
      expect(refusal(const AllergyEntry(substance: 'Egg')), isNull);
    });

    test('about a fake patient, the record and the list are marked test '
        'data', () async {
      final store = await memoryStore(seed: [buildPatient(id: 'p1')]);
      await saveAllergies(
        store,
        writer(
          await read(store),
          test: true,
        ).add(at, const AllergyEntry(substance: 'Egg')),
      );
      for (final (type, id) in [
        ('AllergyIntolerance', 'new-1'),
        ('List', 'allergies-p1'),
      ]) {
        final r = await store.read(resourceType: type, id: id);
        expect(isTestRecord(r!), isTrue, reason: type);
      }
    });

    test('one inactive of the same name does not stop a new one', () {
      final r = AllergyRecord.of('p1', [
        allergy('i', clinical: 'inactive'),
      ], const []);
      expect(
        writer(r).add(at, const AllergyEntry(substance: 'Penicillin')).create,
        hasLength(2),
      );
    });
  });

  group('a change', () {
    final fromElsewhere = AllergyIntolerance.fromJson({
      'resourceType': 'AllergyIntolerance',
      'id': 'a',
      'clinicalStatus': _status(_clinical, 'active'),
      'verificationStatus': _status(_verification, 'unconfirmed'),
      'type': 'allergy',
      'category': ['food'],
      'criticality': 'high',
      'code': {
        'coding': [
          {
            'system': 'http://snomed.info/sct',
            'code': '227493005',
            'display': 'Cashew nuts',
          },
        ],
      },
      'patient': {'reference': 'Patient/p1'},
      'onsetDateTime': '2004',
      'recordedDate': '2014-10-09T14:58:00+11:00',
      'recorder': {'reference': 'Practitioner/example'},
      'asserter': {'reference': 'Patient/p1'},
      'note': [
        {'text': 'An earlier note.'},
      ],
      'reaction': [
        {
          'manifestation': [
            {
              'coding': [
                {
                  'system': 'http://snomed.info/sct',
                  'code': '39579001',
                  'display': 'Anaphylactic reaction',
                },
              ],
            },
          ],
          'description': 'Challenge protocol.',
          'onset': '2012-06-12',
          'severity': 'severe',
          'exposureRoute': {'text': 'Subcutaneous'},
        },
      ],
    });

    test('changes only what the form holds: who recorded it, its codes, '
        'and what the form does not show all stay', () async {
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          fromElsewhere,
          list('allergies-p1', entries: ['a']),
        ],
      );
      final before = await held(store, 'AllergyIntolerance', 'a');
      final r = await read(store);
      await saveAllergies(
        store,
        writer(r).change(
          later,
          r.active.single,
          const AllergyEntry(
            substance: 'Cashew nuts',
            reactions: [
              (text: 'Anaphylactic reaction', snomed: null),
              (text: 'Hives', snomed: '247472004'),
            ],
            severity: 'moderate',
            when: 'about 2004',
            who: WhoSaid.healthWorker,
            whoWords: 'Health worker',
            confirmed: true,
          ),
        ),
      );
      final after = await held(store, 'AllergyIntolerance', 'a');
      final reaction = ((before['reaction'] as List).single as Map)
          .cast<String, dynamic>();
      expect(
        after,
        {
          ...before,
          'verificationStatus': _status(_verification, 'confirmed'),
          'onsetString': 'about 2004',
          'asserter': {'type': 'Practitioner', 'display': 'Health worker'},
          'reaction': [
            {
              ...reaction,
              'manifestation': [
                // Its words unchanged: its code stays.
                (reaction['manifestation'] as List).single,
                {
                  'coding': [
                    {
                      'system': 'http://snomed.info/sct',
                      'code': '247472004',
                      'display': 'Hives',
                    },
                  ],
                  'text': 'Hives',
                },
              ],
              'severity': 'moderate',
            },
          ],
        }..remove('onsetDateTime'),
      );
      // The list names the same allergy: it is not saved again.
      expect(
        await store.history(resourceType: 'List', id: 'allergies-p1'),
        hasLength(1),
      );
    });

    test('new words for the substance drop its old codes; a field emptied '
        'in the form is taken off the record', () async {
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          // A reaction of signs and a severity only: nothing else goes
          // with it.
          fromElsewhere.copyWith(
            reaction: [
              AllergyIntoleranceReaction(
                manifestation: fromElsewhere.reaction!.single.manifestation,
                severity: AllergyIntoleranceSeverity.severe,
              ),
            ],
          ),
        ],
      );
      final r = await read(store);
      await saveAllergies(
        store,
        writer(
          r,
        ).change(later, r.active.single, const AllergyEntry(substance: 'Nuts')),
      );
      final after = await held(store, 'AllergyIntolerance', 'a');
      expect(after['code'], {'text': 'Nuts'});
      for (final gone in ['onsetDateTime', 'onsetString', 'asserter']) {
        expect(after.containsKey(gone), isFalse, reason: gone);
      }
      expect(after.containsKey('reaction'), isFalse);
      expect(
        after['verificationStatus'],
        _status(_verification, 'unconfirmed'),
      );
      expect(after['recordedDate'], '2014-10-09T14:58:00+11:00');
      expect(after['note'], [
        {'text': 'An earlier note.'},
      ]);
      // Nobody has confirmed the allergies: changing one does not, so no
      // list that says they were is made.
      expect((await read(store)).confirmed, isNull);
    });

    test('does not take off signs that a description, a route or a time is '
        'about, nor put others in their place', () {
      for (final reactions in const <List<AllergyReaction>>[
        [],
        [(text: 'Vomiting', snomed: null)],
      ]) {
        expect(
          () =>
              writer(
                AllergyRecord.of('p1', [fromElsewhere], const []),
              ).change(
                at,
                fromElsewhere,
                AllergyEntry(substance: 'Cashew nuts', reactions: reactions),
              ),
          throwsA(
            isA<AllergyRefused>().having(
              (e) => e.why,
              'why',
              AllergyRefusal.cannotShow,
            ),
          ),
        );
      }
    });

    test('each part of a reaction the form does not show keeps its signs', () {
      final plain = AllergyIntoleranceReaction(
        manifestation: [CodeableConcept(text: FhirString('Hives'))],
        severity: AllergyIntoleranceSeverity.mild,
      );
      expect(reactionHoldsMore(plain), isFalse);
      for (final more in [
        plain.copyWith(description: FhirString('both arms')),
        plain.copyWith(
          exposureRoute: CodeableConcept(text: FhirString('Oral')),
        ),
        plain.copyWith(onset: FhirDateTime.fromString('2011')),
        plain.copyWith(
          substance: CodeableConcept(text: FhirString('Penicillin V')),
        ),
        plain.copyWith(
          note: [Annotation(text: FhirMarkdown('Seen by the mother.'))],
        ),
      ]) {
        expect(reactionHoldsMore(more), isTrue);
      }
    });

    test('is refused for a record with several reactions, for one no '
        'longer in force, and to the name of another in force', () {
      final several = fromElsewhere.copyWith(
        reaction: [
          ...fromElsewhere.reaction!,
          AllergyIntoleranceReaction(
            manifestation: [CodeableConcept(text: FhirString('Urticaria'))],
          ),
        ],
      );
      AllergyRefusal? refusal(
        List<AllergyIntolerance> all,
        AllergyIntolerance a,
        String substance,
      ) {
        try {
          writer(
            AllergyRecord.of('p1', all, const []),
          ).change(at, a, AllergyEntry(substance: substance));
        } on AllergyRefused catch (e) {
          return e.why;
        }
        return null;
      }

      expect(canChangeAllergy(several), isFalse);
      expect(canChangeAllergy(fromElsewhere), isTrue);
      expect(
        refusal([several], several, 'Cashew nuts'),
        AllergyRefusal.cannotShow,
      );
      final gone = allergy('i', clinical: 'inactive');
      expect(refusal([gone], gone, 'Penicillin'), AllergyRefusal.notNow);
      final a = allergy('a');
      final b = allergy('b', text: 'Latex');
      expect(refusal([a, b], a, 'latex'), AllergyRefusal.alreadyListed);
      // Its own name is no clash.
      expect(refusal([a, b], a, 'penicillin'), isNull);
    });
  });

  group('no longer active, and entered in error', () {
    test('no longer active: inactive, with why, who and when; it leaves '
        'the list, whose confirmation does not move', () async {
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          allergy('a'),
          allergy('b', text: 'Latex'),
          list('allergies-p1', entries: ['a', 'b']),
        ],
      );
      final r = await read(store);
      await saveAllergies(
        store,
        writer(
          r,
        ).noLongerActive(later, r.active.first, ' Tolerated since '),
      );
      final a = await held(store, 'AllergyIntolerance', 'a');
      expect(a['clinicalStatus'], _status(_clinical, 'inactive'));
      expect(a.containsKey('verificationStatus'), isFalse);
      expect(a['note'], [
        {
          'authorReference': me.reference.toJson(),
          'time': offsetTime(later),
          'text': 'Tolerated since',
        },
      ]);
      final l = await held(store, 'List', 'allergies-p1');
      expect(entriesOf(l), ['AllergyIntolerance/b']);
      expect(l['date'], '2026-12-06T08:20:00+00:00');
      expect(l.containsKey('emptyReason'), isFalse);
    });

    test('entered in error: that verification status, and no clinical '
        'status (rule ait-2)', () async {
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          allergy('a', verification: 'unconfirmed'),
          allergy('b', text: 'Latex'),
        ],
      );
      final r = await read(store);
      await saveAllergies(
        store,
        writer(r).enteredInError(later, r.active.first, 'Wrong patient'),
      );
      final a = await held(store, 'AllergyIntolerance', 'a');
      expect(a.containsKey('clinicalStatus'), isFalse);
      expect(
        a['verificationStatus'],
        _status(_verification, 'entered-in-error'),
      );
      expect(((a['note'] as List).single as Map)['text'], 'Wrong patient');
      final after = await read(store);
      expect(after.active.map((x) => x.id?.valueString), ['b']);
      expect(after.notActive.map((x) => x.id?.valueString), ['a']);
    });

    test('the last allergy gone: the list is empty and says not asked; '
        'nobody has asked', () async {
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          allergy('a'),
          list('allergies-p1', entries: ['a']),
        ],
      );
      final r = await read(store);
      await saveAllergies(
        store,
        writer(r).noLongerActive(later, r.active.single, 'Tolerated since'),
      );
      final l = await held(store, 'List', 'allergies-p1');
      expect(l.containsKey('entry'), isFalse);
      expect(l['emptyReason'], {
        'coding': [
          {
            'system': 'http://terminology.hl7.org/CodeSystem/list-empty-reason',
            'code': 'notasked',
            'display': 'Not Asked',
          },
        ],
      });
      final after = await read(store);
      expect(after.state, AllergyState.notAsked);
      expect(after.confirmed, isNull);
    });

    group('a record changed after it was read', () {
      Matcher changedSince() => throwsA(
        isA<AllergyRefused>().having(
          (e) => e.why,
          'why',
          AllergyRefusal.changedSince,
        ),
      );

      test('an allergy: the later change stays, nothing is saved', () async {
        final store = await memoryStore(
          seed: [
            buildPatient(id: 'p1'),
            allergy('a'),
            list('allergies-p1', entries: ['a']),
          ],
        );
        final opened = await read(store);
        await saveAllergies(
          store,
          writer(opened).change(
            at,
            opened.active.single,
            const AllergyEntry(substance: 'Penicillin', when: '2010'),
          ),
        );
        final listBefore = await held(store, 'List', 'allergies-p1');
        // The record is read again before a save, but the form still holds
        // the allergy as it was opened.
        await expectLater(
          saveAllergies(
            store,
            writer(await read(store)).change(
              later,
              opened.active.single,
              const AllergyEntry(substance: 'Penicillin', confirmed: true),
            ),
          ),
          changedSince(),
        );
        final after = await read(store);
        expect(allergyWhen(after.active.single), '2010');
        expect(await held(store, 'List', 'allergies-p1'), listBefore);
      });

      test('the list: an allergy added meanwhile stays on it, and the new '
          'one is not saved without it', () async {
        final store = await memoryStore(
          seed: [
            buildPatient(id: 'p1'),
            allergy('a'),
            list('allergies-p1', entries: ['a']),
          ],
        );
        final opened = await read(store);
        await saveAllergies(
          store,
          writer(opened).add(at, const AllergyEntry(substance: 'Egg')),
        );
        await expectLater(
          saveAllergies(
            store,
            writer(opened).add(later, const AllergyEntry(substance: 'Latex')),
          ),
          changedSince(),
        );
        final after = await read(store);
        expect(
          after.active.map(allergySubstance),
          unorderedEquals(['Penicillin', 'Egg']),
        );
      });
    });

    test('none known entered in error: nobody has asked', () async {
      final store = await memoryStore(seed: [buildPatient(id: 'p1')]);
      await saveAllergies(store, writer(await read(store)).noneKnown(at));
      final r = await read(store);
      await saveAllergies(
        store,
        writer(r).enteredInError(later, r.noneKnown.single, 'Wrong patient'),
      );
      final after = await read(store);
      expect(after.state, AllergyState.notAsked);
      expect(after.notActive.map((x) => x.id?.valueString), ['new-1']);
      expect(
        (await held(store, 'List', 'allergies-p1')).containsKey('entry'),
        isFalse,
      );
    });

    test('are refused with no reason, and for a record not in force', () {
      final a = allergy('a');
      final gone = allergy('i', clinical: 'inactive');
      final r = AllergyRecord.of('p1', [a, gone], const []);
      for (final end in [
        writer(r).noLongerActive,
        writer(r).enteredInError,
      ]) {
        expect(
          () => end(at, a, '  '),
          throwsA(
            isA<AllergyRefused>().having(
              (e) => e.why,
              'why',
              AllergyRefusal.noReason,
            ),
          ),
        );
        expect(
          () => end(at, gone, 'Wrong patient'),
          throwsA(
            isA<AllergyRefused>().having(
              (e) => e.why,
              'why',
              AllergyRefusal.notNow,
            ),
          ),
        );
      }
    });

    test('a no-known-food-allergy record can be ended too', () async {
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          allergy('f', code: '429625007'),
        ],
      );
      final r = await read(store);
      await saveAllergies(
        store,
        writer(r).enteredInError(at, r.oneKind.single, 'Wrong patient'),
      );
      expect((await read(store)).oneKind, isEmpty);
    });
  });

  group('active again', () {
    test('an inactive allergy is active again, its earlier note kept, '
        'and is back on the list as its first entry', () async {
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          allergy('a'),
          list('allergies-p1', entries: ['a']),
        ],
      );
      var r = await read(store);
      await saveAllergies(
        store,
        writer(r).noLongerActive(at, r.active.single, 'Tolerated since'),
      );
      r = await read(store);
      await saveAllergies(
        store,
        writer(r)
            .activeAgain(later, r.notActive.single, note: 'Made active again'),
      );
      final a = await held(store, 'AllergyIntolerance', 'a');
      expect(a['clinicalStatus'], _status(_clinical, 'active'));
      expect(
        [for (final n in a['note'] as List) (n as Map)['text']],
        [
          'Tolerated since',
          'Made active again',
        ],
      );
      final l = await held(store, 'List', 'allergies-p1');
      expect(entriesOf(l), ['AllergyIntolerance/a']);
      expect(l.containsKey('emptyReason'), isFalse);
      // The list was empty: its first entry is a confirmation.
      expect(l['date'], offsetTime(later));
      expect((await read(store)).state, AllergyState.listed);
    });

    test(
      'while none known is in force: that record is made inactive',
      () async {
        final store = await memoryStore(
          seed: [
            buildPatient(id: 'p1'),
            allergy('i', clinical: 'inactive'),
            allergy('n', code: '716186003', text: 'No known allergy'),
            list('allergies-p1', entries: ['n']),
          ],
        );
        final r = await read(store);
        await saveAllergies(
          store,
          writer(
            r,
          ).activeAgain(later, r.notActive.single, note: 'Made active again'),
        );
        final after = await read(store);
        expect(after.state, AllergyState.listed);
        expect(after.noneKnown, isEmpty);
        expect(entriesOf(stored(after.list)), ['AllergyIntolerance/i']);
        expect(
          (await held(store, 'AllergyIntolerance', 'n'))['clinicalStatus'],
          _status(_clinical, 'inactive'),
        );
      },
    );

    test('is refused for one entered in error or refuted, for one in '
        'force, for a none-known record, when the same substance is in '
        'force, and with no note', () {
      AllergyRefusal? refusal(
        List<AllergyIntolerance> all,
        AllergyIntolerance a, {
        String note = 'Made active again',
      }) {
        try {
          writer(
            AllergyRecord.of('p1', all, const []),
          ).activeAgain(at, a, note: note);
        } on AllergyRefused catch (e) {
          return e.why;
        }
        return null;
      }

      final error = allergy(
        'e',
        clinical: null,
        verification: 'entered-in-error',
      );
      final refuted = allergy('f', verification: 'refuted');
      final live = allergy('a');
      final none = allergy('n', code: '716186003', clinical: 'inactive');
      final gone = allergy('i', clinical: 'inactive');
      expect(refusal([error], error), AllergyRefusal.notNow);
      expect(refusal([refuted], refuted), AllergyRefusal.notNow);
      expect(refusal([live], live), AllergyRefusal.notNow);
      expect(refusal([none], none), AllergyRefusal.notNow);
      expect(refusal([gone, live], gone), AllergyRefusal.alreadyListed);
      expect(refusal([gone], gone, note: ' '), AllergyRefusal.noReason);
      expect(refusal([gone], gone), isNull);
    });
  });

  group('saving', () {
    test(
      'a registration worker may not: refused, and nothing is stored',
      () async {
        final device = await memoryDevice();
        await device.create(buildPatient(id: 'p1'));
        final refusals = <AccessRefused>[];
        final store = await memoryStore(
          device: device,
          access: Access.of({ScarabRole.registration}),
          refusals: refusals,
        );
        final save = writer(AllergyRecord.of('p1', const [], const []))
            .add(at, const AllergyEntry(substance: 'Egg'));
        await expectLater(
          saveAllergies(store, save),
          throwsA(isA<AccessRefused>()),
        );
        expect(refusals, isNotEmpty);
        expect(
          await device.search(resourceType: 'AllergyIntolerance'),
          isEmpty,
        );
        expect(await device.search(resourceType: 'List'), isEmpty);
      },
    );

    test('from a record read before another phone made the list: refused '
        'whole, the allergy not stored either', () async {
      final store = await memoryStore(seed: [buildPatient(id: 'p1')]);
      final stale = await read(store);
      await saveAllergies(store, writer(stale).noneKnown(at));
      await expectLater(
        saveAllergies(
          store,
          writer(stale).add(later, const AllergyEntry(substance: 'Egg')),
        ),
        throwsA(
          isA<AllergyRefused>().having(
            (e) => e.why,
            'why',
            AllergyRefusal.alreadyStored,
          ),
        ),
      );
      final after = await read(store);
      expect(after.active, isEmpty);
      expect(after.state, AllergyState.noneKnown);
    });

    test('each version is saved as the person signed in', () async {
      final store = await memoryStore(seed: [buildPatient(id: 'p1')]);
      await saveAllergies(store, writer(await read(store)).noneKnown(at));
      final savers = await store.deviceForTesting.saversForTest([
        'AllergyIntolerance/new-1',
        'List/allergies-p1',
      ]);
      expect(savers['AllergyIntolerance/new-1']?.values, [testPersonId]);
      expect(savers['List/allergies-p1']?.values, [testPersonId]);
    });

    test('the records of another patient are not read or touched', () async {
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          buildPatient(id: 'p2'),
          allergy('other', patient: 'p2'),
        ],
      );
      final r = await read(store);
      expect(r.active, isEmpty);
      await saveAllergies(store, writer(r).noneKnown(at));
      expect((await read(store, 'p2')).active, hasLength(1));
      expect((await read(store, 'p2')).list, isNull);
    });
  });

  group('records as a sync or another system leaves them', () {
    Map<String, dynamic> two(String system, List<String> codes) => {
      'coding': [
        for (final c in codes) {'system': system, 'code': c},
      ],
    };

    test('a change that says confirmed, to a record with no status, '
        'gives it a clinical status too (rule ait-1); one that does not '
        'leaves it with none', () async {
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          allergy('a', clinical: null),
        ],
      );
      var r = await read(store);
      await saveAllergies(
        store,
        writer(r).change(
          later,
          r.active.single,
          const AllergyEntry(substance: 'Penicillin', when: '2010'),
        ),
      );
      var a = await held(store, 'AllergyIntolerance', 'a');
      expect(a.containsKey('verificationStatus'), isFalse);
      expect(a.containsKey('clinicalStatus'), isFalse);
      r = await read(store);
      await saveAllergies(
        store,
        writer(r).change(
          later,
          r.active.single,
          const AllergyEntry(substance: 'Penicillin', confirmed: true),
        ),
      );
      a = await held(store, 'AllergyIntolerance', 'a');
      expect(a['verificationStatus'], _status(_verification, 'confirmed'));
      expect(a['clinicalStatus'], _status(_clinical, 'active'));
    });

    group('an allergy and none known both in force', () {
      Future<FhirStore> both() => memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          allergy('a'),
          allergy('n', code: '716186003', text: 'No known allergy'),
          list('allergies-p1', entries: ['n']),
        ],
      );
      Future<void> noneEnded(FhirStore store) async {
        final n = await held(store, 'AllergyIntolerance', 'n');
        expect(n['clinicalStatus'], _status(_clinical, 'inactive'));
        expect(((n['note'] as List).single as Map)['text'], _noneNote);
      }

      test('confirm: the list names the allergy only, and none known is '
          'made inactive', () async {
        final store = await both();
        await saveAllergies(store, writer(await read(store)).confirm(later));
        expect(entriesOf(await held(store, 'List', 'allergies-p1')), [
          'AllergyIntolerance/a',
        ]);
        await noneEnded(store);
      });

      test('a change ends none known too; nobody has confirmed the '
          'allergy, so the list names nothing', () async {
        final store = await both();
        final r = await read(store);
        await saveAllergies(
          store,
          writer(r).change(
            later,
            r.active.single,
            const AllergyEntry(substance: 'Penicillin', when: '2010'),
          ),
        );
        final after = await read(store);
        expect(after.state, AllergyState.listed);
        expect(after.confirmed, isNull);
        final l = await held(store, 'List', 'allergies-p1');
        expect(l.containsKey('entry'), isFalse);
        expect(
          (((l['emptyReason'] as Map)['coding'] as List).single as Map)['code'],
          'notasked',
        );
        await noneEnded(store);
      });

      test('the allergy ended: nobody has asked, never none known', () async {
        final store = await both();
        final r = await read(store);
        await saveAllergies(
          store,
          writer(r).noLongerActive(later, r.active.single, 'Tolerated since'),
        );
        final after = await read(store);
        expect(after.state, AllergyState.notAsked);
        expect(after.confirmed, isNull);
        expect(after.noneKnown, isEmpty);
        final l = await held(store, 'List', 'allergies-p1');
        expect(l.containsKey('entry'), isFalse);
        expect(
          (((l['emptyReason'] as Map)['coding'] as List).single as Map)['code'],
          'notasked',
        );
        await noneEnded(store);
      });

      test('the none-known record ended: it is ended once, with the '
          'reason given', () async {
        final store = await both();
        final r = await read(store);
        final save = writer(
          r,
        ).enteredInError(later, r.noneKnown.single, 'Wrong patient');
        expect(
          save.update.map((x) => '${x.resourceType}/${x.id}'),
          unorderedEquals(['AllergyIntolerance/n', 'List/allergies-p1']),
        );
        await saveAllergies(store, save);
        final n = await held(store, 'AllergyIntolerance', 'n');
        expect(((n['note'] as List).single as Map)['text'], 'Wrong patient');
        expect((await read(store)).state, AllergyState.listed);
      });
    });

    test('a confirmation is shown only when the list names what is in '
        'force: never a could-not-ask as the confirmation of an '
        'allergy', () {
      final cant = list(
        'allergies-p1',
        reason: 'unavailable',
        why: 'unconscious',
      );
      final listed = AllergyRecord.of('p1', [allergy('a')], [cant]);
      expect(listed.state, AllergyState.listed);
      expect(listed.confirmed, isNull);
      expect(listed.couldNotAskWhy, isNull);
      final none = AllergyRecord.of(
        'p1',
        [
          allergy('n', code: '716186003'),
        ],
        [cant],
      );
      expect(none.state, AllergyState.noneKnown);
      expect(none.confirmed, isNull);
      // A list that names only an allergy no longer in force.
      final stale = AllergyRecord.of(
        'p1',
        [allergy('i', clinical: 'inactive'), allergy('a')],
        [
          list('allergies-p1', entries: ['i']),
        ],
      );
      expect(stale.state, AllergyState.listed);
      expect(stale.confirmed, isNull);
      // A list whose entry for the allergy is marked deleted.
      final struck = AllergyRecord.of(
        'p1',
        [allergy('a')],
        [
          FhirList.fromJson({
            ...list('allergies-p1').toJson(),
            'entry': [
              {
                'deleted': true,
                'item': {'reference': 'AllergyIntolerance/a'},
              },
            ],
          }),
        ],
      );
      expect(struck.confirmed, isNull);
    });

    test('the first allergy on a list that names only allergies no '
        'longer in force moves the confirmation', () async {
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          allergy('i', clinical: 'inactive'),
          list('allergies-p1', entries: ['i']),
        ],
      );
      await saveAllergies(
        store,
        writer(
          await read(store),
        ).add(later, const AllergyEntry(substance: 'Latex')),
      );
      final l = await held(store, 'List', 'allergies-p1');
      expect(l['date'], offsetTime(later));
      expect(l['source'], me.reference.toJson());
      expect((await read(store)).confirmed?.at, later);
    });

    test('a list entry marked deleted, or pointing at one version on '
        'another server, is written again as a plain entry; its flag '
        'stays', () async {
      final odd = FhirList.fromJson({
        ...list('allergies-p1').toJson(),
        'entry': [
          {
            'deleted': true,
            'item': {'reference': 'AllergyIntolerance/a'},
          },
          {
            'flag': {'text': 'checked'},
            'item': {
              'reference':
                  'http://other.example/fhir/AllergyIntolerance/b/_history/2',
              'display': 'Latex',
            },
          },
        ],
      });
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          allergy('a'),
          allergy('b', text: 'Latex'),
          odd,
        ],
      );
      await saveAllergies(store, writer(await read(store)).confirm(later));
      expect((await held(store, 'List', 'allergies-p1'))['entry'], [
        {
          'item': {'reference': 'AllergyIntolerance/a'},
        },
        {
          'flag': {'text': 'checked'},
          'item': {'reference': 'AllergyIntolerance/b', 'display': 'Latex'},
        },
      ]);
    });

    for (final (what, broken) in [
      ('entered in error', {'status': 'entered-in-error'}),
      ('retired', {'status': 'retired'}),
      (
        'given another code',
        {
          'code': {
            'coding': [
              {'system': 'http://loinc.org', 'code': '10160-0'},
            ],
          },
        },
      ),
      ('made a snapshot', {'mode': 'snapshot'}),
    ]) {
      test('the list this app makes, $what: not read, and the next save '
          'writes it again as the current list', () async {
        final store = await memoryStore(
          seed: [
            buildPatient(id: 'p1'),
            allergy('a'),
            FhirList.fromJson({
              ...list('allergies-p1', reason: 'unavailable').toJson(),
              ...broken,
            }),
          ],
        );
        final r = await read(store);
        expect(r.list, isNull);
        expect(r.state, AllergyState.listed);
        expect(r.confirmed, isNull);
        await saveAllergies(store, writer(r).confirm(later));
        final l = await held(store, 'List', 'allergies-p1');
        expect(l['status'], 'current');
        expect(l['mode'], 'working');
        expect(
          (((l['code'] as Map)['coding'] as List).single as Map)['code'],
          '52472-8',
        );
        expect(entriesOf(l), ['AllergyIntolerance/a']);
        expect(l.containsKey('emptyReason'), isFalse);
        expect(l['date'], offsetTime(later));
        expect((await read(store)).confirmed?.at, later);
        // The earlier version is kept.
        expect(
          await store.history(resourceType: 'List', id: 'allergies-p1'),
          hasLength(2),
        );
      });
    }

    test('after the list was deleted (a sync took it off the phone), the '
        'next save makes it again', () async {
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          allergy('a'),
        ],
      );
      await saveAllergies(store, writer(await read(store)).confirm(at));
      expect(
        await store.deviceForTesting.delete(
          resourceType: 'List',
          id: 'allergies-p1',
        ),
        isTrue,
      );
      final r = await read(store);
      expect(r.list, isNull);
      expect(r.unread, isNull);
      await saveAllergies(store, writer(r).confirm(later));
      expect((await read(store)).confirmed?.at, later);
    });

    test('ending a no-known-food-allergy record leaves a could-not-ask as '
        'it was', () async {
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          allergy('f', code: '429625007'),
          list('allergies-p1', reason: 'unavailable', why: 'unconscious'),
        ],
      );
      final r = await read(store);
      await saveAllergies(
        store,
        writer(r).enteredInError(later, r.oneKind.single, 'Wrong patient'),
      );
      final after = await read(store);
      expect(after.oneKind, isEmpty);
      expect(after.state, AllergyState.couldNotAsk);
      expect(after.couldNotAskWhy, 'unconscious');
      expect(
        await store.history(resourceType: 'List', id: 'allergies-p1'),
        hasLength(1),
      );
    });

    test('a list from elsewhere that says nil known reads as none known, '
        'confirmed by that list', () async {
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          list('elsewhere', reason: 'nilknown'),
        ],
      );
      final r = await read(store);
      expect(r.state, AllergyState.noneKnown);
      expect(r.confirmed?.at, DateTime.utc(2026, 12, 6, 8, 20));
      expect(
        r.confirmed?.by?.reference?.valueString,
        'Practitioner/pr-mensah',
      );
    });

    test('nil known on a list gives way to an allergy in force, and a list '
        'that names something is not nil known', () async {
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          allergy('a'),
          list('elsewhere', reason: 'nilknown'),
        ],
      );
      final r = await read(store);
      expect(r.state, AllergyState.listed);
      expect(r.confirmed, isNull);

      final other = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          allergy('old', clinical: 'resolved'),
          FhirList.fromJson({
            ...list('elsewhere', entries: ['old']).toJson(),
            'emptyReason': {
              'coding': [
                {'code': 'nilknown'},
              ],
            },
          }),
        ],
      );
      expect((await read(other)).state, AllergyState.notAsked);
    });

    test(
      'ending another record leaves nil known on the list as it was',
      () async {
        final store = await memoryStore(
          seed: [
            buildPatient(id: 'p1'),
            allergy('food', code: '429625007'),
            list('allergies-p1', reason: 'nilknown'),
          ],
        );
        final r = await read(store);
        await saveAllergies(
          store,
          writer(r).noLongerActive(later, r.oneKind.single, 'Eats everything'),
        );
        final after = await read(store);
        expect(after.state, AllergyState.noneKnown);
        expect(after.confirmed?.at, DateTime.utc(2026, 12, 6, 8, 20));
      },
    );

    test('the last allergy ended beside an old could-not-ask: nobody has '
        'asked, and the old reason goes', () async {
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          allergy('a'),
          list('allergies-p1', reason: 'unavailable', why: 'unconscious'),
        ],
      );
      final r = await read(store);
      await saveAllergies(
        store,
        writer(r).noLongerActive(later, r.active.single, 'Tolerated since'),
      );
      final after = await read(store);
      expect(after.state, AllergyState.notAsked);
      expect(
        (await held(store, 'List', 'allergies-p1'))['emptyReason'],
        {
          'coding': [
            {
              'system':
                  'http://terminology.hl7.org/CodeSystem/list-empty-reason',
              'code': 'notasked',
              'display': 'Not Asked',
            },
          ],
        },
      );
    });

    test('a change keeps a who-said-so the form cannot show', () async {
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          allergy('a').copyWith(
            asserter: Reference(display: FhirString('Mother')),
          ),
        ],
      );
      final r = await read(store);
      expect(whoSaidOf(r.active.single.asserter), isNull);
      await saveAllergies(
        store,
        writer(r).change(
          later,
          r.active.single,
          const AllergyEntry(substance: 'Penicillin', when: '2010'),
        ),
      );
      final a = await held(store, 'AllergyIntolerance', 'a');
      expect(a['asserter'], {'display': 'Mother'});
      expect(a['onsetDateTime'], '2010');
    });

    for (final (what, subject) in [
      ('for another patient', {'reference': 'Patient/p2'}),
      ('for nobody', null),
    ]) {
      test('the record under this app’s list id, $what: the next save '
          'writes the list over it', () async {
        final json = list('allergies-p1', entries: ['zz']).toJson()
          ..remove('subject');
        final store = await memoryStore(
          seed: [
            buildPatient(id: 'p1'),
            buildPatient(id: 'p2'),
            allergy('a'),
            FhirList.fromJson({...json, 'subject': ?subject}),
          ],
        );
        final r = await read(store);
        expect(r.list, isNull);
        expect(r.unread?.id?.valueString, 'allergies-p1');
        await saveAllergies(store, writer(r).confirm(later));
        final l = await held(store, 'List', 'allergies-p1');
        expect(l['subject'], {'reference': 'Patient/p1'});
        expect(entriesOf(l), ['AllergyIntolerance/a']);
        expect((await read(store)).confirmed?.at, later);
      });
    }

    test('a change keeps codes and words recorded with a space at the '
        'end, when the form says the same', () async {
      final spaced = AllergyIntolerance.fromJson({
        'resourceType': 'AllergyIntolerance',
        'id': 'a',
        'clinicalStatus': _status(_clinical, 'active'),
        'code': {
          'coding': [
            {'system': 'http://snomed.info/sct', 'code': '764146007'},
          ],
          'text': 'Penicillin ',
        },
        'patient': {'reference': 'Patient/p1'},
        'onsetString': '2010 ',
      });
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          spaced,
        ],
      );
      final before = await held(store, 'AllergyIntolerance', 'a');
      final r = await read(store);
      final save = writer(r).change(
        later,
        r.active.single,
        const AllergyEntry(substance: 'Penicillin', when: '2010'),
      );
      await saveAllergies(store, save);
      final after = await held(store, 'AllergyIntolerance', 'a');
      expect(after['code'], before['code']);
      expect(after['onsetString'], '2010 ');
      expect(after.containsKey('onsetDateTime'), isFalse);
      // Not confirmed in the form, none recorded: none is written.
      expect(after.containsKey('verificationStatus'), isFalse);
    });

    test('a retired list, or a snapshot, from elsewhere is not the '
        'allergy list, however new', () {
      final r = AllergyRecord.of('p1', const [], [
        list('old', date: '2026-12-01T00:00:00+00:00', reason: 'notasked'),
        FhirList.fromJson({
          ...list(
            'retired',
            date: '2026-12-07T00:00:00+00:00',
            reason: 'unavailable',
          ).toJson(),
          'status': 'retired',
        }),
        FhirList.fromJson({
          ...list(
            'snapshot',
            date: '2026-12-07T00:00:00+00:00',
            reason: 'unavailable',
          ).toJson(),
          'mode': 'snapshot',
        }),
      ]);
      expect(r.list?.id?.valueString, 'old');
      expect(r.state, AllergyState.notAsked);
    });

    test('a change keeps who said so, when, and how sure as recorded '
        'while the form says the same', () async {
      final rich = AllergyIntolerance.fromJson({
        'resourceType': 'AllergyIntolerance',
        'id': 'a',
        'clinicalStatus': _status(_clinical, 'active'),
        'verificationStatus': {
          ..._status(_verification, 'confirmed'),
          'text': 'Confirmed by challenge',
        },
        'code': {'text': 'Cashew nuts'},
        'patient': {'reference': 'Patient/p1'},
        'onsetDateTime': '2012-06-12T10:30:00+11:00',
        'asserter': {
          'reference': 'Practitioner/example',
          'display': 'Dr. Example',
        },
      });
      expect(whoSaidOf(rich.asserter), WhoSaid.healthWorker);
      expect(allergyWhen(rich), '2012-06-12T10:30:00+11:00');
      final store = await memoryStore(
        seed: [
          buildPatient(id: 'p1'),
          rich,
        ],
      );
      final before = await held(store, 'AllergyIntolerance', 'a');
      final r = await read(store);
      await saveAllergies(
        store,
        writer(r).change(
          later,
          r.active.single,
          AllergyEntry(
            substance: 'Cashew nuts',
            reactions: const [(text: 'Hives', snomed: null)],
            when: allergyWhen(rich),
            who: whoSaidOf(rich.asserter),
            whoWords: 'Health worker',
            confirmed: true,
          ),
        ),
      );
      expect(await held(store, 'AllergyIntolerance', 'a'), {
        ...before,
        'reaction': [
          {
            'manifestation': [
              {'text': 'Hives'},
            ],
          },
        ],
      });
    });

    test('who said so is read from the record: the patient, a related '
        'person, a practitioner or their role', () {
      Reference ref(Map<String, dynamic> json) => Reference.fromJson(json);
      expect(whoSaidOf(null), isNull);
      expect(whoSaidOf(ref({'reference': 'Patient/p1'})), WhoSaid.patient);
      expect(
        whoSaidOf(ref({'reference': 'http://x/fhir/RelatedPerson/r'})),
        WhoSaid.family,
      );
      expect(
        whoSaidOf(ref({'type': 'RelatedPerson', 'display': 'Mother'})),
        WhoSaid.family,
      );
      expect(
        whoSaidOf(ref({'reference': 'PractitionerRole/x'})),
        WhoSaid.healthWorker,
      );
      expect(
        whoSaidOf(ref({'type': 'Practitioner', 'display': 'Nurse'})),
        WhoSaid.healthWorker,
      );
      expect(whoSaidOf(ref({'display': 'someone'})), isNull);
    });

    test('an onset the form cannot show (an age, a period, a range) '
        'stops a change, as several reactions do', () {
      final aged = AllergyIntolerance.fromJson({
        'resourceType': 'AllergyIntolerance',
        'id': 'a',
        'code': {'text': 'Egg'},
        'patient': {'reference': 'Patient/p1'},
        'onsetAge': {
          'value': 6,
          'unit': 'a',
          'system': 'http://unitsofmeasure.org',
          'code': 'a',
        },
      });
      expect(canChangeAllergy(aged), isFalse);
      expect(allergyWhen(aged), isNull);
      expect(
        () => writer(
          AllergyRecord.of('p1', [aged], const []),
        ).change(at, aged, const AllergyEntry(substance: 'Egg')),
        throwsA(
          isA<AllergyRefused>().having(
            (e) => e.why,
            'why',
            AllergyRefusal.cannotShow,
          ),
        ),
      );
      expect(allergyWhen(allergy('x')), isNull);
    });

    test('a severity that is not mild, moderate or severe is an error, '
        'never stored', () {
      for (final severity in ['Severe', 'grave', '']) {
        expect(
          () => writer(AllergyRecord.of('p1', const [], const [])).add(
            at,
            AllergyEntry(
              substance: 'Egg',
              reactions: const [(text: 'Rash', snomed: null)],
              severity: severity,
            ),
          ),
          throwsArgumentError,
          reason: severity,
        );
      }
    });

    test('in force is read from every coding of a status, here and for '
        'the banner', () {
      final a = allergy('a').copyWith(
        clinicalStatus: CodeableConcept.fromJson(
          two(_clinical, ['active-ish', 'inactive']),
        ),
      );
      expect(allergyInForce(a), isFalse);
      expect(AllergyRecord.of('p1', [a], const []).active, isEmpty);
      final e = allergy('e').copyWith(
        verificationStatus: CodeableConcept.fromJson(
          two(_verification, ['x', 'entered-in-error']),
        ),
      );
      expect(allergyInForce(e), isFalse);
    });

    test('records with no substance: one is made active again beside '
        'another, since no name is no clash', () {
      AllergyIntolerance bare(String id, {String? clinical}) =>
          AllergyIntolerance.fromJson({
            'resourceType': 'AllergyIntolerance',
            'id': id,
            'clinicalStatus': ?(clinical == null
                ? null
                : _status(_clinical, clinical)),
            'patient': {'reference': 'Patient/p1'},
          });
      final gone = bare('i', clinical: 'inactive');
      final r = AllergyRecord.of('p1', [bare('a'), gone], const []);
      expect(
        writer(r).activeAgain(at, gone, note: 'Made active again').update,
        isNotEmpty,
      );
    });
  });

  test(
    'the provider follows the store: a save shows without asking again',
    () async {
      final store = await memoryStore(seed: [buildPatient(id: 'p1')]);
      final c = createContainer(
        overrides: [fhirStoreProvider.overrideWithValue(store)],
      );
      final seen = <AllergyState>[];
      c.listen(allergyRecordProvider('p1'), (_, next) {
        final value = next.value;
        if (value != null) seen.add(value.state);
      }, fireImmediately: true);
      final first = await c.read(allergyRecordProvider('p1').future);
      expect(first.state, AllergyState.notAsked);
      await saveAllergies(
        store,
        writer(first).add(at, const AllergyEntry(substance: 'Egg')),
      );
      await eventually(() => seen.contains(AllergyState.listed));
      final now = c.read(allergyRecordProvider('p1')).value!;
      expect(now.active.map(allergySubstance), ['Egg']);
      expect(now.list?.id?.valueString, 'allergies-p1');
    },
  );
}
