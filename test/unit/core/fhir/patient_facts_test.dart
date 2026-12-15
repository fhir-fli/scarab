import 'dart:convert';
import 'dart:io';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/patient_facts.dart';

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

    test('an estimate keeps the unit it was recorded in', () {
      PatientFacts est(Map<String, dynamic> age) => PatientFacts.of(
        Patient.fromJson({
          'resourceType': 'Patient',
          'id': 'x',
          'extension': [
            {'url': estimatedAgeUrl, 'valueAge': age},
          ],
        }),
      );
      expect(
        est({'value': 3, 'code': 'wk', 'system': 'http://unitsofmeasure.org'})
            .ageOn(today)
            .toString(),
        'about 3 weeks',
      );
      expect(
        est({'value': 10, 'code': 'd'}).ageOn(today).toString(),
        'about 10 days',
      );
      expect(
        est({'value': 5, 'unit': 'months'}).ageOn(today).toString(),
        'about 5 months',
      );
      // A unit not known here is said as recorded, never as years.
      expect(
        est({'value': 6, 'unit': 'moons'}).ageOn(today).toString(),
        'about 6 moons',
      );
      // Three weeks old: born this year, give or take five, never 2020
      // (which three years, with the slack, would reach).
      final baby = est({'value': 3, 'code': 'wk'});
      expect(baby.match('2026', today), isNotNull);
      expect(baby.match('2020', today), isNull);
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
