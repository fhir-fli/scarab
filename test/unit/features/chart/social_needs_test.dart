import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/shared/providers/store_provider.dart';

import '../../../helpers/helpers.dart';

/// The AHC screening tool's scoring, answer by answer: the underlined
/// answers (CMS, "AHC HRSN Screening Tool Core Questions", pages 3–5) are
/// a need, the others are not, and safety is a need from a HITS score of
/// 11.
void main() {
  const pid = 'p1';
  const loinc = 'http://loinc.org';

  Observation answer(
    String id,
    String question, {
    String? code,
    String? text,
    String? absent,
    String absentSystem =
        'http://terminology.hl7.org/CodeSystem/data-absent-reason',
    String day = '07',
    ValueXObservation? value,
  }) => Observation(
    id: FhirString(id),
    status: ObservationStatus('final'),
    code: CodeableConcept(
      coding: [Coding(system: FhirUri(loinc), code: FhirCode(question))],
    ),
    subject: Reference(reference: FhirString('Patient/$pid')),
    effectiveX: FhirDateTime.fromString('2026-12-$day'),
    valueX:
        value ??
        (code == null && text == null
            ? null
            : CodeableConcept(
                coding: code == null
                    ? null
                    : [Coding(system: FhirUri(loinc), code: FhirCode(code))],
                text: text == null ? null : FhirString(text),
              )),
    dataAbsentReason: absent == null
        ? null
        : CodeableConcept(
            coding: [
              Coding(system: FhirUri(absentSystem), code: FhirCode(absent)),
            ],
          ),
  );

  Future<SocialNeed?> domain(NeedDomain d, List<Observation> answers) async {
    final store = await memoryStore(seed: answers);
    final c = createContainer(
      overrides: [fhirStoreProvider.overrideWithValue(store)],
    );
    return (await c.read(socialNeedsProvider(pid).future)).domains[d];
  }

  Future<NeedVerdict?> verdict(NeedDomain d, List<Observation> a) async =>
      (await domain(d, a))!.verdict;

  test('each answer of each question, as the tool underlines it', () async {
    const need = NeedVerdict.need;
    const no = NeedVerdict.noNeed;
    for (final (d, question, code, expected) in [
      (NeedDomain.living, '71802-3', 'LA31993-1', no),
      (NeedDomain.living, '71802-3', 'LA31994-9', need),
      (NeedDomain.living, '71802-3', 'LA31995-6', need),
      (NeedDomain.living, '96778-6', 'LA31996-4', need),
      (NeedDomain.living, '96778-6', 'LA9-3', no),
      (NeedDomain.food, '88122-7', 'LA28397-0', need),
      (NeedDomain.food, '88122-7', 'LA6729-3', need),
      (NeedDomain.food, '88122-7', 'LA28398-8', no),
      (NeedDomain.food, '88123-5', 'LA28397-0', need),
      (NeedDomain.food, '88123-5', 'LA6729-3', need),
      (NeedDomain.food, '88123-5', 'LA28398-8', no),
      (NeedDomain.transport, '93030-5', 'LA33-6', need),
      (NeedDomain.transport, '93030-5', 'LA32-8', no),
      (NeedDomain.utilities, '96779-4', 'LA33-6', need),
      (NeedDomain.utilities, '96779-4', 'LA32002-0', need),
      (NeedDomain.utilities, '96779-4', 'LA32-8', no),
    ]) {
      expect(
        await verdict(d, [answer('a', question, code: code)]),
        expected,
        reason: '$question $code',
      );
    }
  });

  test('a need in one question of a domain is the need', () async {
    expect(
      await verdict(NeedDomain.food, [
        answer('a', '88122-7', code: 'LA28398-8'),
        answer('b', '88123-5', code: 'LA6729-3'),
      ]),
      NeedVerdict.need,
    );
  });

  test('the newest answer stands', () async {
    expect(
      await verdict(NeedDomain.transport, [
        answer('a', '93030-5', code: 'LA33-6', day: '06'),
        answer('b', '93030-5', code: 'LA32-8', day: '08'),
      ]),
      NeedVerdict.noNeed,
    );
  });

  test('declined, and other reasons for no answer', () async {
    expect(
      await verdict(NeedDomain.transport, [
        answer('a', '93030-5', absent: 'asked-declined'),
      ]),
      NeedVerdict.declined,
    );
    // Not knowing is not declining; nor is the code from another system.
    expect(
      await verdict(NeedDomain.transport, [
        answer('a', '93030-5', absent: 'asked-unknown'),
      ]),
      isNull,
    );
    expect(
      await verdict(NeedDomain.transport, [
        answer('a', '93030-5', absent: 'asked-declined', absentSystem: 'x'),
      ]),
      isNull,
    );
    // An answer given beside a declined one decides.
    expect(
      await verdict(NeedDomain.food, [
        answer('a', '88122-7', absent: 'asked-declined'),
        answer('b', '88123-5', code: 'LA28398-8'),
      ]),
      NeedVerdict.noNeed,
    );
  });

  test('words alone decide nothing', () async {
    expect(
      await verdict(NeedDomain.food, [answer('a', '88122-7', text: 'Often')]),
      isNull,
    );
    expect(
      await verdict(NeedDomain.food, [
        answer('a', '88122-7', text: 'Often'),
        answer('b', '88123-5', code: 'LA28398-8'),
      ]),
      isNull,
    );
    expect(
      await verdict(NeedDomain.food, [
        answer('a', '88122-7', text: 'Often'),
        answer('b', '88123-5', code: 'LA6729-3'),
      ]),
      NeedVerdict.need,
    );
  });

  group('safety', () {
    const items = ['95618-5', '95617-7', '95616-9', '95615-1'];
    const points = {
      1: 'LA6270-8',
      2: 'LA10066-1',
      3: 'LA10082-8',
      4: 'LA16644-9',
      5: 'LA6482-9',
    };
    List<Observation> hits(List<int> scores) => [
      for (final (i, n) in scores.indexed)
        answer('h$i', items[i], code: points[n]),
    ];

    test('the total, 11 or more', () async {
      for (final (total, expected) in [
        (10, NeedVerdict.noNeed),
        (11, NeedVerdict.need),
      ]) {
        final n = await domain(NeedDomain.safety, [
          answer('t', '95614-4', value: FhirInteger(total)),
        ]);
        expect(n!.verdict, expected, reason: '$total');
        expect(n.score, total);
      }
      final q = await domain(NeedDomain.safety, [
        answer(
          't',
          '95614-4',
          value: Quantity(value: FhirDecimal(11)),
        ),
      ]);
      expect(q!.verdict, NeedVerdict.need);
    });

    test('the total stands over the answers', () async {
      final n = await domain(NeedDomain.safety, [
        ...hits([5, 5, 5, 5]),
        answer('t', '95614-4', value: FhirInteger(4)),
      ]);
      expect(n!.verdict, NeedVerdict.noNeed);
      expect(n.score, 4);
    });

    test('the sum of the four answers', () async {
      for (final (scores, expected) in [
        ([1, 2, 3, 4], NeedVerdict.noNeed),
        ([2, 2, 3, 4], NeedVerdict.need),
      ]) {
        final n = await domain(NeedDomain.safety, hits(scores));
        expect(n!.verdict, expected, reason: '$scores');
        expect(n.score, scores.reduce((a, b) => a + b));
      }
    });

    test(
      'part answered: decided only when the rest cannot change it',
      () async {
        for (final (scores, expected) in [
          // 3 + 5 for the one left: 8.
          ([1, 1, 1], NeedVerdict.noNeed),
          // 5 + 5 for the one left: 10.
          ([1, 2, 2], NeedVerdict.noNeed),
          // 6 + 5: could reach 11.
          ([2, 2, 2], null),
          // 11 already.
          ([5, 5, 1], NeedVerdict.need),
          // 1 + 10 for the two left: 11.
          ([1], null),
        ]) {
          final n = await domain(NeedDomain.safety, hits(scores));
          expect(n!.verdict, expected, reason: '$scores');
          expect(n.score, isNull, reason: '$scores');
        }
      },
    );

    test('declined', () async {
      expect(
        await verdict(NeedDomain.safety, [
          for (final i in items) answer(i, i, absent: 'asked-declined'),
        ]),
        NeedVerdict.declined,
      );
    });
  });

  test('a domain not asked is absent; a question outside the tool is '
      'not one of its answers', () async {
    final store = await memoryStore(
      seed: [
        answer('a', '93030-5', code: 'LA33-6'),
        answer('b', '72166-2'),
      ],
    );
    final c = createContainer(
      overrides: [fhirStoreProvider.overrideWithValue(store)],
    );
    final needs = await c.read(socialNeedsProvider(pid).future);
    expect(needs.domains.keys, [NeedDomain.transport]);
    expect(needs.domains[NeedDomain.transport]!.answers, hasLength(1));
  });
}
