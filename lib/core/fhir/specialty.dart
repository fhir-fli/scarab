import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:scarab/core/fhir/specialties.dart';

/// A clinical specialty: a SNOMED CT concept in the "Medical specialty"
/// branch (394733009), the list [specialties] holds.
///
/// It goes in PractitionerRole.specialty, whose binding in R4B is the
/// preferred value set c80-practice-codes (R4B `profiles-resources.json`,
/// read 2026-12-18). The whole 394733009 branch holds 111 of that set's
/// codes and adds emergency medicine and nursing specialties, so Scarab
/// offers the branch; a preferred binding allows it.
///
/// Names: SNOMED's English, and its Spanish edition's where it has one
/// (Grey 2026-12-21). Every other language shows English: no official
/// translation is ours to use (SNOMED CT Affiliate Licence 2.3, 2.4).
@immutable
class Specialty {
  const Specialty(this.code, this.english, {this.es});

  /// [code] from [specialties], or one not there kept as it came.
  factory Specialty.fromJson(Map<String, dynamic> json) {
    final code = json['code'] as String;
    return byCode(code) ?? Specialty(code, json['display'] as String);
  }

  static const system = 'http://snomed.info/sct';

  /// The SNOMED CT concept id.
  final String code;

  /// SNOMED's English preferred term, as the record carries it.
  final String english;

  /// The Spanish edition's preferred term, as SNOMED writes it (lower
  /// case), or null when that release has none.
  final String? es;

  /// The name for a reader of [languageCode]: Spanish where there is one,
  /// with its first letter capitalised for the screen only; otherwise
  /// English.
  String nameFor(String languageCode) {
    final spanish = es;
    if (languageCode != 'es' || spanish == null || spanish.isEmpty) {
      return english;
    }
    return spanish[0].toUpperCase() + spanish.substring(1);
  }

  /// As PractitionerRole.specialty carries it: the code and SNOMED's
  /// English term (the display of the code system's own language).
  CodeableConcept toCodeableConcept() => CodeableConcept(
    coding: [
      Coding(
        system: FhirUri(system),
        code: FhirCode(code),
        display: FhirString(english),
      ),
    ],
  );

  Map<String, dynamic> toJson() => {'code': code, 'display': english};

  @override
  bool operator ==(Object other) => other is Specialty && other.code == code;

  @override
  int get hashCode => code.hashCode;

  /// The specialty in [specialties] with [code], if there is one.
  static Specialty? byCode(String code) => _byCode[code];

  static final Map<String, Specialty> _byCode = {
    for (final s in specialties) s.code: s,
  };
}
