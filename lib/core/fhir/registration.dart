import 'dart:math';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:scarab/core/fhir/patient_facts.dart';

/// Registering a patient: the answers of the register form
/// (the-tinkering patients-v15 formPage, accepted 2026-12-13), what is
/// wrong with them, and the records they make.

const _bb = 'http://fhir-fli.dev/bumblebee/StructureDefinition/';

/// ISO/IEC 7064 MOD 37-2 over 0-9, A-Z and `*`, the check character of
/// patients-v15 and register-v1 (ONC SAFER Patient Identification 1.5:
/// "check digits"). Dashes are skipped.
String checkCharacter(String s) {
  const alnum = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ*';
  var p = 0;
  for (final c in s.replaceAll('-', '').toUpperCase().split('')) {
    final v = alnum.indexOf(c);
    if (v < 0) throw ArgumentError.value(s, 's', 'not 0-9 or A-Z');
    p = ((p + v) * 2) % 37;
  }
  return alnum[(38 - p) % 37];
}

/// The phone code of a phone not yet joined to a main server. One phone
/// working alone cannot clash with itself (Grey 2026-12-14: "seems
/// reasonable"); numbers two unjoined phones share are found by the main
/// server's duplicate check at sync.
const unjoinedPhoneCode = '00';

/// A new record number: the phone's two-digit code, seven random digits,
/// and a check character over all nine, printed in groups:
/// "07-482-7153-K".
///
/// - Random, not counted: NHS Improvement Patient Safety Alert
///   NHS/PSA/RE/2018/008 (5 December 2018, read 2026-12-14): numbers "that
///   differ sequentially by one digit" are error-prone; "prefix a randomly
///   generated seven-digit number ... with the relevant standard NHS trust
///   code".
/// - The phone code keeps phones that are offline at the same time from
///   making the same number: a code per issuer (HL7 v2 CX assigning
///   authority; FHIR Identifier.system), given by the main server when the
///   phone joins (OpenEvidence 2026-12-14; Grey 2026-12-14 "sure").
///   Digits, not letters: letters are misheard and misread as digits
///   (same ruling).
/// - Check character over the code too (same ruling); in groups of 3 to 4,
///   as the NHS number is printed 3-3-4.
///
/// - Never a check character of O, I or `*`: O and I are misread as 0 and
///   1, and `*` is not a letter or digit to say (same ruling: "MOD 37-2
///   can itself output O, I, 0, 1 or an asterisk"). 0 and 1 stay: the
///   number is digits. About 3 numbers in 37 are skipped.
///
/// Never one in [taken].
String newRecordNumber(
  Random random,
  Set<String> taken, {
  String phoneCode = unjoinedPhoneCode,
}) {
  if (!RegExp(r'^\d{2}$').hasMatch(phoneCode)) {
    throw ArgumentError.value(phoneCode, 'phoneCode', 'not two digits');
  }
  while (true) {
    final digits = random.nextInt(10000000).toString().padLeft(7, '0');
    final check = checkCharacter('$phoneCode$digits');
    final number =
        '$phoneCode-${digits.substring(0, 3)}-${digits.substring(3)}-$check';
    if (!_unsaid.contains(check) && !taken.contains(number)) return number;
  }
}

/// Check characters never issued: see [newRecordNumber].
const _unsaid = {'O', 'I', '*'};

/// The ICAO spelling alphabet (Annex 10 Vol II), from which the same alert
/// makes the names of unknown patients: "randomly generate combinations of
/// first and surname from an edited phonetic alphabet eg Foxtrot Whisky".
/// The alert's edited list (its resources page) could not be read: the
/// archived copy refuses fetches (2026-12-14), so which words it drops is
/// unknown and none are dropped here.
const phoneticWords = [
  'Alfa', 'Bravo', 'Charlie', 'Delta', 'Echo', 'Foxtrot', 'Golf', //
  'Hotel', 'India', 'Juliett', 'Kilo', 'Lima', 'Mike', 'November', //
  'Oscar', 'Papa', 'Quebec', 'Romeo', 'Sierra', 'Tango', 'Uniform', //
  'Victor', 'Whiskey', 'X-ray', 'Yankee', 'Zulu',
];

