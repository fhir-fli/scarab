import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/features/chart/lab_table.dart';
import 'package:scarab/features/chart/studies_data.dart';

Observation _obs({
  String? flag,
  Map<String, dynamic>? value,
  Map<String, dynamic>? range,
}) => Observation.fromJson({
  'resourceType': 'Observation',
  'status': 'final',
  'code': {'text': 'X'},
  'valueQuantity': ?value,
  if (flag != null)
    'interpretation': [
      {
        'coding': [
          {
            'system': 'http://terminology.hl7.org/CodeSystem/v3-ObservationInterpretation',
            'code': flag,
          },
        ],
      },
    ],
  if (range != null) 'referenceRange': [range],
});

Map<String, dynamic> _q(num v, [String unit = 'mmol/L']) => {
  'value': v,
  'unit': unit,
  'code': unit,
};

void main() {
  test("a range in words: both ends, one end, or the lab's words", () {
    String r(Map<String, dynamic> m) =>
        rangeText(ObservationReferenceRange.fromJson(m));
    expect(r({'low': _q(3.5), 'high': _q(5.1)}), '3.5–5.1 mmol/L');
    expect(r({'low': _q(60, 'mL/min')}), '≥ 60 mL/min');
    expect(r({'high': _q(200, 'mg/dL')}), '≤ 200 mg/dL');
    expect(r({'text': 'Not Detected'}), 'Not Detected');
    // pH: no unit.
    expect(
      r({
        'low': {'value': 7.35, 'code': '[pH]'},
        'high': {'value': 7.45, 'code': '[pH]'},
      }),
      '7.35–7.45',
    );
  });

  test("the lab's flag, or outside the range written with it", () {
    final range = {'low': _q(3.5), 'high': _q(5.1)};
    for (final (flag, want) in [
      ('AA', LabFlag.critical),
      ('HH', LabFlag.critical),
      ('LL', LabFlag.critical),
      ('H', LabFlag.out),
      ('L', LabFlag.out),
      ('A', LabFlag.out),
      ('>', LabFlag.out),
    ]) {
      expect(
        labFlag(_obs(flag: flag, value: _q(4))),
        want,
        reason: flag,
      );
    }
    // In range, flagged normal: nothing. Outside it, flagged normal: out.
    expect(labFlag(_obs(flag: 'N', value: _q(4), range: range)), LabFlag.none);
    expect(labFlag(_obs(flag: 'N', value: _q(5.2), range: range)), LabFlag.out);
    expect(labFlag(_obs(value: _q(3.4), range: range)), LabFlag.out);
    // Another unit, or a comparator: not judged against the range.
    expect(
      labFlag(_obs(value: _q(118, 'g/L'), range: {'low': _q(13.5, 'g/dL')})),
      LabFlag.none,
    );
    expect(
      labFlag(
        _obs(
          value: {..._q(0.01), 'comparator': '<'},
          range: {'low': _q(1)},
        ),
      ),
      LabFlag.none,
    );
  });

  test('a report goes under its group, by LOINC or HL7 v2 category', () {
    DiagnosticReport r(String system, String code) =>
        DiagnosticReport.fromJson({
          'resourceType': 'DiagnosticReport',
          'status': 'final',
          'code': {'text': 'R'},
          'category': [
            {
              'coding': [
                {'system': system, 'code': code},
              ],
            },
          ],
        });
    const loinc = 'http://loinc.org';
    const v2 = 'http://terminology.hl7.org/CodeSystem/v2-0074';
    expect(studyKind(r(loinc, 'LP29684-5')), StudyKind.imaging);
    expect(studyKind(r(loinc, 'LP29708-2')), StudyKind.tracings);
    expect(studyKind(r(loinc, 'LP7839-6')), StudyKind.path);
    expect(studyKind(r(v2, 'RAD')), StudyKind.imaging);
    expect(studyKind(r(v2, 'EC')), StudyKind.tracings);
    expect(studyKind(r(v2, 'MB')), StudyKind.micro);
    expect(studyKind(r(v2, 'SP')), StudyKind.path);
    expect(studyKind(r(v2, 'LAB')), StudyKind.labs);
    // Unknown: never dropped.
    expect(studyKind(r(v2, 'PF')), StudyKind.other);
    expect(studyKind(r('http://example.org', 'x')), StudyKind.other);
  });
}
