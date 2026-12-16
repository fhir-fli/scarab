import 'dart:math';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/patient_facts.dart';
import 'package:scarab/core/fhir/registration.dart';

void main() {
  final today = DateTime(2026, 11, 22);
  final now = DateTime(2026, 11, 22, 9, 30);

  group('record numbers', () {
    test('the check character agrees with the prototype', () {
      // patients-v15 BASE: M3-A1-0007-X, M3-A1-0012 ..., written by its
      // own checkChar; dashes skipped.
      expect(checkCharacter('M3-A1-0007'), 'X');
      expect(checkCharacter('M3A10007'), 'X');
    });

    test('the check character agrees with a published MOD 37-2', () {
      // python-stdnum 2.2, stdnum/iso7064/mod_37_2.py docstring:
      // calc_check_digit('G123489654321') == 'Y'.
      expect(checkCharacter('G123489654321'), 'Y');
    });

    test('catches every single mistyped digit', () {
      const n = '4827153';
      final c = checkCharacter(n);
      for (var i = 0; i < n.length; i++) {
        for (var d = 0; d <= 9; d++) {
          final typo = n.replaceRange(i, i + 1, '$d');
          if (typo == n) continue;
          expect(checkCharacter(typo), isNot(c), reason: typo);
        }
      }
    });

    test('catches swapped neighbours', () {
      const n = '4827153';
      final c = checkCharacter(n);
      for (var i = 0; i + 1 < n.length; i++) {
        if (n[i] == n[i + 1]) continue;
        final swapped =
            n.substring(0, i) + n[i + 1] + n[i] + n.substring(i + 2);
        expect(checkCharacter(swapped), isNot(c), reason: swapped);
      }
    });

    test('phone code, seven random digits in groups, a check character '
        'over all nine; never one taken', () {
      final random = Random(1);
      final taken = <String>{};
      for (var i = 0; i < 200; i++) {
        final n = newRecordNumber(random, taken, phoneCode: '07');
        expect(n, matches(RegExp(r'^07-\d{3}-\d{4}-[0-9A-Z*]$')));
        expect(n.substring(12), checkCharacter(n.substring(0, 11)));
        expect(taken.add(n), isTrue);
      }
    });

    test('never a check character of O, I or *', () {
      final random = Random(4);
      final seen = <String>{};
      for (var i = 0; i < 2000; i++) {
        seen.add(newRecordNumber(random, {}).substring(12));
      }
      expect(seen.intersection({'O', 'I', '*'}), isEmpty);
      // Every other character still occurs: 37 less the three.
      expect(seen, hasLength(34));
    });

    test('a phone not yet joined uses 00', () {
      expect(newRecordNumber(Random(1), {}), startsWith('00-'));
    });

    test('the check character covers the phone code', () {
      // The same seven digits from two phones: a misheard code is caught.
      final a = newRecordNumber(Random(3), {}, phoneCode: '07');
      final b = newRecordNumber(Random(3), {}, phoneCode: '01');
      expect(a.substring(3, 11), b.substring(3, 11));
      expect(a.substring(12), isNot(b.substring(12)));
    });

    test('a phone code is two digits', () {
      for (final code in ['7', '007', 'AB', '']) {
        expect(
          () => newRecordNumber(Random(1), {}, phoneCode: code),
          throwsArgumentError,
          reason: code,
        );
      }
    });

    test('not a count: numbers made one after another are spread out', () {
      final random = Random(2);
      final taken = <String>{};
      final made = [
        for (var i = 0; i < 50; i++)
          int.parse(
            (newRecordNumber(
              random,
              taken,
            )..also(taken.add)).substring(3, 11).replaceAll('-', ''),
          ),
      ];
      for (var i = 1; i < made.length; i++) {
        expect((made[i] - made[i - 1]).abs(), greaterThan(9), reason: '$i');
      }
    });

    test('a temporary name stays given after the real name is known', () {
      final named = Patient(
        identifier: [
          Identifier(
            system: FhirUri(aliasSystem),
            value: FhirString('Kilo Lima'),
          ),
        ],
        name: [
          HumanName(use: NameUse.official, given: [FhirString('Ana')]),
        ],
      );
      final waiting = Patient(
        name: [HumanName(use: NameUse.temp, text: FhirString('Echo Fox'))],
      );
      expect(
        temporaryNamesGiven([PatientFacts.of(named), PatientFacts.of(waiting)]),
        {'Kilo Lima', 'Echo Fox'},
      );
    });

    test('a taken number is never made again', () {
      // The number Random(5) would make first, taken: the next is another.
      final first = newRecordNumber(Random(5), {});
      expect(newRecordNumber(Random(5), {first}), isNot(first));
    });
  });

  group('temporary names', () {
    test('two different spelling-alphabet words, never one used', () {
      final random = Random(4);
      final used = <String>{};
      for (var i = 0; i < 650; i++) {
        final name = newTemporaryName(random, used);
        final words = name.split(' ');
        expect(words, hasLength(2));
        expect(phoneticWords, containsAll(words));
        expect(words.first, isNot(words.last));
        expect(used.add(name), isTrue);
      }
      // 26 words, 26 × 25 ordered pairs: all used now, so three words,
      // still never one used.
      final third = newTemporaryName(random, used);
      expect(third.split(' '), hasLength(3));
      expect(third.split(' ').toSet(), hasLength(3));
      expect(used, isNot(contains(third)));
    });
  });

  group('the form', () {
    test('a search fills the name, without digits, with capitals', () {
      final f = RegisterForm.fromSearch('  rose  dorvil 3712 ');
      expect(f.given, 'Rose');
      expect(f.family, 'Dorvil');
      expect(RegisterForm.fromSearch('4410').given, '');
    });

    test('errors in the order of the form, as patients-v15', () {
      expect(validate(RegisterForm(), today), [
        RegisterError.name,
        RegisterError.birthDateMissing,
        RegisterError.sex,
      ]);
      expect(
        validate(
          RegisterForm(
            temporaryName: 'Foxtrot Whiskey',
            day: '30',
            month: '2',
            year: '2001',
            sex: SexAnswer.unknown,
          ),
          today,
        ),
        [RegisterError.birthDateWrong],
      );
      // Older than anyone has lived is a typing error, and year 0000 is
      // not a FHIR date.
      for (final year in ['1026', '0000']) {
        expect(
          validate(
            RegisterForm(
              given: 'Ann',
              day: '1',
              month: '1',
              year: year,
              sex: SexAnswer.female,
            ),
            today,
          ),
          [RegisterError.birthDateWrong],
          reason: year,
        );
      }
      expect(
        validate(
          RegisterForm(
            given: 'Ann',
            birthDateUnknown: true,
            age: '131',
            sex: SexAnswer.female,
          ),
          today,
        ),
        [RegisterError.age],
      );
      // Tomorrow is not a date of birth.
      expect(
        validate(
          RegisterForm(
            given: 'Ann',
            day: '23',
            month: '11',
            year: '2026',
            sex: SexAnswer.female,
          ),
          today,
        ),
        [RegisterError.birthDateWrong],
      );
      expect(
        validate(
          RegisterForm(given: 'Ann', birthDateUnknown: true, age: '0'),
          today,
        ),
        [RegisterError.age, RegisterError.sex],
      );
      expect(
        validate(
          RegisterForm(
            given: 'Ann',
            birthDateUnknown: true,
            age: '40',
            sex: SexAnswer.female,
          ),
          today,
        ),
        isEmpty,
      );
    });

    test('children: caregiver and twins; pregnancy from 10, female', () {
      RegisterForm aged(int years, SexAnswer sex) => RegisterForm(
        given: 'A',
        birthDateUnknown: true,
        age: '$years',
        sex: sex,
      );
      expect(aged(17, SexAnswer.male).isChild(today), isTrue);
      expect(aged(18, SexAnswer.male).isChild(today), isFalse);
      expect(aged(9, SexAnswer.female).asksPregnancy(today), isFalse);
      expect(aged(10, SexAnswer.female).asksPregnancy(today), isTrue);
      expect(aged(30, SexAnswer.male).asksPregnancy(today), isFalse);
      expect(
        (aged(30, SexAnswer.male)..askPregnancyAnyway = true).asksPregnancy(
          today,
        ),
        isTrue,
      );
      // Age not known yet: asked.
      expect(
        RegisterForm(sex: SexAnswer.female).asksPregnancy(today),
        isTrue,
      );
      // Eleven months is a child, in months.
      final baby = RegisterForm(
        birthDateUnknown: true,
        age: '11',
        ageUnit: AgeUnit.months,
      );
      expect(baby.years(today), closeTo(11 / 12, 0.01));
    });
  });

  group('the records', () {
    test('a named adult with a date of birth', () {
      final r = recordsOf(
        RegisterForm(
          given: 'Rose',
          family: 'Dorvil',
          aka: 'Ti Rose',
          day: '4',
          month: '5',
          year: '1990',
          sex: SexAnswer.female,
          pregnant: PregnancyAnswer.yes,
          lives: ' Petion-Ville ',
          phone: '3712 0000',
          caregiver: 'Nobody',
          multipleBirth: MultipleBirth.twin,
        ),
        number: '4827153-K',
        today: today,
        now: now,
        recordsPregnancy: true,
      );
      final p = r.patient.toJson();
      expect(p['name'], [
        {
          'use': 'official',
          'family': 'Dorvil',
          'given': ['Rose'],
        },
        {'use': 'nickname', 'text': 'Ti Rose'},
      ]);
      expect(p['identifier'], [
        {'system': mrnSystem, 'value': '4827153-K'},
      ]);
      expect(p['birthDate'], '1990-05-04');
      expect(p['gender'], 'female');
      expect(p['address'], [
        {'text': 'Petion-Ville'},
      ]);
      expect(p['telecom'], [
        {'system': 'phone', 'value': '3712 0000'},
      ]);
      expect(p.containsKey('extension'), isFalse);
      // Caregiver and twin are asked only of children.
      expect(p.containsKey('multipleBirthBoolean'), isFalse);
      expect(r.caregiver, isNull);
      final o = r.pregnancy!('p1').toJson();
      expect(o['code'], {
        'coding': [
          {
            'system': 'http://loinc.org',
            'code': '82810-3',
            'display': 'Pregnancy status',
          },
        ],
      });
      expect((o['valueCodeableConcept'] as Map)['coding'], [
        {
          'system': 'http://snomed.info/sct',
          'code': '77386006',
          'display': 'Pregnant',
        },
      ]);
      expect(o['subject'], {'reference': 'Patient/p1'});
      expect(o['status'], 'final');
      expect(o['effectiveDateTime'], isNotNull);
    });

    test('a form half filled still makes a record to show (the age '
        'line before Sex is answered)', () {
      final r = recordsOf(
        RegisterForm(given: 'A', birthDateUnknown: true, age: '30'),
        number: '',
        today: today,
        now: now,
        recordsPregnancy: false,
      );
      expect(r.patient.gender, isNull);
      expect(r.patient.birthDate?.valueString, '1996');
      expect(
        PatientFacts.of(r.patient).ageOn(today).toString(),
        'about 30 years',
      );
      // It grows older.
      expect(
        PatientFacts.of(r.patient).ageOn(DateTime(2031, 11, 22)).toString(),
        'about 35 years',
      );
    });

    test('pregnancy is not recorded for someone not a clinician', () {
      final r = recordsOf(
        RegisterForm(
          given: 'Rose',
          birthDateUnknown: true,
          age: '30',
          sex: SexAnswer.female,
          pregnant: PregnancyAnswer.notKnown,
        ),
        number: '4827153-K',
        today: today,
        now: now,
        recordsPregnancy: false,
      );
      expect(r.pregnancy, isNull);
    });

    test('an unknown child: temporary name, estimate, caregiver, twin', () {
      final r = recordsOf(
        RegisterForm(
          temporaryName: 'Foxtrot Whiskey',
          given: 'ignored',
          birthDateUnknown: true,
          age: '8',
          ageUnit: AgeUnit.months,
          sex: SexAnswer.unknown,
          caregiver: ' Jean Pierre ',
          multipleBirth: MultipleBirth.tripletOrMore,
        ),
        number: '4827153-K',
        today: today,
        now: now,
        recordsPregnancy: true,
      );
      final p = r.patient.toJson();
      expect(p['name'], [
        {'use': 'temp', 'text': 'Foxtrot Whiskey'},
      ]);
      expect(p['identifier'], [
        {'system': mrnSystem, 'value': '4827153-K'},
        {'system': aliasSystem, 'value': 'Foxtrot Whiskey'},
      ]);
      expect(p['gender'], 'unknown');
      expect(p['multipleBirthBoolean'], isTrue);
      // Eight months before 2026-11-22: March 2026, marked as a guess.
      expect(p['birthDate'], '2026-03');
      expect(p['extension'], [
        {'url': birthDateEstimatedUrl, 'valueBoolean': true},
      ]);
      final facts = PatientFacts.of(r.patient);
      expect(facts.name, 'Foxtrot Whiskey');
      expect(facts.temporary, isTrue);
      expect(facts.ageOn(today).toString(), 'about 8 months');
      final c = r.caregiver!('p9').toJson();
      expect(c['patient'], {'reference': 'Patient/p9'});
      expect(c['name'], [
        {'text': 'Jean Pierre'},
      ]);
      // Not asked of a child under 10 of unknown sex.
      expect(r.pregnancy, isNull);
    });
  });
}

extension<T> on T {
  T also(void Function(T) f) {
    f(this);
    return this;
  }
}