/// A temporary name for someone who cannot give one: two different
/// words of [phoneticWords] at random (the alert's "first and surname"),
/// never a name in [used] (the alert: not "the same or similar names").
/// When all 650 pairs are used, three different words: still never one
/// used, rather than no name at all (our extension; the alert does not
/// say).
String newTemporaryName(Random random, Set<String> used) {
  List<String> free(int n) {
    final out = <String>[];
    void add(List<String> words) {
      if (words.length == n) {
        final name = words.join(' ');
        if (!used.contains(name)) out.add(name);
        return;
      }
      for (final w in phoneticWords) {
        if (!words.contains(w)) add([...words, w]);
      }
    }

    add(const []);
    return out;
  }

  for (var n = 2; ; n++) {
    final names = free(n);
    if (names.isNotEmpty) return names[random.nextInt(names.length)];
  }
}

/// Every temporary name already given: the ones in use and every alias
/// kept after a real name was known, so none is given twice.
Set<String> temporaryNamesGiven(Iterable<PatientFacts> all) => {
  for (final x in all) ...[
    ...x.aliases,
    if (x.temporary) ?x.name,
  ],
};

/// A new record id: a random (version 4) UUID, made on the phone (bumblebee
/// ARCHITECTURE §3 item 1), so the records of one registration can point
/// at each other and be stored in one transaction.
String newResourceId(Random random) {
  final b = [for (var i = 0; i < 16; i++) random.nextInt(256)];
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-'
      '${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// The oldest age taken as typed: the oldest verified person lived to 122
/// (Jeanne Calment, 1875-1997). Above it the date or age is a typing
/// error. Also keeps the year within FHIR's date (R4B date: year 0001 on).
const oldestAgeYears = 130;

/// Sex as asked on the form; [unknown] is an answer ("Not known").
enum SexAnswer { female, male, other, unknown }

/// Pregnant? as asked on the form.
enum PregnancyAnswer { yes, no, notKnown }

/// Twin or triplet? as asked on the form.
enum MultipleBirth { no, twin, tripletOrMore }

/// The answers on the register form.
class RegisterForm {
  RegisterForm({
    this.given = '',
    this.family = '',
    this.temporaryName,
    this.aka = '',
    this.birthDateUnknown = false,
    this.day = '',
    this.month = '',
    this.year = '',
    this.age = '',
    this.ageUnit = AgeUnit.years,
    this.sex,
    this.pregnant,
    this.askPregnancyAnyway = false,
    this.caregiver = '',
    this.multipleBirth,
    this.lives = '',
    this.phone = '',
  });

  /// The form as patients-v15 startForm fills it from a search: the
  /// words without digits, the first as the given name, the rest as the
  /// family name, each with a capital.
  factory RegisterForm.fromSearch(String query) {
    final words = query
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty && !RegExp(r'\d').hasMatch(w))
        .map((w) => w[0].toUpperCase() + w.substring(1))
        .toList();
    return RegisterForm(
      given: words.firstOrNull ?? '',
      family: words.skip(1).join(' '),
    );
  }

  String given;
  String family;

  /// Set when they cannot give a name: the name they are registered by.
  String? temporaryName;
  String aka;

  /// An age is given instead of a date of birth (the form shows the age
  /// box or the date boxes, whichever was typed in: Simple's patient
  /// entry).
  bool birthDateUnknown;
  String day;
  String month;
  String year;
  String age;
  AgeUnit ageUnit;
  SexAnswer? sex;
  PregnancyAnswer? pregnant;

  /// "Record a pregnancy" for someone not asked by default.
  bool askPregnancyAnyway;
  String caregiver;
  MultipleBirth? multipleBirth;
  String lives;
  String phone;

  bool get noName => temporaryName != null;

  /// The date of birth typed, when it is a real date not after [today].
  DateTime? birthDate(DateTime today) {
    if (birthDateUnknown) return null;
    final d = int.tryParse(day.trim());
    final m = int.tryParse(month.trim());
    final y = int.tryParse(year.trim());
    if (d == null || m == null || y == null || year.trim().length != 4) {
      return null;
    }
    final b = DateTime(y, m, d);
    if (b.year != y || b.month != m || b.day != d) return null;
    final now = DateTime(today.year, today.month, today.day);
    if (b.isAfter(now)) return null;
    final oldest = DateTime(
      today.year - oldestAgeYears,
      today.month,
      today.day,
    );
    return b.isBefore(oldest) ? null : b;
  }

  /// The age typed, when it is a whole number above 0.
  int? get estimate {
    if (!birthDateUnknown) return null;
    final n = int.tryParse(age.trim());
    if (n == null || n <= 0) return null;
    final years = n * ageUnit.inDays / AgeUnit.years.inDays;
    return years > oldestAgeYears ? null : n;
  }

  /// Their age in years, as far as the form says (patients-v15
  /// formAgeYears); null when not yet known.
  double? years(DateTime today) {
    final b = birthDate(today);
    if (b != null) return today.difference(b).inDays / AgeUnit.years.inDays;
    final n = estimate;
    if (n == null) return null;
    return n * ageUnit.inDays / AgeUnit.years.inDays;
  }

  /// Under 18: the caregiver and twin questions are asked.
  bool isChild(DateTime today) {
    final y = years(today);
    return y != null && y < 18;
  }

  /// Pregnant? is asked of a female aged 10 or more, or of unknown age,
  /// and of anyone when "Record a pregnancy" is pressed (patients-v15).
  bool asksPregnancy(DateTime today) {
    final y = years(today);
    return (sex == SexAnswer.female && (y == null || y >= 10)) ||
        askPregnancyAnyway;
  }
}

