import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Locale;
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/l10n_fhir.dart';

import '../../../helpers/helpers.dart';

final AppLocalizations en = lookupAppLocalizations(const Locale('en'));

void main() {
  group('PatientDisplay', () {
    group('displayName', () {
      test('returns official name parts joined', () {
        final patient = buildPatient();
        expect(patient.displayName, contains('Doe'));
      });

      test('returns first available name when no official name', () {
        final patient = Patient(
          name: [
            HumanName(
              use: NameUse.usual,
              given: [FhirString('Johnny')],
              family: FhirString('Quick'),
            ),
          ],
        );
        expect(patient.displayName, 'Johnny Quick');
      });

      test('a former name is not their name', () {
        HumanName n(String family, {NameUse? use, Period? period}) => HumanName(
          use: use,
          given: [FhirString('Mary')],
          family: FhirString(family),
          period: period,
        );
        final now = DateTime.now();
        String ymd(DateTime d) => d.toIso8601String().substring(0, 10);
        for (final (names, expected) in [
          // Maiden is a kind of old (CodeSystem name-use).
          ([n('Smith', use: NameUse.maiden), n('Jones')], 'Mary Jones'),
          ([n('Smith', use: NameUse.old), n('Jones')], 'Mary Jones'),
          // Not begun yet.
          (
            [
              n(
                'Future',
                use: NameUse.official,
                period: Period(start: FhirDateTime.fromString('2099-01-01')),
              ),
              n('Now', use: NameUse.official),
            ],
            'Mary Now',
          ),
          // Over before today.
          (
            [
              n(
                'Shaw',
                period: Period(end: FhirDateTime.fromString('2020-07-22')),
              ),
              n('Baxter'),
            ],
            'Mary Baxter',
          ),
          // A day-only end includes the whole of that day: today stands.
          (
            [
              n(
                'Today',
                period: Period(end: FhirDateTime.fromString(ymd(now))),
              ),
              n('Later'),
            ],
            'Mary Today',
          ),
          // Only a former name recorded: shown, rather than none.
          ([n('Smith', use: NameUse.old)], 'Mary Smith'),
        ]) {
          expect(Patient(name: names).displayName, expected);
        }
      });

      test('an end with no day includes its whole month or year', () {
        Period ends(String end) => Period(end: FhirDateTime.fromString(end));
        final at = DateTime(2020, 5, 31, 23);
        expect(inPeriod(ends('2020-05'), at), isTrue);
        expect(inPeriod(ends('2020-04'), at), isFalse);
        expect(inPeriod(ends('2020'), DateTime(2020, 12, 31, 23)), isTrue);
        expect(inPeriod(ends('2019'), DateTime(2020)), isFalse);
        expect(
          inPeriod(ends('2020-05-31T22:00:00Z'), DateTime.utc(2020, 5, 31, 23)),
          isFalse,
        );
      });

      test('is null when no names, and the screen says unknown', () {
        final patient = Patient();
        expect(patient.displayName, isNull);
        expect(en.patientName(patient), 'Unknown');
      });

      test('includes prefix and suffix', () {
        final patient = Patient(
          name: [
            HumanName(
              use: NameUse.official,
              prefix: [FhirString('Dr.')],
              given: [FhirString('Jane')],
              family: FhirString('Doe'),
              suffix: [FhirString('MD')],
            ),
          ],
        );
        expect(patient.displayName, 'Dr. Jane Doe MD');
      });

      test('falls back to text when no parts', () {
        final patient = Patient(
          name: [
            HumanName(text: FhirString('Full Name Text')),
          ],
        );
        expect(patient.displayName, 'Full Name Text');
      });
    });

    group('mrn', () {
      test('returns MRN from identifier with type MR', () {
        final patient = buildPatient(mrn: 'MR-12345');
        expect(patient.mrn, 'MR-12345');
      });

      test('returns null when no MR identifier', () {
        final patient = buildPatient();
        expect(patient.mrn, isNull);
      });

      test('returns null when identifiers exist but none is MR', () {
        final patient = Patient(
          identifier: [
            Identifier(
              type: CodeableConcept(
                coding: [Coding(code: FhirCode('SS'))],
              ),
              value: FhirString('123-45-6789'),
            ),
          ],
        );
        expect(patient.mrn, isNull);
      });
    });

    group('birthDateDisplay', () {
      test('returns date string when birthDate exists', () {
        final patient = buildPatient(birthDate: '1990-05-15');
        expect(patient.birthDateDisplay, isNotNull);
        expect(patient.birthDateDisplay, contains('1990'));
      });

      test('returns null when no birthDate', () {
        final patient = buildPatient();
        expect(patient.birthDateDisplay, isNull);
      });
    });

    group('genderOf', () {
      test('returns Male for male', () {
        final patient = buildPatient(gender: 'male');
        expect(en.genderOf(patient), 'Male');
      });

      test('returns Female for female', () {
        final patient = buildPatient(gender: 'female');
        expect(en.genderOf(patient), 'Female');
      });

      test('returns Other for other', () {
        final patient = buildPatient(gender: 'other');
        expect(en.genderOf(patient), 'Other');
      });

      test('returns Unknown for unknown', () {
        final patient = buildPatient(gender: 'unknown');
        expect(en.genderOf(patient), 'Unknown');
      });

      test('is null when no gender', () {
        final patient = buildPatient();
        expect(en.genderOf(patient), isNull);
      });
    });
  });

  group('CodeableConceptDisplay', () {
    test('returns text when present', () {
      final cc = CodeableConcept(
        text: FhirString('My Text'),
        coding: [
          Coding(
            display: FhirString('Display'),
            code: FhirCode('code1'),
          ),
        ],
      );
      expect(cc.display, 'My Text');
    });

    test('falls back to coding display', () {
      final cc = CodeableConcept(
        coding: [
          Coding(
            display: FhirString('Coding Display'),
            code: FhirCode('code1'),
          ),
        ],
      );
      expect(cc.display, 'Coding Display');
    });

    test('falls back to coding code', () {
      final cc = CodeableConcept(
        coding: [
          Coding(code: FhirCode('code1')),
        ],
      );
      expect(cc.display, 'code1');
    });

    test('returns empty string when nothing available', () {
      const cc = CodeableConcept();
      expect(cc.display, '');
    });
  });

  group('BundleEntries', () {
    test('extracts typed resources from bundle', () {
      final bundle = buildBundle([
        buildPatient(id: 'p1'),
        buildPatient(id: 'p2'),
      ]);

      final patients = bundle.resources<Patient>();
      expect(patients, hasLength(2));
      expect(patients[0].id?.valueString, 'p1');
      expect(patients[1].id?.valueString, 'p2');
    });

    test('filters by type', () {
      final bundle = buildBundle([
        buildPatient(id: 'p1'),
        buildCondition(id: 'c1', patientId: 'p1'),
      ]);

      final patients = bundle.resources<Patient>();
      expect(patients, hasLength(1));

      final conditions = bundle.resources<Condition>();
      expect(conditions, hasLength(1));
    });

    test('returns empty list when no entries', () {
      final bundle = buildBundle([]);
      expect(bundle.resources<Patient>(), isEmpty);
    });

    test('returns empty list when no matching type', () {
      final bundle = buildBundle([
        buildPatient(id: 'p1'),
      ]);
      expect(bundle.resources<Condition>(), isEmpty);
    });
  });
}
