import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/patient_facts.dart';
import 'package:scarab/core/fhir/registration.dart';

void main() {
  final today = DateTime(2026, 11, 22);
  final now = DateTime(2026, 11, 22, 9, 30);

  group('record numbers', () {
    test('the check character agrees with the prototype', () {
      // patients-v15 BASE: M3-A1-0007-X, M3-A1-0012 ..., written by its
      // own checkChar.
      expect(checkCharacter('M3-A1-0007'), 'X');
      expect(checkCharacter('M3A10007'), 'X');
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

    test('seven random digits and a check character, never one taken', () {
      final random = Random(1);
      final taken = <String>{};
      for (var i = 0; i < 200; i++) {
        final n = newRecordNumber(random, taken);
        expect(n, matches(RegExp(r'^[1-9]\d{6}-[0-9A-Z*]$')));
        expect(n.substring(8), checkCharacter(n.substring(0, 7)));
        expect(taken.add(n), isTrue);
      }
      // Not a count: two numbers made one after the other are not one
      // apart.
      final a = int.parse(newRecordNumber(Random(2), {}).substring(0, 7));
      final b = int.parse(newRecordNumber(Random(3), {}).substring(0, 7));
      expect((a - b).abs(), isNot(1));
    });
  });

  group('temporary names', () {
    test('two different spelling-alphabet words, never one used', () {
      final random = Random(4);
      final used = <String>{};
      for (var i = 0; i < 650; i++) {
        final name = newTemporaryName(random, used)!;
        final words = name.split(' ');
        expect(words, hasLength(2));
        expect(phoneticWords, containsAll(words));
        expect(words.first, isNot(words.last));
        expect(used.add(name), isTrue);
      }
      // 26 words, 26 × 25 ordered pairs: all used now.
      expect(newTemporaryName(random, used), isNull);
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
      expect(
        PatientFacts.of(r.patient).ageOn(today).toString(),
        'about 30 years',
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
      expect(p['extension'], [
        {
          'url': estimatedAgeUrl,
          'valueAge': {
            'value': 8,
            'unit': 'months',
            'system': 'http://unitsofmeasure.org',
            'code': 'mo',
          },
        },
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