/// What is wrong with the answers, in the order of the form.
enum RegisterError {
  /// No given name and not ticked as unable to give one.
  name,

  /// Neither a date of birth nor an age.
  birthDateMissing,

  /// Not a real date, or in the future.
  birthDateWrong,

  /// An age that is not a whole number from 1 to the oldest age.
  age,

  /// No answer to Sex.
  sex,
}

/// patients-v15 validate, without the photo (photos are not designed
/// yet; Grey 2026-12-14).
List<RegisterError> validate(RegisterForm f, DateTime today) => [
  if (!f.noName && f.given.trim().isEmpty) RegisterError.name,
  if (!f.birthDateUnknown) ...[
    if ([f.day, f.month, f.year].every((x) => x.trim().isEmpty))
      RegisterError.birthDateMissing
    else if (f.birthDate(today) == null)
      RegisterError.birthDateWrong,
  ] else if (f.estimate == null)
    RegisterError.age,
  if (f.sex == null) RegisterError.sex,
];

/// The records a registration makes.
class RegistrationRecords {
  const RegistrationRecords(this.patient, {this.caregiver, this.pregnancy});

  final Patient patient;

  /// Made after [patient] is stored, which gives it its id.
  final RelatedPerson Function(String patientId)? caregiver;
  final Observation Function(String patientId)? pregnancy;
}

