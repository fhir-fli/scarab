import 'dart:io';
import 'dart:typed_data';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/patient_facts.dart';
import 'package:scarab/features/patient_list_hub/widgets/cell_measurer.dart';

import '../../../helpers/kerning_corpus.dart';

const _styles = [
  TextStyle(fontFamily: 'Roboto', fontSize: 14, letterSpacing: 0.25),
  TextStyle(fontFamily: 'Roboto', fontSize: 16, letterSpacing: 0.5),
  TextStyle(
    fontFamily: 'Roboto',
    fontSize: 14,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.1,
  ),
];

void main() {
  setUpAll(() async {
    final fonts =
        '${Platform.environment['FLUTTER_ROOT']}'
        '/bin/cache/artifacts/material_fonts';
    final roboto = FontLoader('Roboto');
    for (final w in ['Regular', 'Medium']) {
      roboto.addFont(
        File('$fonts/Roboto-$w.ttf').readAsBytes().then(ByteData.sublistView),
      );
    }
    await roboto.load();
  });

  CellMeasurer measurer(TextStyle body, Object depends) => CellMeasurer.of(
    body: body,
    scaler: TextScaler.noScaling,
    direction: TextDirection.ltr,
    depends: depends,
  );

  test('the estimate is the laid-out width, in every style, for every '
      'name, place and date', () {
    for (final (i, body) in _styles.indexed) {
      final m = measurer(body, 'estimate $i');
      for (final s in kerningCorpus) {
        expect(
          m.estimate(TextSpan(text: s)),
          moreOrLessEquals(m.exact(TextSpan(text: s)), epsilon: 0.01),
          reason: '"$s" in style $i',
        );
      }
    }
  });

  test('a cell of two styles and two lines is estimated as laid out', () {
    final m = measurer(_styles[0], 'mixed');
    final span = TextSpan(
      children: [
        const TextSpan(text: 'Robert Fortt'),
        TextSpan(text: ' (Ti Tony)', style: _styles[2]),
        const TextSpan(text: '\nPort-au-Prince, Avertt'),
      ],
    );
    expect(m.estimate(span), moreOrLessEquals(m.exact(span), epsilon: 0.01));
  });

  // The measurer finds a style's widths by the styles' identity; a style
  // made anew for each cell, equal to the last, must still be measured as
  // laid out, past the most styles it keeps (it then starts again).
  test('a style made anew for every cell is estimated as laid out, past '
      'the most styles kept', () {
    final m = measurer(_styles[0], 'fresh styles');
    for (var i = 0; i < 600; i++) {
      final own = i.isEven
          ? _styles[2].copyWith(color: const Color(0xFF000000))
          : _styles[1].copyWith();
      final span = TextSpan(
        children: [
          const TextSpan(text: 'Robert '),
          TextSpan(text: 'Fortt $i', style: own),
        ],
      );
      expect(
        m.estimate(span),
        moreOrLessEquals(m.exact(span), epsilon: 0.01),
        reason: 'cell $i',
      );
    }
  });

  // The style a span is measured in is its parent's merged with its own;
  // the same own style under two parents is two styles.
  test('a span with no style of its own, two levels down, is measured in '
      'the style it inherits', () {
    final m = measurer(_styles[0], 'nested');
    for (final outer in [_styles[1], _styles[2]]) {
      final span = TextSpan(
        children: [
          TextSpan(
            style: outer,
            children: const [
              TextSpan(children: [TextSpan(text: 'Lakwo-Oryema')]),
            ],
          ),
        ],
      );
      expect(
        m.estimate(span),
        moreOrLessEquals(m.exact(span), epsilon: 0.01),
        reason: '$outer',
      );
    }
  });

  test('a pair across spans that differ only in colour counts, as the '
      'shaper joins them', () {
    final m = measurer(_styles[0], 'colour');
    final span = TextSpan(
      children: [
        const TextSpan(text: 'Fort r'),
        TextSpan(
          text: 't Hartt',
          style: _styles[0].copyWith(color: const Color(0xFF777777)),
        ),
      ],
    );
    expect(m.estimate(span), moreOrLessEquals(m.exact(span), epsilon: 0.01));
  });

  test('a column is as wide as laying out every cell finds', () {
    final m = measurer(_styles[0], 'widest');
    final hits = [
      for (final (i, s) in kerningCorpus.indexed)
        SearchHit(
          PatientFacts.of(
            Patient(
              id: 'p$i'.toFhirString,
              name: [HumanName(text: s.toFhirString)],
            ),
          ),
        ),
    ];
    InlineSpan cell(PatientFacts p) => TextSpan(text: p.name);
    final every = [
      for (final h in hits) m.exact(cell(h.patient)),
    ].reduce((a, b) => a > b ? a : b);
    final found = m.widest(hits, const {}, 'name', (_) => 'name', cell);
    expect(found, greaterThanOrEqualTo(every));
    expect(found, lessThanOrEqualTo(every + CellMeasurer.slack));
  });

  test('the widest cell is found when its letters alone add up to less '
      "than another's", () {
    // In Roboto 14: "Yaya Tow" sets its letters closer, "Fort Fortt"
    // further apart. By letters alone Yaya Tow is wider (62.6 against
    // 60.6 px); laid out, Fort Fortt is (61.0 against 60.9).
    final m = measurer(_styles[0], 'letters alone');
    final hits = [
      for (final (i, s) in [
        'Yaya Tow',
        'Fort Fortt',
        'Jacmel',
        'Hinche',
      ].indexed)
        SearchHit(
          PatientFacts.of(
            Patient(
              id: 'q$i'.toFhirString,
              name: [HumanName(text: s.toFhirString)],
            ),
          ),
        ),
    ];
    InlineSpan cell(PatientFacts p) => TextSpan(text: p.name);
    expect(
      m.widest(hits, const {}, 'name', (_) => 'name', cell).ceilToDouble(),
      greaterThanOrEqualTo(m.exact(const TextSpan(text: 'Fort Fortt'))),
    );
  });

  test('the same settings on a later redraw keep what was measured', () {
    final a = measurer(_styles[0], ('en', DateTime(2026, 12, 24)));
    final b = measurer(_styles[0], ('en', DateTime(2026, 12, 24)));
    expect(identical(a, b), isTrue);
    final c = measurer(_styles[0], ('en', DateTime(2026, 12, 25)));
    expect(identical(a, c), isFalse);
  });
}
