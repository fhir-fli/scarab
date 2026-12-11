import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/shared/providers/store_provider.dart';

import '../../../helpers/helpers.dart';

/// The Social needs card reads the clinician's call on each area: an SDOHCC
/// Observation Assessment (HL7 SDOH Clinical Care 2.3.0) about the area's
/// SNOMED CT finding, true for a need, false for none.
void main() {
  const pid = 'p1';
  const sct = 'http://snomed.info/sct';
  const absent = 'http://terminology.hl7.org/CodeSystem/data-absent-reason';

  Observation assessed(
    String id,
    NeedDomain area, {
    bool? need,
    String? reason,
    String reasonSystem = absent,
    String when = '2026-12-07',
    String? finding,
    String status = 'final',
  }) => Observation(
    id: FhirString(id),
    status: ObservationStatus(status),
    code: CodeableConcept(
      coding: [
        Coding(
          system: FhirUri(sct),
          code: FhirCode(finding ?? needFinding[area]),
        ),
      ],
    ),
    subject: Reference(reference: FhirString('Patient/$pid')),
    effectiveX: FhirDateTime.fromString(when),
    valueX: need == null ? null : FhirBoolean(need),
    dataAbsentReason: reason == null
        ? null
        : CodeableConcept(
            coding: [
              Coding(system: FhirUri(reasonSystem), code: FhirCode(reason)),
            ],
          ),
  );

  Future<SocialNeeds> read(List<Resource> seed) async {
    final store = await memoryStore(seed: seed);
    final c = createContainer(
      overrides: [fhirStoreProvider.overrideWithValue(store)],
    );
    return c.read(socialNeedsProvider(pid).future);
  }

  Future<NeedVerdict?> verdict(List<Observation> seed, NeedDomain d) async =>
      (await read(seed)).domains[d]!.verdict;

  test('true is a need, false none, in every area', () async {
    for (final area in NeedDomain.values) {
      expect(
        await verdict([assessed('a', area, need: true)], area),
        NeedVerdict.need,
        reason: area.name,
      );
      expect(
        await verdict([assessed('a', area, need: false)], area),
        NeedVerdict.noNeed,
        reason: area.name,
      );
    }
  });

  test('declined is asked-declined; a record with no call is none', () async {
    const a = NeedDomain.food;
    expect(
      await verdict([assessed('a', a, reason: 'asked-declined')], a),
      NeedVerdict.declined,
    );
    for (final none in [
      assessed('n', a, reason: 'unknown'),
      assessed('n', a, reason: 'asked-declined', reasonSystem: 'urn:x'),
      assessed('n', a),
    ]) {
      expect((await read([none])).domains[a], isNull);
      // The call before it stands.
      expect(
        await verdict([
          assessed('old', a, need: true, when: '2026-12-01'),
          none,
        ], a),
        NeedVerdict.need,
      );
    }
  });

  test('the newest call stands; for the same time, the last stored', () async {
    const a = NeedDomain.transport;
    expect(
      await verdict([
        assessed('old', a, need: true, when: '2026-12-01'),
        assessed('new', a, need: false),
      ], a),
      NeedVerdict.noNeed,
    );
    Observation stored(Observation o, String at) =>
        o.copyWith(meta: FhirMeta(lastUpdated: FhirInstant.fromString(at)));
    expect(
      await verdict([
        stored(assessed('b', a, need: true), '2026-12-07T10:00:00Z'),
        stored(assessed('a', a, need: false), '2026-12-07T11:00:00Z'),
      ], a),
      NeedVerdict.noNeed,
    );
  });

  test('an area not assessed is absent; a withdrawn call is none', () async {
    final needs = await read([
      assessed('a', NeedDomain.safety, need: true),
      assessed('b', NeedDomain.food, need: true, status: 'entered-in-error'),
      assessed('c', NeedDomain.living, need: true, finding: '160695008'),
    ]);
    expect(needs.domains.keys, [NeedDomain.safety]);
  });

  test(
    'a social need recorded from an assessment belongs to its area',
    () async {
      Condition need(String id, String from) => Condition(
        id: FhirString(id),
        subject: Reference(reference: FhirString('Patient/$pid')),
        code: CodeableConcept(text: FhirString(id)),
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
        evidence: [
          ConditionEvidence(
            detail: [Reference(reference: FhirString('Observation/$from'))],
          ),
        ],
      );
      final needs = await read([
        assessed('old', NeedDomain.transport, need: true, when: '2026-12-01'),
        assessed('new', NeedDomain.transport, need: true),
        need('No way home', 'old'),
        need('Mould', 'elsewhere'),
      ]);
      final t = needs.domains[NeedDomain.transport]!;
      expect(t.assessment.id?.valueString, 'new');
      expect(t.concerns.map((c) => c.code?.text?.valueString), ['No way home']);
      expect(needs.other.map((c) => c.code?.text?.valueString), ['Mould']);
      // The newest says No need or Declined, the need recorded before
      // still current: its own row, never hidden.
      for (final now in [
        assessed('new', NeedDomain.transport, need: false),
        assessed('new', NeedDomain.transport, reason: 'asked-declined'),
      ]) {
        final later = await read([
          assessed('old', NeedDomain.transport, need: true, when: '2026-12-01'),
          now,
          need('No way home', 'old'),
        ]);
        expect(later.domains[NeedDomain.transport]!.concerns, isEmpty);
        expect(later.other.map((c) => c.code?.text?.valueString), [
          'No way home',
        ]);
      }
    },
  );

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
}
