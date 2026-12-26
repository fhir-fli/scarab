import 'dart:convert';
import 'dart:io';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/patient_facts.dart';

import '../../../helpers/helpers.dart';

/// The ten fake patients of patients-v15, as tool/demo_patients.py writes
/// them, read the way the Patients screen reads them.
List<PatientFacts> demoFacts() {
  final bundle = Bundle.fromJson(
    jsonDecode(File('assets/demo_patients.json').readAsStringSync())
        as Map<String, dynamic>,
  );
  final rs = [for (final e in bundle.entry!) e.resource!];
  final carers = rs.whereType<RelatedPerson>();
  return [
    for (final p in rs.whereType<Patient>())
      PatientFacts.of(
        p,
        caregivers: carers.where(
          (c) => c.patient.reference?.valueString == 'Patient/${p.id}',
        ),
      ),
  ];
}

void main() {
  // The prototype's TODAY, so its ages are the ones expected.
  final today = DateTime(2026, 11, 22);
  final all = demoFacts();
  PatientFacts who(String name) => all.singleWhere((p) => p.name == name);
  List<String> found(String q) => [
    for (final h in searchPatients(all, q, today)) h.patient.name!,
  ];

  group('PatientFacts.of', () {
    test('reads every fact the screen shows', () {
      final marie = who('Marie Jean-Baptiste');
      expect(marie.aka, ['Manou']);
      expect(marie.birthDate?.valueString, '1984-03-12');
      expect(marie.sex, 'female');
      expect(marie.lives, 'Delmas 33');
      expect(marie.phone, '3712 4410');
      expect(marie.number, '00-731-9689-8');
      expect(marie.temporary, isFalse);

      expect(who('Jeanne Pierre').caregivers, ['Jean Pierre']);
      expect(who('Wisline Pierre').twin, isTrue);
      expect(who('Jeanne Pierre').twin, isTrue);
      expect(who('Esther Louis').twin, isFalse);
      expect(who('Heron').temporary, isTrue);
      expect(who('Heron').lives, isNull);
      expect(who('Heron').phone, isNull);
    });

    test('ages: years, months under two, estimates as recorded', () {
      expect(who('Marie Jean-Baptiste').ageOn(today).toString(), '42 years');
      expect(who('Jeanne Pierre').ageOn(today).toString(), '7 years');
      expect(who('Samuel Joseph').ageOn(today).toString(), '21 months');
      expect(
        who('Mari Jean Baptiste').ageOn(today).toString(),
        'about 62 years',
      );
      // The day before a birthday is still the year before.
      expect(
        who('Esther Louis').ageOn(DateTime(2027, 1, 29)).toString(),
        '69 years',
      );
      expect(
        who('Esther Louis').ageOn(DateTime(2027, 1, 30)).toString(),
        '70 years',
      );
    });

    PatientFacts est(String born, {bool flag = true}) => PatientFacts.of(
      Patient.fromJson({
        'resourceType': 'Patient',
        'id': 'x',
        'birthDate': born,
        'extension': [
          {'url': birthDateEstimatedUrl, 'valueBoolean': flag},
        ],
      }),
    );

    test('an estimated birth year is shown as about, and grows older', () {
      final p = est('1996');
      expect(p.birthDateEstimated, isTrue);
      expect(p.ageOn(today).toString(), 'about 30 years');
      expect(p.ageOn(DateTime(2031, 6)).toString(), 'about 35 years');
    });

    test('an estimate in months stays in months until two years', () {
      final p = est('2026-07');
      expect(p.ageOn(today).toString(), 'about 4 months');
      expect(p.ageOn(DateTime(2028, 6, 30)).toString(), 'about 23 months');
      expect(p.ageOn(DateTime(2028, 7)).toString(), 'about 2 years');
    });

    test('a partial birth date not marked as a guess shows no age', () {
      expect(est('1996', flag: false).ageOn(today), isNull);
      expect(est('1996', flag: false).birthDateEstimated, isFalse);
    });

    test('the flag with no birth date is no estimate', () {
      final p = PatientFacts.of(
        Patient.fromJson({
          'resourceType': 'Patient',
          'id': 'x',
          'extension': [
            {'url': birthDateEstimatedUrl, 'valueBoolean': true},
          ],
        }),
      );
      expect(p.birthDateEstimated, isFalse);
      expect(p.ageOn(today), isNull);
    });

    test('an estimate written on any day gives back the same age that day, '
        'one more a year (or month) on', () {
      for (
        var d = DateTime(2026);
        d.year < 2028;
        d = d.add(
          const Duration(days: 1),
        )
      ) {
        for (final n in [1, 2, 5, 6, 17, 30, 99]) {
          final b = estimatedBirthDate(n, AgeUnit.years, d);
          // To the month up to 5 years, to the year above.
          expect(b.valueString, hasLength(n > 5 ? 4 : 7), reason: '$n');
          final p = est(b.valueString!);
          expect(
            p.ageOn(d).toString(),
            n == 1 ? 'about 12 months' : 'about $n years',
            reason: '$d $b',
          );
          final later = DateTime(d.year + 1, d.month, d.day);
          if (later.month == d.month) {
            expect(p.ageOn(later)!.count, n + 1, reason: '$d $b');
          }
        }
        for (final n in [1, 4, 11, 23]) {
          final b = estimatedBirthDate(n, AgeUnit.months, d);
          expect(b.valueString, hasLength(7));
          final p = est(b.valueString!);
          expect(p.ageOn(d).toString(), 'about $n months', reason: '$d $b');
        }
        // From two years, months show as whole years, as a known birth
        // date does.
        final b30 = estimatedBirthDate(30, AgeUnit.months, d);
        expect(est(b30.valueString!).ageOn(d).toString(), 'about 2 years');
      }
    });

    test('a child estimated on 31 December is no older on 1 January', () {
      final b = estimatedBirthDate(4, AgeUnit.years, DateTime(2026, 12, 31));
      expect(b.valueString, '2022-12');
      expect(
        est(b.valueString!).ageOn(DateTime(2027)).toString(),
        'about 4 years',
      );
      // Above 5 the year alone is written, and 1 January adds one, as
      // OpenMRS's year precision does.
      final o = estimatedBirthDate(30, AgeUnit.years, DateTime(2026, 12, 31));
      expect(o.valueString, '1996');
      expect(
        est(o.valueString!).ageOn(DateTime(2027)).toString(),
        'about 31 years',
      );
    });

    test('an estimated baby is found by the year, give or take five', () {
      final baby = est('2026-10');
      expect(baby.match('2026', today), isNotNull);
      expect(baby.match('2020', today), isNull);
      expect(baby.match('2021', today)!.estimated, isTrue);
    });

    test('a nickname listed first is not taken for the name', () {
      final p = PatientFacts.of(
        Patient.fromJson({
          'resourceType': 'Patient',
          'id': 'x',
          'name': [
            {'use': 'nickname', 'text': 'Ti Boy'},
            {
              'use': 'temp',
              'family': 'Unknown',
              'given': ['Boy A'],
            },
          ],
        }),
      );
      expect(p.name, 'Boy A Unknown');
      expect(p.temporary, isTrue);
      expect(p.aka, ['Ti Boy']);
    });

    test('no date and no estimate: no age', () {
      final p = PatientFacts.of(Patient(id: FhirString('x')));
      expect(p.ageOn(today), isNull);
      expect(p.name, isNull);
    });
  });

  group('search (patients-v15 checks)', () {
    test('an empty search finds everyone, in name order', () {
      expect(found(''), hasLength(10));
      expect(found('').first, 'Esther Louis');
    });

    test('by the start of a name, without accents, by sound', () {
      expect(found('nadege'), ['Nadège Augustin']);
      expect(found('Jean'), containsAll(['Jean Pierre', 'Jeanne Pierre']));
      // "Mari" and "Marie" sound alike: both found.
      expect(
        found('Marie'),
        containsAll(['Marie Jean-Baptiste', 'Mari Jean Baptiste']),
      );
    });

    test('by also known as, caregiver and where they live', () {
      expect(found('Manou'), ['Marie Jean-Baptiste']);
      expect(found('Ronnie'), ['Ronald Charles']);
      expect(found('Rose-Marie'), ['Samuel Joseph']);
      expect(found('Cité Soleil'), ['Nadège Augustin']);
    });

    test('every word must match', () {
      expect(found('Pierre Wisline'), ['Wisline Pierre']);
      expect(found('Pierre Carrefour'), isEmpty);
    });

    test('by number, with or without dashes, from three characters', () {
      expect(found('00-731-9689'), ['Marie Jean-Baptiste']);
      expect(found('00 731 9689 8'), ['Marie Jean-Baptiste']);
      expect(found('0073196898'), ['Marie Jean-Baptiste']);
      expect(found('979-6614'), ['Samuel Joseph']);
    });

    test('by number typed with spaces, ending in a letter', () {
      // Wisline's check character is a letter, B; 24 of the 34 issued
      // check characters are letters.
      expect(found('00 773 5052 B'), ['Wisline Pierre']);
      expect(found('773 5052 b'), ['Wisline Pierre']);
      expect(found('7735052-B'), ['Wisline Pierre']);
      // A lone letter after a short number is still its own word.
      expect(queryWords('482 B'), ['482', 'B']);
    });

    test('a number said without its phone code lists every match', () {
      // OpenEvidence 2026-12-14: staff may drop the code; search must
      // list every match, never pick one.
      Patient withNumber(String n, String given) => Patient(
        identifier: [
          Identifier(system: FhirUri(mrnSystem), value: FhirString(n)),
        ],
        name: [
          HumanName(use: NameUse.official, given: [FhirString(given)]),
        ],
      );
      final two = [
        PatientFacts.of(withNumber('00-482-7153-P', 'Ana')),
        PatientFacts.of(withNumber('07-482-7153-9', 'Rose')),
      ];
      List<String> hits(String q) => [
        for (final p in two)
          if (p.match(q, today) != null) p.name!,
      ];
      expect(hits('4827153'), ['Ana', 'Rose']);
      expect(hits('482-7153'), ['Ana', 'Rose']);
      expect(hits('07-482-7153'), ['Rose']);
    });

    test('by phone, typed with spaces, from three digits', () {
      expect(found('3712 4410'), ['Marie Jean-Baptiste']);
      expect(found('4890 1123'), hasLength(3));
      expect(found('4410'), ['Marie Jean-Baptiste']);
      expect(found('37'), isEmpty);
    });

    test('by birth year; an estimate matches five years either side', () {
      expect(found('1984'), ['Marie Jean-Baptiste']);
      // Mari Jean Baptiste is about 62: born about 1964.
      final hits = searchPatients(all, '1960', today);
      expect([for (final h in hits) h.patient.name], ['Mari Jean Baptiste']);
      expect(hits.single.estimated, isTrue);
      expect(found('1958'), isEmpty);
    });

    test('nothing matches a word that is about no one', () {
      expect(found('zzz'), isEmpty);
    });
  });

  group('the list made from stored text (buildPatientList)', () {
    String text(Resource r, String version) => r
        .copyWith(
          meta: FhirMeta(
            versionId: version.toFhirId,
            lastUpdated: FhirInstant.fromDateTime(DateTime.utc(2026, 12, 25)),
          ),
        )
        .toJsonString();

    test('a patient read twice is listed once, at the newer version, '
        'whichever comes first', () {
      final old = text(buildPatient(id: 'p1', family: 'Okello'), '1');
      final now = text(buildPatient(id: 'p1', family: 'Okello-Opio'), '2');
      final other = text(buildPatient(id: 'p2', family: 'Akello'), '1');
      for (final order in [
        [old, other, now],
        [now, other, old],
      ]) {
        final list = buildPatientList((patients: order, carers: const []));
        expect([for (final f in list.facts) f.id]..sort(), ['p1', 'p2']);
        expect(
          list.facts.singleWhere((f) => f.id == 'p1').name,
          contains('Okello-Opio'),
        );
        expect(list.patientLines, hasLength(2));
        expect(list.patientLines, contains(startsWith('Patient/p1/2/')));
      }
    });

    test('a caregiver read twice is shown once, at the newer version', () {
      RelatedPerson carer(String family) => RelatedPerson(
        id: 'c1'.toFhirString,
        patient: Reference(reference: 'Patient/p1'.toFhirString),
        name: [HumanName(family: family.toFhirString)],
      );
      final list = buildPatientList((
        patients: [text(buildPatient(id: 'p1'), '1')],
        carers: [text(carer('Lakwo'), '1'), text(carer('Lakwo-Oryema'), '2')],
      ));
      expect(list.facts.single.caregivers, [contains('Lakwo-Oryema')]);
      expect(list.carerLines, hasLength(1));
    });
  });

  group('similar names', () {
    test('the prototype pairs', () {
      expect(similarNames('Marie Jean-Baptiste', 'Mari Jean Baptiste'), isTrue);
      expect(similarNames('Jean Pierre', 'Jeanne Pierre'), isTrue);
      expect(similarNames('Jean Pierre', 'Wisline Pierre'), isFalse);
    });

    test('among the hits only', () {
      final sim = similarAmong(all);
      expect(sim[who('Marie Jean-Baptiste').id], ['Mari Jean Baptiste']);
      expect(sim[who('Esther Louis').id], isNull);
      final alone = similarAmong([who('Marie Jean-Baptiste')]);
      expect(alone, isEmpty);
    });

    // similarAmong groups by sound instead of comparing every pair; it
    // must give what comparing every pair with similarNames gives.
    test('the same as comparing every pair, on 2,000 made-up names', () {
      Map<String, List<String>> everyPair(List<PatientFacts> hits) {
        final out = <String, List<String>>{};
        for (final a in hits) {
          for (final b in hits) {
            if (identical(a, b) || a.name == null || b.name == null) continue;
            if (similarNames(a.name!, b.name!)) {
              (out[a.id] ??= []).add(b.name!);
            }
          }
        }
        return out;
      }

      // Words that differ only in vowels, h, y, accents, case, doubled
      // letters and punctuation, so many names collide; some empty and
      // missing names, and a shared id.
      const words = [
        'Jean',
        'Jeanne',
        'JEAN',
        'Jan',
        'Jon',
        'Pierre',
        'Pier',
        'Piere',
        'Marie',
        'Mari',
        'Mary',
        'Nadège',
        'Nadege',
        'Baptiste',
        'Batiste',
        'Louis',
        'Lewis',
        'Wisline',
        'Esther',
        'Ester',
        'Hyacinthe',
        'Iacinte',
        'Jean-Baptiste',
        "O'Neil",
        'Oneil',
        'Anne',
        'Ann',
        'Ana',
        '',
        '-',
      ];
      var seed = 7;
      int next(int n) => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) % n;
      final hits = [
        for (var i = 0; i < 2000; i++)
          PatientFacts(
            id: 'p${i % 1990}',
            name: next(40) == 0
                ? null
                : [for (var k = 0; k <= next(3); k++) words[next(words.length)]]
                      .join(' '),
          ),
      ];
      final want = everyPair(hits);
      expect(want.length, greaterThan(500), reason: 'names must collide');
      expect(similarAmong(hits), want);
    });
  });

  test('fold: case, accents, punctuation, doubled letters', () {
    expect(fold('  Nadège  JEAN-Baptiste '), 'nadege jean baptiste');
    expect(fold('Jeanne'), 'jeane');
    // Letters beyond Latin-1, and marks typed separately.
    expect(fold('Ştefan Ayşe Dvořák Nguyễn'), 'stefan ayse dvorak nguyen');
    expect(fold('Rene\u0301'), 'rene');
    // Digits are never merged: 11 is not 1.
    expect(fold('Ward 11'), 'ward 11');
    // Every script is kept, and Arabic-keyboard digits read as digits.
    expect(fold('محمد'), 'محمد');
    expect(fold('٣٧١٢'), '3712');
  });

  test('Arabic: a name in Arabic is found, not everyone', () {
    final ali = PatientFacts.of(
      Patient.fromJson({
        'resourceType': 'Patient',
        'id': 'ali',
        'name': [
          {
            'use': 'official',
            'family': 'حسن',
            'given': ['علي'],
          },
        ],
      }),
    );
    final pool = [...all, ali];
    expect(
      [for (final h in searchPatients(pool, 'علي', today)) h.patient.id],
      [
        'ali',
      ],
    );
    expect(searchPatients(pool, 'محمد', today), isEmpty);
    // A phone typed on an Arabic keyboard.
    expect(
      [for (final h in searchPatients(pool, '٤٤١٠', today)) h.patient.name],
      contains('Marie Jean-Baptiste'),
    );
  });
}
