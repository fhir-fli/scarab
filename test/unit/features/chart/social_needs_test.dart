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
    // The domain's other question, answered with the tool's answer that is
    // not a need, so that this answer alone decides.
    const other = {
      '71802-3': ('96778-6', 'LA9-3'),
      '96778-6': ('71802-3', 'LA31993-1'),
      '88122-7': ('88123-5', 'LA28398-8'),
      '88123-5': ('88122-7', 'LA28398-8'),
    };
    for (final (d, question, code, expected) in [
      (NeedDomain.living, '71802-3', 'LA31993-1', no),
      (NeedDomain.living, '71802-3', 'LA31994-9', need),
      (NeedDomain.living, '71802-3', 'LA31995-6', need),
      for (final c in [
        'LA31996-4',
        'LA28580-1',
        'LA31997-2',
        'LA31998-0',
        'LA31999-8',
        'LA32000-4',
        'LA32001-2',
      ])
        (NeedDomain.living, '96778-6', c, need),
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
        await verdict(d, [
          answer('a', question, code: code),
          if (other[question] case (final q, final c)) answer('b', q, code: c),
        ]),
        expected,
        reason: '$question $code',
      );
    }
  });

  test('no need only when every question of the domain was answered', () async {
    expect(
      await verdict(NeedDomain.living, [
        answer('a', '71802-3', code: 'LA31993-1'),
      ]),
      isNull,
    );
    expect(
      await verdict(NeedDomain.food, [
        answer('a', '88122-7', absent: 'asked-declined'),
        answer('b', '88123-5', code: 'LA28398-8'),
      ]),
      isNull,
    );
  });

  test("another tool's answer to the same question decides nothing", () async {
    // PRAPARE asks 71802-3 and 93030-5 with its own answers; US Core
    // 6.1.0's Observation-PRAPARE-item-example-71802-3.json answers
    // LA30190-5, "I do not have housing".
    expect(
      await verdict(NeedDomain.living, [
        answer('a', '71802-3', code: 'LA30190-5'),
        answer('b', '96778-6', code: 'LA9-3'),
      ]),
      isNull,
    );
    expect(
      await verdict(NeedDomain.transport, [
        answer('a', '93030-5', code: 'LA30133-5'),
      ]),
      isNull,
    );
    // Nor is an answer outside the list on the choose-all question.
    expect(
      await verdict(NeedDomain.living, [
        answer('a', '71802-3', code: 'LA31993-1'),
        answer('b', '96778-6', code: 'LA30190-5'),
      ]),
      isNull,
    );
  });

  test('one screening: answers from an earlier day are not mixed in', () async {
    final n = await domain(NeedDomain.food, [
      answer('a', '88122-7', code: 'LA28397-0', day: '01'),
      answer('b', '88122-7', code: 'LA28398-8'),
      answer('c', '88123-5', code: 'LA28397-0', day: '03'),
    ]);
    // Only 88122-7 was asked on the 7th, the default day, Never true:
    // nothing decided.
    expect(n!.verdict, isNull);
    expect(n.answers.map((o) => o.id?.valueString), ['b']);
    final s = await domain(NeedDomain.safety, [
      answer('t', '95614-4', value: FhirInteger(12), day: '01'),
      for (final (i, q) in ['95618-5', '95617-7', '95616-9', '95615-1'].indexed)
        answer('h$i', q, code: 'LA6270-8'),
    ]);
    expect(s!.verdict, NeedVerdict.noNeed);
    expect(s.score, 4);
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
    // A need beside a declined question is the need.
    expect(
      await verdict(NeedDomain.food, [
        answer('a', '88122-7', absent: 'asked-declined'),
        answer('b', '88123-5', code: 'LA6729-3'),
      ]),
      NeedVerdict.need,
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

    test('the four answers stand over a recorded total', () async {
      final n = await domain(NeedDomain.safety, [
        ...hits([5, 5, 5, 5]),
        answer('t', '95614-4', value: FhirInteger(4)),
      ]);
      expect(n!.verdict, NeedVerdict.need);
      expect(n.score, 20);
      expect(n.scoreSoFar, isFalse);
      // Part answered, the total stands.
      final p = await domain(NeedDomain.safety, [
        ...hits([1, 1]),
        answer('t', '95614-4', value: FhirInteger(12)),
      ]);
      expect(p!.verdict, NeedVerdict.need);
      expect(p.score, 12);
      expect(p.scoreSoFar, isFalse);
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
          // The sum so far, marked as such.
          expect(n.score, scores.reduce((a, b) => a + b), reason: '$scores');
          expect(n.scoreSoFar, isTrue, reason: '$scores');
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

  test('one screening spans midnight and time zones', () async {
    Observation at(String id, String q, String code, String when) => answer(
      id,
      q,
      code: code,
    ).copyWith(effectiveX: FhirDateTime.fromString(when));
    // Two minutes apart, either side of midnight.
    expect(
      await verdict(NeedDomain.food, [
        at('a', '88122-7', 'LA28397-0', '2026-12-09T23:58:00-05:00'),
        at('b', '88123-5', 'LA28398-8', '2026-12-10T00:01:00-05:00'),
      ]),
      NeedVerdict.need,
    );
    // The later answer written with an earlier date in another zone.
    final n = await domain(NeedDomain.food, [
      at('a', '88122-7', 'LA28398-8', '2026-12-10T01:00:00Z'),
      at('b', '88123-5', 'LA28397-0', '2026-12-09T22:00:00-05:00'),
    ]);
    expect(n!.verdict, NeedVerdict.need);
    expect(n.answers, hasLength(2));
    // A day and more apart: not one screening.
    expect(
      await verdict(NeedDomain.food, [
        at('a', '88122-7', 'LA28397-0', '2026-12-08T23:00:00Z'),
        at('b', '88123-5', 'LA28398-8', '2026-12-10T00:00:00Z'),
      ]),
      isNull,
    );
  });

  test('a record that only groups answers is not an answer', () async {
    final group = Observation(
      id: FhirString('g'),
      status: ObservationStatus('final'),
      code: CodeableConcept(
        coding: [Coding(system: FhirUri(loinc), code: FhirCode('96778-6'))],
      ),
      subject: Reference(reference: FhirString('Patient/$pid')),
      effectiveX: FhirDateTime.fromString('2026-12-07'),
      hasMember: [Reference(reference: FhirString('Observation/b'))],
    );
    final n = await domain(NeedDomain.living, [
      answer('a', '71802-3', code: 'LA31993-1'),
      group,
      answer('b', '96778-6', code: 'LA9-3'),
    ]);
    expect(n!.verdict, NeedVerdict.noNeed);
    expect(n.answers.map((o) => o.id?.valueString), ['a', 'b']);
  });

  test('a social need in remission is in History, off the problems', () async {
    final store = await memoryStore(
      seed: [
        for (final status in ['active', 'remission'])
          Condition(
            id: FhirString(status),
            subject: Reference(reference: FhirString('Patient/$pid')),
            code: CodeableConcept(text: FhirString(status)),
            clinicalStatus: CodeableConcept(
              coding: [
                Coding(
                  system: FhirUri(
                    'http://terminology.hl7.org/CodeSystem/condition-clinical',
                  ),
                  code: FhirCode(status),
                ),
              ],
            ),
            category: [
              CodeableConcept(
                coding: [
                  Coding(
                    system: FhirUri(
                      'http://hl7.org/fhir/us/core/CodeSystem/us-core-category',
                    ),
                    code: FhirCode('sdoh'),
                  ),
                ],
              ),
            ],
          ),
      ],
    );
    final c = createContainer(
      overrides: [fhirStoreProvider.overrideWithValue(store)],
    );
    final problems = await c.read(problemsProvider(pid).future);
    expect([...problems.acute, ...problems.chronic], isEmpty);
    final history = await c.read(historyProvider(pid).future);
    expect(history.past.map((p) => p.id?.valueString), ['remission']);
    final needs = await c.read(socialNeedsProvider(pid).future);
    expect(needs.other.map((p) => p.id?.valueString), ['active']);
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
