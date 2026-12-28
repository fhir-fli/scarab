import 'dart:convert';
import 'dart:io';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/security/access.dart';
import 'package:scarab/core/security/roles.dart';

// The scopes each role gives (ACCESS-ROLES.md, "Roles"), written as SMART
// App Launch v2 scopes (2.2.0, scopes-and-launch-context, read 2026-12-13).

/// Every resource type in R4B, from the model's own list: the types a
/// request could name.
final List<String> _allTypes = [
  for (final t in R4ResourceType.values) t.toString(),
];

const List<Interaction> _cruds = Interaction.values;

void main() {
  group('a scope', () {
    test('reads the type and the letters it names', () {
      final s = Scope.parse('user/Patient.crus');
      expect(s.resourceType, 'Patient');
      expect(s.interactions, {
        Interaction.create,
        Interaction.read,
        Interaction.update,
        Interaction.search,
      });
      expect(s.toString(), 'user/Patient.crus');
      expect(Scope.parse('user/List.cruds').interactions, _cruds.toSet());
      expect(Scope.parse('user/Medication.s').interactions, {
        Interaction.search,
      });
    });

    // "Valid suffixes are a subset of the in-order string .cruds"; ".dus"
    // "is not a defined scope request". A narrowed scope is refused too:
    // nothing enforces the narrowing, so read plainly it opens more.
    for (final bad in [
      'user/*.cruds',
      'patient/Patient.rs',
      'system/Patient.rs',
      'user/Patient.dus',
      'user/Patient.rr',
      'user/Patient.',
      'user/Patient.read',
      'user/Patient.*',
      'user/Patient.x',
      'user/Observation.rs?category=laboratory',
      'user/patient.rs',
      'Patient.rs',
      ' user/Patient.rs',
    ]) {
      test('refuses "$bad"', () {
        expect(() => Scope.parse(bad), throwsFormatException);
      });
    }
  });

  test('the clinical types are the R4B Patient compartment less '
      'AuditEvent', () {
    final json = jsonDecode(
      File(
        'test/fixtures/compartmentdefinition-patient.json',
      ).readAsStringSync(),
    ) as Map<String, dynamic>;
    expect(json['url'], 'http://hl7.org/fhir/CompartmentDefinition/patient');
    expect(json['version'], '4.3.0');
    final inCompartment = [
      for (final r in json['resource'] as List)
        if ((r as Map)['param'] != null) r['code'] as String,
    ];
    expect(inCompartment, hasLength(66));
    expect(inCompartment, contains('AuditEvent'));
    expect(
      patientCompartmentTypes.toSet(),
      inCompartment.toSet()..remove('AuditEvent'),
    );
    expect(patientCompartmentTypes, hasLength(65));
    for (final t in patientCompartmentTypes) {
      expect(R4ResourceType.fromString(t), isNotNull, reason: t);
    }
  });

  test('what a clinician writes is the compartment less 20 named types, '
      'plus Task, as on the main server (fhirant #214)', () {
    const notWritten = {
      'Patient',
      'Account',
      'ChargeItem',
      'Claim',
      'ClaimResponse',
      'Coverage',
      'CoverageEligibilityRequest',
      'CoverageEligibilityResponse',
      'EnrollmentRequest',
      'ExplanationOfBenefit',
      'Invoice',
      'Provenance',
      'Person',
      'Appointment',
      'AppointmentResponse',
      'Schedule',
      'Group',
      'MeasureReport',
      'ResearchSubject',
      'Basic',
    };
    expect(notWritten, hasLength(20));
    expect(patientCompartmentTypes.toSet().containsAll(notWritten), isTrue);
    expect(
      clinicianWriteTypes.toSet(),
      patientCompartmentTypes.toSet().difference(notWritten)..add('Task'),
    );
    expect(clinicianWriteTypes, hasLength(46));
    expect(clinicianWriteTypes.toSet(), hasLength(46));
  });

  // Every role against every R4B type and an unknown one: what is not
  // listed is refused (deny unless allowed).
  group('what each role may do', () {
    Set<Interaction> granted(Access a, String type) => {
      for (final i in _cruds)
        if (a.allows(i, type)) i,
    };

    test('registration: patients, their caregivers and patient lists, '
        'nothing of their care', () {
      final a = Access.of({ScarabRole.registration});
      for (final type in [..._allTypes, 'NotAType']) {
        final expected = switch (type) {
          'Patient' || 'RelatedPerson' => {
            Interaction.create,
            Interaction.read,
            Interaction.update,
            Interaction.search,
          },
          'List' => _cruds.toSet(),
          _ => <Interaction>{},
        };
        expect(granted(a, type), expected, reason: type);
      }
    });

    test('clinician: reads every type about a patient, writes the '
        'clinical ones and order progress, reads medicines; never the '
        'log', () {
      final a = Access.of({ScarabRole.clinician});
      for (final type in [..._allTypes, 'NotAType']) {
        final expected = clinicianWriteTypes.contains(type)
            ? _cruds.toSet()
            : type == 'Patient'
            ? _cruds.toSet().difference({Interaction.delete})
            : type == 'Provenance'
            ? {Interaction.create, Interaction.read, Interaction.search}
            : patientCompartmentTypes.contains(type) || type == 'Medication'
            ? {Interaction.read, Interaction.search}
            : whoAndWhereTypes.contains(type)
            ? {Interaction.read}
            : <Interaction>{};
        expect(granted(a, type), expected, reason: type);
      }
      // Named, not from the lists the scopes are built from.
      expect(a.allows(Interaction.create, 'Observation'), isTrue);
      expect(a.allows(Interaction.delete, 'DocumentReference'), isTrue);
      expect(a.allows(Interaction.update, 'Task'), isTrue);
      expect(a.allows(Interaction.search, 'Medication'), isTrue);
      expect(a.allows(Interaction.create, 'Medication'), isFalse);
      expect(a.allows(Interaction.read, 'Location'), isTrue);
      expect(a.allows(Interaction.search, 'Practitioner'), isFalse);
      expect(a.allows(Interaction.read, 'Questionnaire'), isFalse);
      expect(a.allows(Interaction.read, 'AuditEvent'), isFalse);
      expect(a.allows(Interaction.search, 'AuditEvent'), isFalse);
      expect(a.allows(Interaction.create, 'Practitioner'), isFalse);
      expect(a.allows(Interaction.read, 'Observation'), isTrue);
      expect(a.allows(Interaction.update, 'Patient'), isTrue);
      expect(a.allows(Interaction.delete, 'Patient'), isFalse);
      expect(a.allows(Interaction.read, 'Claim'), isTrue);
      expect(a.allows(Interaction.create, 'Claim'), isFalse);
      expect(a.allows(Interaction.update, 'Appointment'), isFalse);
      expect(a.allows(Interaction.search, 'Appointment'), isTrue);
      expect(a.allows(Interaction.create, 'Provenance'), isTrue);
      expect(a.allows(Interaction.update, 'Provenance'), isFalse);
      expect(a.allows(Interaction.delete, 'Provenance'), isFalse);
    });

    test('protection, and no role at all, open nothing', () {
      for (final a in [
        Access.of({ScarabRole.protection}),
        Access.of({}),
      ]) {
        for (final type in [..._allTypes, 'NotAType']) {
          expect(granted(a, type), isEmpty, reason: type);
        }
      }
    });

    test('roles add up', () {
      final both = Access.of({ScarabRole.registration, ScarabRole.clinician});
      final clinician = Access.of({ScarabRole.clinician});
      for (final type in [..._allTypes, 'NotAType']) {
        expect(
          granted(both, type),
          granted(clinician, type),
          reason: 'registration adds nothing a clinician lacks: $type',
        );
      }
      final withProtection = Access.of({
        ScarabRole.clinician,
        ScarabRole.protection,
      });
      for (final type in _allTypes) {
        expect(granted(withProtection, type), granted(clinician, type));
      }
    });
  });
}
