import 'package:fhir_r4/fhir_r4.dart';
import 'package:scarab/core/fhir/specialty.dart';

/// What a person does on this phone: their roles in Scarab, and their
/// occupation (ACCESS-ROLES.md, "Roles"; screens: the-tinkering people-v1,
/// accepted 2026-12-13).
///
/// Roles add up: a person may hold any of them, and gets the sum (as DHIS2
/// does, ACCESS-ROLES "Roles"). Being able to add people is not one of these:
/// it is kept on the account as it was before roles existed, and does not
/// open charts.
enum ScarabRole {
  /// Doctor, nurse, clinical officer, paramedic: every standard chart, and
  /// recording care.
  clinician,

  /// Front desk, forward screening: registers, finds and lists patients;
  /// not their care.
  registration,

  /// Restricted records, on protection-role phones (SECURITY-MODEL §4.2).
  /// Scarab holds no restricted records yet, so it opens nothing.
  protection;

  /// The code in log entries, under [system].
  String get code => name;

  /// Scarab's own code system for its roles: they are local roles
  /// (ACCESS-ROLES "Roles": "These are our local roles").
  static const system = 'https://fhirfli.dev/scarab/CodeSystem/role';

  String get display => switch (this) {
    ScarabRole.clinician => 'Clinician',
    ScarabRole.registration => 'Registration',
    ScarabRole.protection => 'Protection',
  };
}

/// A person's occupation: an ISCO-08 unit group, or their own words when it
/// is none of [Occupation.usual].
///
/// ISCO-08 is the ILO's International Standard Classification of
/// Occupations. Its FHIR system is `urn:oid:2.16.840.1.113883.2.9.6.2.7`,
/// the preferred unique id of HL7's NamingSystem ISCO08
/// (`hl7.terminology.r5#7.3.0`, NamingSystem-ISCO08.json, read 2026-12-13).
class Occupation {
  const Occupation.isco(String this.code, this.title);

  /// Not in [usual]: their own words, with no code.
  const Occupation.other(this.title) : code = null;

  factory Occupation.fromJson(Map<String, dynamic> json) {
    final code = json['code'] as String?;
    final title = json['title'] as String;
    if (code == null) return Occupation.other(title);
    return usual.firstWhere(
      (o) => o.code == code,
      orElse: () => Occupation.isco(code, title),
    );
  }

  static const system = 'urn:oid:2.16.840.1.113883.2.9.6.2.7';

  /// The usual occupations per role (ACCESS-ROLES "Roles", the ISCO-08
  /// table), titles verbatim from the ILO's ISCO-08 EN CSV
  /// (webapps.ilo.org/ilostat-files/ISCO/newdocs-08-2021/ISCO-08/ISCO-08%20EN.csv,
  /// read 2026-12-13). In the order people-v1 lists them.
  static const usual = [
    Occupation.isco('2211', 'Generalist Medical Practitioners'),
    Occupation.isco('2212', 'Specialist Medical Practitioners'),
    Occupation.isco('2221', 'Nursing Professionals'),
    Occupation.isco('2222', 'Midwifery Professionals'),
    Occupation.isco('2240', 'Paramedical Practitioners'),
    Occupation.isco('3221', 'Nursing Associate Professionals'),
    Occupation.isco('3258', 'Ambulance Workers'),
    Occupation.isco('3253', 'Community Health Workers'),
    Occupation.isco('3344', 'Medical Secretaries'),
    Occupation.isco(
      '3252',
      'Medical Records and Health Information Technicians',
    ),
    Occupation.isco('4132', 'Data Entry Clerks'),
    Occupation.isco('1342', 'Health Services Managers'),
  ];

  /// The ISCO-08 code, or null for [Occupation.other].
  final String? code;

  /// The ILO's title, or the person's own words.
  final String title;

  Map<String, dynamic> toJson() => {'code': ?code, 'title': title};

  /// The same code and words.
  bool sameAs(Occupation other) => other.code == code && other.title == title;
}

/// [o] as PractitionerRole.code carries it: the ISCO-08 code and the ILO's
/// title, or only the person's own words as text when it has no code (R4B
/// CodeableConcept.text, the human language representation of the concept
/// as the user entered it: `StructureDefinition-CodeableConcept.json`).
CodeableConcept occupationConcept(Occupation o) => switch (o.code) {
  final code? => CodeableConcept(
    coding: [
      Coding(
        system: FhirUri(Occupation.system),
        code: FhirCode(code),
        display: FhirString(o.title),
      ),
    ],
  ),
  null => CodeableConcept(text: FhirString(o.title)),
};

/// What a person does, as given when they are added or changed: their
/// roles, whether they can add people, their occupation, and their
/// specialty if they have one.
class Work {
  const Work({
    required this.roles,
    required this.occupation,
    this.addsPeople = false,
    this.specialty,
  });

  final Set<ScarabRole> roles;
  final Occupation occupation;
  final bool addsPeople;

  /// Optional (Grey 2026-12-18, via Tremulator: staff rows show
  /// "occupation · specialty").
  final Specialty? specialty;

  /// Adding someone needs a role; being able to add people counts (people-v1).
  bool get hasARole => addsPeople || roles.isNotEmpty;
}
