import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/demo_patient.dart';
import 'package:scarab/core/routing/router.dart';
import 'package:scarab/features/chart/screens/not_built_screen.dart';
import 'package:scarab/features/chart/screens/overview_screen.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/providers/store_provider.dart';

import '../../../helpers/helpers.dart';

/// The chart of the fake patient (tool/demo_patient.py, from the-tinkering
/// visit-v44) at the prototype's three widths: phone, tablet, laptop.
void main() {
  const id = 'a8f59b39-fd98-51c1-98cc-09c3315fbad8';
  final l = lookupAppLocalizations(const Locale('en'));

  Future<void> open(
    WidgetTester tester,
    double width, {
    List<Resource>? seed,
    String patientId = id,
  }) async {
    tester.view.physicalSize = Size(width, 900) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final store = (await tester.runAsync(() async {
      if (seed != null) return memoryStore(seed: seed);
      final s = await memoryStore();
      await loadDemoPatient(
        s,
        File('assets/demo_patient.json').readAsStringSync(),
      );
      return s;
    }))!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [fhirStoreProvider.overrideWithValue(store)],
        child: MaterialApp.router(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: AppRouter().config(
            deepLinkBuilder: (_) => DeepLink.path('/patient/$patientId'),
          ),
        ),
      ),
    );
    for (var i = 0; i < 50; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(find.byType(OverviewScreen), findsOneWidget);
  }

  for (final (width, pane) in [
    (390.0, false),
    (820.0, false),
    (1440.0, true),
  ]) {
    testWidgets('the Overview of the fake patient at $width', (tester) async {
      await open(tester, width);

      expect(find.text('Ramírez, Jefferson'), findsOneWidget);
      expect(find.text(l.allergiesKnown(2)), findsOneWidget);
      for (final fact in [
        '${l.bannerNumber} 1205-306-K',
        '${l.bannerSex} Male',
        '${l.bannerGender} Man',
      ]) {
        expect(find.text(fact, findRichText: true), findsOneWidget);
      }

      // Active problems only, split as bumblebee records them; the two
      // resolved ones belong to History.
      expect(find.text(l.problemsAcute), findsOneWidget);
      expect(find.text('Left rib fractures 7–9, fall from roof'), findsOne);
      expect(find.text('Hypertension'), findsOneWidget);
      expect(find.text(l.problemSince('about 2018')), findsOneWidget);
      expect(find.text('Left wrist fracture'), findsNothing);
      // Each problem under its own group.
      double y(String text) => tester.getTopLeft(find.text(text)).dy;
      expect(
        [
          y(l.problemsAcute),
          y('Left rib fractures 7–9, fall from roof'),
          y(l.problemsChronic),
          y('Hypertension'),
        ],
        orderedEquals(
          [
            y(l.problemsAcute),
            y('Left rib fractures 7–9, fall from roof'),
            y(l.problemsChronic),
            y('Hypertension'),
          ]..sort(),
        ),
      );

      // The vitals as the prototype shows them.
      for (final cell in [
        '138/86',
        '92/58',
        '95 RA',
        '84 RA',
        '94 O₂',
        '36.9',
        '37.0',
        '9',
        '34',
        '128',
      ]) {
        expect(find.text(cell), findsOneWidget, reason: cell);
      }
      expect(find.text('97 O₂'), findsOneWidget);

      // The note pane is open where it fits beside the chart.
      expect(
        find.widgetWithText(Tab, l.tabIntervalHistory),
        pane ? findsOne : findsNothing,
      );
      expect(find.text(l.writeNote), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the allergies list each with its reactions', (tester) async {
    await open(tester, 1440);
    await tester.tap(find.text(l.allergiesKnown(2)));
    await tester.pumpAndSettle();
    expect(find.text('Penicillin'), findsOneWidget);
    expect(find.text('Hives, throat swelling · severe'), findsOneWidget);
    expect(find.text('Rash · mild'), findsOneWidget);
    expect(find.text(l.allergyRecorded('2024-07-02')), findsOneWidget);

    await tester.tap(find.text(l.allergiesViewAll));
    await tester.pumpAndSettle();
    expect(find.byType(NotBuiltScreen), findsOneWidget);
  });

  testWidgets('a page change and what was typed survive a resize', (
    tester,
  ) async {
    await open(tester, 1440);
    await tester.enterText(find.byType(TextField), 'Slept better.');
    await tester.tap(find.text(l.menuNotes));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(NotBuiltScreen),
        matching: find.text(l.menuNotes),
      ),
      findsOneWidget,
    );

    tester.view.physicalSize = const Size(820, 900) * 2;
    await tester.pumpAndSettle();
    expect(find.byType(NotBuiltScreen), findsOneWidget);
    expect(find.text('Slept better.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('what is shown and what is not', (tester) async {
    const pid = 'p1';
    Condition condition(
      String id,
      String status, {
      String? verification,
      String category = 'problem-list-item',
    }) =>
        buildCondition(
          id: id,
          patientId: pid,
          clinicalStatus: status,
          displayText: 'Problem $id',
        ).copyWith(
          category: [_code(_conditionCategory, category)],
          verificationStatus: verification == null
              ? null
              : _code(_conditionVerification, verification),
        );
    AllergyIntolerance allergy(String id, {String? status, String? code}) =>
        buildAllergy(id: id, patientId: pid, text: 'Allergy $id').copyWith(
          clinicalStatus: status == null
              ? null
              : _code(_allergyClinical, status),
          code: code == null
              ? null
              : CodeableConcept(
                  coding: [
                    Coding(
                      system: FhirUri('http://snomed.info/sct'),
                      code: FhirCode(code),
                    ),
                  ],
                  text: FhirString('Allergy $id'),
                ),
        );
    Observation spo2(
      String id,
      String at, {
      int? fio2,
      String loinc = '59408-5',
    }) => buildVitalSign(id: id, patientId: pid, effective: at, loinc: loinc)
        .copyWith(
          valueX: _pct(95),
          component: [
            if (fio2 != null)
              ObservationComponent(
                code: _code(_loinc, '3150-0'),
                valueX: _pct(fio2),
              ),
          ],
        );

    await open(
      tester,
      1440,
      patientId: pid,
      seed: [
        buildPatient(id: pid),
        condition('active', 'active'),
        condition('relapse', 'relapse', category: 'encounter-diagnosis'),
        condition('remission', 'remission', category: 'encounter-diagnosis'),
        condition('resolved', 'resolved'),
        condition('refuted', 'active', verification: 'refuted'),
        condition('error', 'active', verification: 'entered-in-error'),
        allergy('none', status: 'active', code: '716186003'),
        allergy('inactive', status: 'inactive'),
        spo2('air', '2026-12-01T08:00:00Z', fio2: 21),
        spo2('venturi', '2026-12-01T09:00:00Z', fio2: 40, loinc: '2708-6'),
        spo2('error', '2026-12-01T10:00:00Z').copyWith(
          status: ObservationStatus('entered-in-error'),
        ),
        buildVitalSign(
          id: 'temp',
          patientId: pid,
          effective: '2026-12-01T09:00:00Z',
          loinc: '8310-5',
        ).copyWith(
          valueX: Quantity(
            value: FhirDecimal(100.4),
            system: FhirUri('http://unitsofmeasure.org'),
            code: FhirCode('[degF]'),
          ),
        ),
      ],
    );

    for (final shown in ['Problem active', 'Problem relapse']) {
      expect(find.text(shown), findsOneWidget, reason: shown);
    }
    expect(
      find.text('Problem remission  ${l.problemRemission}', findRichText: true),
      findsOneWidget,
    );
    for (final hidden in [
      'Problem resolved',
      'Problem refuted',
      'Problem error',
    ]) {
      expect(find.text(hidden), findsNothing, reason: hidden);
    }
    // A relapse is acute; a problem in remission stays in Chronic.
    double y(Finder f) => tester.getTopLeft(f).dy;
    expect(
      y(find.text('Problem relapse')),
      lessThan(y(find.text(l.problemsChronic))),
    );
    expect(
      y(find.textContaining('Problem remission', findRichText: true)),
      greaterThan(y(find.text(l.problemsChronic))),
    );

    // "No known allergy" is not an allergy; an inactive one is not shown.
    expect(find.text(l.allergiesNone), findsOneWidget);

    expect(find.text('95 RA'), findsOneWidget);
    expect(find.text('95 O₂'), findsOneWidget);
    expect(find.text('100.4 °F'), findsOneWidget);
    expect(find.text('95'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

const _loinc = 'http://loinc.org';
const _conditionCategory =
    'http://terminology.hl7.org/CodeSystem/condition-category';
const _conditionVerification =
    'http://terminology.hl7.org/CodeSystem/condition-ver-status';
const _allergyClinical =
    'http://terminology.hl7.org/CodeSystem/allergyintolerance-clinical';

CodeableConcept _code(String system, String code) => CodeableConcept(
  coding: [Coding(system: FhirUri(system), code: FhirCode(code))],
);

Quantity _pct(int v) => Quantity(
  value: FhirDecimal(v),
  unit: FhirString('%'),
  system: FhirUri('http://unitsofmeasure.org'),
  code: FhirCode('%'),
);