/// The records [f] makes: a bumblebee Patient; a caregiver
/// (bumblebee-related-person) for a child with one named; and, when
/// [recordsPregnancy] (the person registering is a clinician: Grey
/// 2026-12-14) and it was answered, a pregnancy status (bumblebee and IPS
/// pregnancy status: LOINC 82810-3, answered in SNOMED CT, "Not known" as
/// NullFlavor UNK as bumblebee's PregnancyStatusVS).
RegistrationRecords recordsOf(
  RegisterForm f, {
  required String number,
  required DateTime today,
  required DateTime now,
  required bool recordsPregnancy,
}) {
  String? text(String s) => s.trim().isEmpty ? null : s.trim();
  final temp = f.temporaryName;
  final birth = f.birthDate(today);
  final estimate = f.estimate;
  final child = f.isChild(today);
  final patient = Patient(
    meta: FhirMeta(profile: [FhirCanonical('${_bb}bumblebee-patient')]),
    // An estimated age is written as the birth year it implies (year and
    // month for months) and marked as a guess, so it grows older.
    extension_: [
      if (birth == null && estimate != null)
        FhirExtension(
          url: FhirString(birthDateEstimatedUrl),
          valueX: FhirBoolean(true),
        ),
    ],
    identifier: [
      Identifier(system: FhirUri(mrnSystem), value: FhirString(number)),
      if (temp != null)
        Identifier(system: FhirUri(aliasSystem), value: FhirString(temp)),
    ],
    name: [
      if (temp != null)
        HumanName(use: NameUse.temp, text: FhirString(temp))
      else
        HumanName(
          use: NameUse.official,
          given: [FhirString(f.given.trim())],
          family: text(f.family) == null ? null : FhirString(f.family.trim()),
        ),
      if (text(f.aka) != null)
        HumanName(use: NameUse.nickname, text: FhirString(f.aka.trim())),
    ],
    gender: switch (f.sex) {
      null => null,
      final sex => AdministrativeGender.values.firstWhere(
        (g) => g.valueString == sex.name,
      ),
    },
    birthDate: birth != null
        ? FhirDate.fromDateTime(birth)
        : estimate != null
        ? estimatedBirthDate(estimate, f.ageUnit, today)
        : null,
    telecom: [
      if (text(f.phone) != null)
        ContactPoint(
          system: ContactPointSystem.phone,
          value: FhirString(f.phone.trim()),
        ),
    ],
    address: [
      if (text(f.lives) != null) Address(text: FhirString(f.lives.trim())),
    ],
    multipleBirthX: child && f.multipleBirth != null
        ? FhirBoolean(f.multipleBirth != MultipleBirth.no)
        : null,
  );
  final carer = text(f.caregiver);
  final pregnant = f.pregnant;
  return RegistrationRecords(
    patient,
    caregiver: child && carer != null
        ? (id) => RelatedPerson(
            meta: FhirMeta(
              profile: [FhirCanonical('${_bb}bumblebee-related-person')],
            ),
            patient: Reference(reference: FhirString('Patient/$id')),
            name: [HumanName(text: FhirString(carer))],
          )
        : null,
    pregnancy: recordsPregnancy && pregnant != null && f.asksPregnancy(today)
        ? (id) => Observation(
            meta: FhirMeta(
              profile: [FhirCanonical('${_bb}bumblebee-pregnancy-status')],
            ),
            status: ObservationStatus.final_,
            code: CodeableConcept(
              coding: [
                Coding(
                  system: FhirUri('http://loinc.org'),
                  code: FhirCode('82810-3'),
                  display: FhirString('Pregnancy status'),
                ),
              ],
            ),
            subject: Reference(reference: FhirString('Patient/$id')),
            effectiveX: FhirDateTime.fromDateTime(now),
            valueX: CodeableConcept(coding: [_pregnancyCode[pregnant]!]),
          )
        : null,
  );
}

final Map<PregnancyAnswer, Coding> _pregnancyCode = {
  PregnancyAnswer.yes: Coding(
    system: FhirUri('http://snomed.info/sct'),
    code: FhirCode('77386006'),
    display: FhirString('Pregnant'),
  ),
  PregnancyAnswer.no: Coding(
    system: FhirUri('http://snomed.info/sct'),
    code: FhirCode('60001007'),
    display: FhirString('Not pregnant'),
  ),
  PregnancyAnswer.notKnown: Coding(
    system: FhirUri('http://terminology.hl7.org/CodeSystem/v3-NullFlavor'),
    code: FhirCode('UNK'),
    display: FhirString('Unknown'),
  ),
};
