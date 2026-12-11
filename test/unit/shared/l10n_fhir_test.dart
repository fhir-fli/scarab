import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/shared/l10n_fhir.dart';

import '../../helpers/helpers.dart';

void main() {
  test('a gender identity whose period is over is not given', () {
    FhirExtension identity(String words, [String? end]) => FhirExtension(
      url: FhirString(
        'http://hl7.org/fhir/StructureDefinition/individual-genderIdentity',
      ),
      extension_: [
        FhirExtension(
          url: FhirString('value'),
          valueX: CodeableConcept(text: FhirString(words)),
        ),
        if (end != null)
          FhirExtension(
            url: FhirString('period'),
            valueX: Period(end: FhirDateTime.fromString(end)),
          ),
      ],
    );
    expect(
      genderIdentity(Patient(extension_: [identity('Man', '2019-05-01')])),
      isNull,
    );
    expect(
      genderIdentity(
        Patient(extension_: [identity('Man', '2019-05-01'), identity('Woman')]),
      ),
      'Woman',
    );
  });

  test('active, recurrence and relapse are active; the rest are not', () {
    // CodeSystem condition-clinical (R4B): recurrence and relapse are
    // children of active; inactive, remission and resolved are not.
    final got = {
      for (final s in [
        'active',
        'recurrence',
        'relapse',
        'inactive',
        'remission',
        'resolved',
      ])
        s: isActiveCondition(
          buildCondition(clinicalStatus: s, patientId: 'p1'),
        ),
    };
    expect(got, {
      'active': true,
      'recurrence': true,
      'relapse': true,
      'inactive': false,
      'remission': false,
      'resolved': false,
    });
  });
}
