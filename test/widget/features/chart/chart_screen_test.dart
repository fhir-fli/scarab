import 'dart:convert';
import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/demo_patient.dart';
import 'package:scarab/core/routing/router.dart';
import 'package:scarab/features/chart/screens/history_screen.dart';
import 'package:scarab/features/chart/screens/medicines_screen.dart';
import 'package:scarab/features/chart/screens/not_built_screen.dart';
import 'package:scarab/features/chart/screens/notes_screen.dart';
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
    String page = 'overview',
    double height = 900,
  }) async {
    tester.view.physicalSize = Size(width, height) * 2;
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
            deepLinkBuilder: (_) => DeepLink.path('/patient/$patientId/$page'),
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
    expect(
      find.byType(
        const {
          'overview': OverviewScreen,
          'history': HistoryScreen,
          'meds': MedicinesScreen,
          'notes': NotesScreen,
        }[page.split('?').first]!,
      ),
      findsOneWidget,
    );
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
    await tester.tap(find.text(l.menuOrders));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(NotBuiltScreen),
        matching: find.text(l.menuOrders),
      ),
      findsOneWidget,
    );

    tester.view.physicalSize = const Size(820, 900) * 2;
    await tester.pumpAndSettle();
    expect(find.byType(NotBuiltScreen), findsOneWidget);
    expect(find.text('Slept better.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final width in [390.0, 820.0, 1440.0]) {
    testWidgets('the History of the fake patient at $width', (tester) async {
      await open(tester, width, page: 'history');
      double y(String text) => tester.getTopLeft(find.text(text).first).dy;

      // Acute and Chronic are the Overview's problems; Past is what is over,
      // newest first, by year.
      expect(
        [
          l.problemsAcute,
          'Left rib fractures 7–9, fall from roof',
          l.problemsChronic,
          'Hypertension',
          l.problemsPast,
          'Community-acquired pneumonia',
          'Left wrist fracture',
        ].map(y).toList(),
        orderedEquals(
          [
            l.problemsAcute,
            'Left rib fractures 7–9, fall from roof',
            l.problemsChronic,
            'Hypertension',
            l.problemsPast,
            'Community-acquired pneumonia',
            'Left wrist fracture',
          ].map(y).toList()..sort(),
        ),
      );
      expect(find.text('2019'), findsOneWidget);
      expect(find.text('2015'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text(l.socialSex),
        200,
        scrollable: find
            .descendant(
              of: find.byType(HistoryScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      for (final shown in [
        'Mother',
        'Type 2 diabetes',
        l.familyLivingAge('70'),
        'Father',
        'Hypertension; ${l.familyConditionAt('Myocardial infarction', '58')}',
        l.familyDiedAt('64'),
        'Former smoker, quit 2016, about 10 pack-years',
        '2–3 beers on weekends',
        'None',
        'Roofer',
      ]) {
        expect(find.text(shown), findsOneWidget, reason: shown);
      }
      // Sexual history was never asked.
      expect(find.text(l.historyNotAsked), findsOneWidget);
      expect(
        tester.getTopLeft(find.text(l.historyNotAsked)).dy,
        tester.getTopLeft(find.text(l.socialSex)).dy,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('what History shows and what it does not', (tester) async {
    const pid = 'p1';
    Condition condition(String id, String status, {String? verification}) =>
        buildCondition(
          id: id,
          patientId: pid,
          clinicalStatus: status,
          displayText: 'Problem $id',
        ).copyWith(
          category: [_code(_conditionCategory, 'problem-list-item')],
          verificationStatus: verification == null
              ? null
              : _code(_conditionVerification, verification),
        );
    Observation social(
      String id,
      String loinc,
      String at,
      String text, {
      String status = 'final',
    }) =>
        buildVitalSign(
          id: id,
          patientId: pid,
          effective: at,
          category: 'social-history',
          loinc: loinc,
          display: 'Item $id',
        ).copyWith(
          status: ObservationStatus(status),
          valueX: CodeableConcept(text: FhirString(text)),
        );
    FamilyMemberHistory relative(
      String name, {
      String? code,
      String status = 'completed',
      String? absent,
      List<FamilyMemberHistoryCondition>? conditions,
    }) => FamilyMemberHistory(
      status: FamilyHistoryStatus(status),
      patient: Reference(reference: FhirString('Patient/$pid')),
      relationship: CodeableConcept(
        coding: code == null
            ? null
            : [Coding(system: FhirUri(_roleCode), code: FhirCode(code))],
        text: FhirString(name),
      ),
      dataAbsentReason: absent == null
          ? null
          : CodeableConcept(text: FhirString(absent)),
      condition: conditions,
    );
    await open(
      tester,
      390,
      // Tall enough to show the whole page at once.
      height: 2400,
      patientId: pid,
      page: 'history',
      seed: [
        buildPatient(id: pid),
        condition('resolved', 'resolved').copyWith(onsetX: _age(30, 'a')),
        condition(
          'inactive',
          'inactive',
        ).copyWith(onsetX: FhirDateTime.fromString('2019-03-04T10:00:00Z')),
        condition('remission', 'remission'),
        condition('refuted', 'resolved', verification: 'refuted'),
        relative(
          'Aunt',
          status: 'partial',
          absent: 'Subject unknown',
        ).copyWith(deceasedX: FhirBoolean(true)),
        // A mother entered in error is no mother: still not asked.
        relative('mother', code: 'MTH', status: 'entered-in-error'),
        // A father typed, not coded: the Father row, once.
        relative(
          'father',
          conditions: [
            FamilyMemberHistoryCondition(
              code: CodeableConcept(text: FhirString('Asthma')),
              onsetX: _age(6, 'mo', unit: 'mo'),
            ),
          ],
        ),
        relative('Uncle', status: 'health-unknown'),
        relative('Sister').copyWith(ageX: _age(40, 'a')),
        social('old', '72166-2', '2020-01-01', 'Current every day smoker'),
        social('new', '72166-2', '2026-12-01', 'Former smoker'),
        social(
          'error',
          '11331-6',
          '2026-12-02',
          'Wrong patient',
          status: 'entered-in-error',
        ),
        social('housing', '71802-3', '2026-12-01', 'Tent'),
        // An IPS-style record: no category, no value, a reason instead.
        social('sex', '11351-4', '2026-12-01', '').copyWith(
          category: [],
          valueX: null,
          dataAbsentReason: CodeableConcept(
            text: FhirString('Asked but declined'),
          ),
        ),
        social(
          'long',
          '88122-7',
          '2026-12-01',
          '',
        ).copyWith(
          code: CodeableConcept(
            text: FhirString(
              'Within the past 12 months we worried whether our food would '
              'run out before we got money to buy more',
            ),
          ),
          valueX: Range(low: _age(1, 'a'), high: _age(2, 'a')),
        ),
        buildVitalSign(
          id: 'drinks',
          patientId: pid,
          effective: '2026-12-01',
          category: 'social-history',
          loinc: '74013-4',
        ).copyWith(
          valueX: Quantity(
            value: FhirDecimal(2),
            system: FhirUri('http://unitsofmeasure.org'),
            code: FhirCode('{wine glasses}/d'),
          ),
        ),
      ],
    );

    expect(find.text('Problem resolved'), findsOneWidget);
    expect(find.text(l.atAge('30')), findsOneWidget);
    // Past shows the year only.
    expect(find.text('Problem inactive'), findsOneWidget);
    expect(find.text('2019'), findsOneWidget);
    expect(find.text('Problem refuted'), findsNothing);
    // Remission stays in Chronic, above Past.
    expect(
      tester
          .getTopLeft(
            find.textContaining('Problem remission', findRichText: true),
          )
          .dy,
      lessThan(tester.getTopLeft(find.text(l.problemsPast)).dy),
    );
    // No acute problem: the group says so. So does the sister, asked with
    // nothing found.
    expect(find.text(l.historyNone), findsNWidgets(2));

    // The mother entered in error: not asked. The typed father: one row,
    // his age at onset in months, not years.
    expect(find.text(l.historyMother), findsOneWidget);
    expect(find.text(l.historyFather), findsOneWidget);
    expect(find.text('father'), findsNothing);
    expect(find.text(l.familyConditionAt('Asthma', '6 mo')), findsOneWidget);
    // The aunt: asked, not known, died. The uncle: health unknown. The
    // sister: an age, and nothing said about living.
    expect(find.text('Subject unknown'), findsOneWidget);
    expect(find.text(l.familyDied), findsOneWidget);
    expect(find.text(l.historyUnknown), findsOneWidget);
    expect(find.text(l.familyAge(l.ageYears('40'))), findsOneWidget);
    expect(find.text(l.familyLivingAge(l.ageYears('40'))), findsNothing);

    // The newest tobacco answer; the erroneous alcohol one is not an answer,
    // the drinks a day are; a declined question says so; other social
    // history follows.
    expect(find.text('Former smoker'), findsOneWidget);
    expect(find.text('Current every day smoker'), findsNothing);
    expect(find.text('Wrong patient'), findsNothing);
    expect(find.text('2 wine glasses/d'), findsOneWidget);
    expect(find.text('Asked but declined'), findsOneWidget);
    expect(find.text('Tent'), findsOneWidget);
    expect(find.text('1–2 a'), findsOneWidget);
    // Mother, other drugs, occupation.
    expect(find.text(l.historyNotAsked), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });

  for (final width in [390.0, 820.0, 1440.0]) {
    testWidgets('the Medicines of the fake patient at $width', (tester) async {
      await open(tester, width, page: 'meds', height: 1600);
      // Times as this device shows them (the records are at -06:00).
      String at(String t) {
        final d = DateTime.parse(t).toLocal();
        return [
          DateFormat.MMMd('en').format(d),
          DateFormat.Hm('en').format(d),
        ].join(' ');
      }

      for (final name in [
        'paracetamol – tablet',
        'paracetamol – injection',
        'morphine – injection',
        'enoxaparin – injection',
        'amlodipine – tablet',
        'senna – tablet',
        'ibuprofen – tablet',
      ]) {
        expect(find.text(name), findsOneWidget, reason: name);
      }
      for (final line in [
        '${l.medDose} 1 g – oral – every 6 hours',
        [
          '${l.medDose} 2.5 mg – intravenous',
          l.medAsNeeded('every 2 hours'),
        ].join(' – '),
        '${l.medDose} 15 mg – oral – at night',
        '${l.medDose} 400 mg – oral – ${l.medWhenRequired}',
      ]) {
        expect(
          find.text(line, findRichText: true),
          findsOneWidget,
          reason: line,
        );
      }
      expect(find.text(l.medFor('rib fracture pain')), findsNWidgets(2));
      // Started here: the day of the first dose here; none for the held one.
      final wide = width >= 600;
      String day(String d) => wide ? d : l.medSince(d);
      // The first doses here, as this device's days.
      final starts = <String, int>{};
      for (final t in [
        '2026-12-06T12:00:00-06:00',
        '2026-12-07T23:10:00-06:00',
        '2026-12-06T11:00:00-06:00',
        '2026-12-07T09:00:00-06:00',
        '2026-12-07T09:00:00-06:00',
        '2026-12-08T22:00:00-06:00',
      ]) {
        final d = DateFormat.MMMd('en').format(DateTime.parse(t).toLocal());
        starts[d] = (starts[d] ?? 0) + 1;
      }
      for (final MapEntry(:key, :value) in starts.entries) {
        expect(find.text(day(key)), findsNWidgets(value), reason: key);
      }
      for (final head in [
        l.medColMedicine,
        l.medColStatus,
        l.medColStarted,
        l.medColLastGiven,
      ]) {
        expect(find.text(head), wide ? findsOneWidget : findsNothing);
      }
      // Held is drawn out with a tint; active is not.
      Color? tint(String text) =>
          (tester
                      .widget<Container>(
                        find
                            .ancestor(
                              of: find.text(text),
                              matching: find.byType(Container),
                            )
                            .first,
                      )
                      .decoration
                  as BoxDecoration?)
              ?.color;
      expect(tint(l.medStatus('onhold')), isNotNull);
      expect(tint(l.medStatus('active')), isNull);
      expect(find.text(l.medStatus('onhold')), findsOneWidget);
      expect(find.text(l.medStatus('active')), findsNWidgets(6));
      String part(String s) => wide ? s : ' · $s';
      expect(find.text(part(l.medFromHomeContinued)), findsOneWidget);
      expect(find.text(part(l.medFromHome)), findsOneWidget);
      expect(find.text(part(l.medStartedHere)), findsNWidgets(5));
      expect(
        find.text(
          wide
              ? 'on enoxaparin; restart when enoxaparin stops'
              : ' · on enoxaparin; restart when enoxaparin stops',
        ),
        findsOneWidget,
      );
      // Last given: the newest given dose of each; none for the rest.
      for (final t in [
        '2026-12-08T12:00:00-06:00',
        '2026-12-08T08:35:00-06:00',
      ]) {
        final shown = wide ? at(t) : l.medLastGivenAt(at(t));
        expect(find.text(shown), findsOneWidget, reason: shown);
      }
      final both = wide
          ? at('2026-12-08T09:00:00-06:00')
          : l.medLastGivenAt(at('2026-12-08T09:00:00-06:00'));
      expect(find.text(both), findsNWidgets(2));

      await tester.tap(find.text(l.medPast));
      await tester.pumpAndSettle();
      expect(find.text(l.medNoPast), findsOneWidget);
      expect(find.text('senna – tablet'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('what Medicines shows and what it does not', (tester) async {
    const pid = 'p1';
    final patient = Reference(reference: FhirString('Patient/$pid'));
    MedicationRequest order(
      String id,
      String status, {
      List<Reference>? home,
    }) => MedicationRequest(
      id: FhirString(id),
      status: MedicationRequestStatus(status),
      intent: MedicationRequestIntent('order'),
      medicationX: CodeableConcept(text: FhirString('Drug $id')),
      subject: patient,
      supportingInformation: home,
    );
    MedicationStatement home(String id, String status) => MedicationStatement(
      id: FhirString(id),
      status: MedicationStatementStatusCodes(status),
      medicationX: CodeableConcept(text: FhirString('Drug $id')),
      subject: patient,
      dosage: [
        Dosage(
          text: FhirString('two puffs'),
          asNeededX: CodeableConcept(text: FhirString('wheeze')),
        ),
      ],
    );
    MedicationAdministration given(
      String order,
      String at, {
      String status = 'completed',
    }) => MedicationAdministration(
      status: MedicationAdministrationStatusCodes(status),
      medicationX: CodeableConcept(text: FhirString('Drug $order')),
      subject: patient,
      effectiveX: FhirDateTime.fromString(at),
      request: Reference(reference: FhirString('MedicationRequest/$order')),
    );
    await open(
      tester,
      1440,
      patientId: pid,
      page: 'meds',
      seed: [
        buildPatient(id: pid),
        order('active', 'active'),
        order('stopped', 'stopped'),
        order('error', 'entered-in-error'),
        // Decided here: one row, the order's.
        order(
          'continued',
          'active',
          home: [
            Reference(reference: FhirString('MedicationStatement/inhaler')),
          ],
        ),
        home('inhaler', 'active'),
        // Nobody has decided about these yet.
        home('undecided', 'active'),
        home('gone', 'stopped'),
        given('active', '2026-12-01T08:00:00Z'),
        given('active', '2026-12-01T10:00:00Z'),
        given('active', '2026-12-01T12:00:00Z', status: 'not-done'),
        // Named by reference: the Medication's code, or the reference's
        // words.
        Medication(
          id: FhirString('m1'),
          code: CodeableConcept(text: FhirString('Drug by record')),
        ),
        order('byref', 'active').copyWith(
          medicationX: Reference(reference: FhirString('Medication/m1')),
          dosageInstruction: [
            // Two parts, out of sequence; how often by rule, no code.
            Dosage(
              sequence: FhirInteger(2),
              timing: Timing(
                repeat: TimingRepeat(
                  frequency: FhirPositiveInt(1),
                  period: FhirDecimal(8),
                  periodUnit: UnitsOfTime('h'),
                ),
              ),
              doseAndRate: [DosageDoseAndRate(doseX: _qty(5, 'mg'))],
            ),
            Dosage(
              sequence: FhirInteger(1),
              timing: Timing(
                repeat: TimingRepeat(
                  frequency: FhirPositiveInt(3),
                  period: FhirDecimal(1),
                  periodUnit: UnitsOfTime('d'),
                ),
              ),
              asNeededX: CodeableConcept(text: FhirString('pain')),
              doseAndRate: [
                DosageDoseAndRate(
                  doseX: Range(low: _qty(5, 'mg'), high: _qty(10, 'mg')),
                  rateX: _qty(2, 'mL/h'),
                ),
              ],
            ),
          ],
        ),
        order('named', 'active').copyWith(
          medicationX: Reference(display: FhirString('Drug by words')),
        ),
        // Its home record is not here to read: still from home.
        order(
          'lost',
          'active',
          home: [Reference(reference: FhirString('MedicationStatement/x'))],
        ),
        given(
          'byref',
          '2026-12-02T08:00:00Z',
        ).copyWith(
          request: Reference(
            reference: FhirString(
              'https://example.org/fhir/MedicationRequest/byref/_history/2',
            ),
          ),
        ),
      ],
    );
    String at(String t) {
      final d = DateTime.parse(t).toLocal();
      return [
        DateFormat.MMMd('en').format(d),
        DateFormat.Hm('en').format(d),
      ].join(' ');
    }

    expect(find.text('Drug active'), findsOneWidget);
    expect(find.text('Drug by record'), findsOneWidget);
    expect(find.text('Drug by words'), findsOneWidget);
    // Each part in its sequence: a range, a rate, as needed with a reason;
    // then a rule with no code.
    final parts = [
      [
        '${l.medDose} 5–10 mg',
        l.medAsNeeded(l.medTimesPer(3, 'd')),
        l.medRate('2 mL/h'),
      ].join(' – '),
      '${l.medDose} 5 mg – ${l.medEvery(8, 'h')}',
    ];
    for (final p in parts) {
      expect(find.text(p, findRichText: true), findsOneWidget, reason: p);
    }
    expect(
      tester.getTopLeft(find.text(parts[0], findRichText: true)).dy,
      lessThan(tester.getTopLeft(find.text(parts[1], findRichText: true)).dy),
    );
    expect(find.text(at('2026-12-02T08:00:00Z')), findsOneWidget);
    expect(find.text('Drug lost'), findsOneWidget);
    expect(find.text(l.medFromHomeContinued), findsNWidgets(2));
    expect(find.text('Drug continued'), findsOneWidget);
    expect(find.text('Drug inhaler'), findsNothing);
    expect(find.text('Drug undecided'), findsOneWidget);
    expect(find.text(l.medNotReviewed), findsOneWidget);
    expect(find.text('Drug error'), findsNothing);
    expect(find.text('Drug stopped'), findsNothing);
    expect(find.text('Drug gone'), findsNothing);
    // The newest dose given, not one not given.
    expect(find.text(at('2026-12-01T10:00:00Z')), findsOneWidget);
    expect(find.text(at('2026-12-01T12:00:00Z')), findsNothing);
    // A home dose with no amount: its own words.
    expect(find.text('two puffs'), findsNWidgets(2));

    await tester.tap(find.text(l.medPast));
    await tester.pumpAndSettle();
    expect(find.text('Drug stopped'), findsOneWidget);
    expect(find.text('Drug gone'), findsOneWidget);
    expect(find.text('Drug active'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  // The notes as the generator wrote them, from the prototype's NOTES.
  final demoNotes = [
    for (final e
        in (jsonDecode(File('assets/demo_patient.json').readAsStringSync())
                as Map<String, dynamic>)['entry']
            as List<dynamic>)
      if ((e as Map<String, dynamic>)['resource'] case {
        'resourceType': 'DocumentReference',
        'date': final String date,
        'type': {'text': final String type},
        'author': [{'display': final String author}],
        'content': [{'attachment': {'data': final String data}}],
      })
        (
          at: DateTime.parse(date).toLocal(),
          type: type,
          author: author,
          text: utf8.decode(base64.decode(data)),
        ),
  ]..sort((a, b) => b.at.compareTo(a.at));
  String firstLine(String t) =>
      t.split('\n').firstWhere((s) => s.trim().isNotEmpty).trim();

  for (final width in [390.0, 820.0, 1440.0]) {
    testWidgets('the Notes of the fake patient at $width', (tester) async {
      // Tall enough that the whole list shows at once.
      await open(tester, width, page: 'notes', height: 1800);
      final wide = width >= 1440;
      expect(demoNotes, hasLength(7));

      // Every note, newest first, under its day.
      double y(Finder f) => tester.getTopLeft(f).dy;
      final rows = [
        for (final n in demoNotes) find.text(firstLine(n.text)).first,
      ];
      for (final (i, n) in demoNotes.indexed) {
        expect(rows[i], findsWidgets, reason: n.type);
        expect(find.text(n.author), findsWidgets);
        // Its day's band above it.
        final day = find.text(DateFormat.MMMd('en').format(n.at));
        expect(day, findsOneWidget);
        expect(y(day), lessThan(y(rows[i])));
        if (i > 0 && demoNotes[i - 1].at.day == n.at.day) {
          expect(y(rows[i - 1]), lessThan(y(rows[i])));
        }
      }

      // Wide: the newest note open beside the list. Narrow: the list only.
      final newest = find.text(demoNotes.first.text);
      expect(newest, wide ? findsOneWidget : findsNothing);
      expect(find.text(l.notesAll), findsNothing);

      // Open the oldest note.
      final oldest = demoNotes.last;
      await tester.tap(find.text(firstLine(oldest.text)).first);
      await tester.pumpAndSettle();
      expect(find.text(oldest.text), findsOneWidget);
      expect(find.text(demoNotes.first.text), findsNothing);
      final hm = DateFormat.Hm('en').format(oldest.at);
      expect(
        find.text(
          '${oldest.author} · ${DateFormat.MMMd('en').format(oldest.at)}, $hm',
        ),
        findsOneWidget,
      );
      if (wide) {
        // The heading stays put while the words scroll.
        final heading = find.text(oldest.type).last;
        final top = tester.getTopLeft(heading).dy;
        final words = find.text(oldest.text);
        final was = tester.getTopLeft(words).dy;
        await tester.dragFrom(
          tester.getTopLeft(words) + const Offset(20, 20),
          const Offset(0, -300),
        );
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(words).dy, lessThan(was));
        expect(tester.getTopLeft(heading).dy, top);
        // The list stays beside it.
        expect(find.text(firstLine(demoNotes[1].text)), findsOneWidget);
        expect(find.text(l.notesAll), findsNothing);
      } else {
        // In the list's place, with the way back.
        expect(find.text(firstLine(demoNotes[1].text)), findsNothing);
        await tester.tap(find.text(l.notesAll));
        await tester.pumpAndSettle();
        expect(find.text(oldest.text), findsNothing);
        expect(find.text(firstLine(demoNotes.first.text)), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('what Notes shows and what it does not', (tester) async {
    const pid = 'p1';
    final stay = Reference(reference: FhirString('Encounter/stay'));
    Attachment plain(String text, {String type = 'text/plain', String? lang}) =>
        Attachment(
          contentType: FhirCode(type),
          language: lang == null ? null : CommonLanguages(lang),
          data: FhirBase64Binary(base64.encode(utf8.encode(text))),
        );
    DocumentReference note(
      String id, {
      DocumentReferenceStatus status = DocumentReferenceStatus.current,
      String? docStatus,
      String? date,
      String? start,
      String? text,
      List<Attachment>? attachments,
      List<String> authors = const ['Author'],
      Reference? encounter,
    }) => DocumentReference(
      id: FhirString(id),
      status: status,
      docStatus: docStatus == null ? null : CompositionStatus(docStatus),
      subject: Reference(reference: FhirString('Patient/$pid')),
      type: CodeableConcept(text: FhirString('Type $id')),
      date: date == null ? null : FhirInstant.fromString(date),
      author: [for (final a in authors) Reference(display: FhirString(a))],
      content: [
        for (final a
            in attachments ??
                [
                  if (text != null)
                    plain(text)
                  else
                    Attachment(url: FhirUrl('https://example.org/n.pdf')),
                ])
          DocumentReferenceContent(attachment: a),
      ],
      context: start == null && encounter == null
          ? null
          : DocumentReferenceContext(
              encounter: encounter == null ? null : [encounter],
              period: start == null
                  ? null
                  : Period(start: FhirDateTime.fromString(start)),
            ),
    );
    String wrapped(String text) => base64
        .encode(utf8.encode(text))
        .replaceAllMapped(
          RegExp('.{8}'),
          (m) => '${m[0]}\n',
        );
    await open(
      tester,
      390,
      page: 'notes?note=open',
      height: 2400,
      patientId: pid,
      seed: [
        buildPatient(id: pid),
        // This stay, under way since Nov 29; an older one, finished.
        Encounter(
          id: FhirString('stay'),
          status: EncounterStatus.inProgress,
          class_: Coding(code: FhirCode('IMP')),
          subject: Reference(reference: FhirString('Patient/$pid')),
          period: Period(
            start: FhirDateTime.fromString('2026-11-29T00:00:00Z'),
          ),
        ),
        note('new', date: '2026-12-03T10:00:00Z', text: '\n  New first\nmore'),
        note('old', date: '2026-12-01T10:00:00Z', text: 'Old first'),
        // No date: placed by the day it covers, with no time.
        note('mid', start: '2026-12-02', text: 'Mid first'),
        note(
          'gone',
          date: '2026-12-04T10:00:00Z',
          text: 'Superseded',
          status: DocumentReferenceStatus.superseded,
        ),
        note(
          'err',
          date: '2026-12-04T10:00:00Z',
          text: 'Wrong patient',
          status: DocumentReferenceStatus.enteredInError,
        ),
        note(
          'doc-err',
          date: '2026-12-04T10:00:00Z',
          text: 'Document in error',
          docStatus: 'entered-in-error',
        ),
        note(
          'draft',
          date: '2026-12-04T11:00:00Z',
          text: 'Draft first',
          docStatus: 'preliminary',
        ),
        // Of another stay, or written before this one: not shown.
        note(
          'other',
          date: '2026-12-02T10:00:00Z',
          text: 'Other stay',
          encounter: Reference(reference: FhirString('Encounter/before')),
        ),
        note('before', date: '2026-11-20T10:00:00Z', text: 'Before stay'),
        // Of this stay by name, though dated last year: the year is shown.
        note(
          'lastyear',
          date: '2025-12-03T10:00:00Z',
          text: 'Last year first',
          encounter: stay,
        ),
        // Of this stay, with no date at all: last.
        note('undated', text: 'Undated first', encounter: stay),
        // A PDF: listed, with nothing to read here.
        note(
          'pdf',
          date: '2026-12-01T09:00:00Z',
          authors: ['A', 'B'],
          attachments: [plain('%PDF-1.4', type: 'application/pdf')],
        ),
        // A link only.
        note('link', date: '2026-11-29T10:00:00Z'),
        // Base64 over several lines (base64Binary allows it); a broken
        // attachment before it is passed over.
        note(
          'wrapped',
          date: '2026-12-01T08:00:00Z',
          attachments: [
            Attachment(
              contentType: FhirCode('text/plain'),
              // Not UTF-8.
              data: FhirBase64Binary(base64.encode([0xff, 0xfe, 0xfd])),
            ),
            Attachment(
              contentType: FhirCode('Text/Plain; charset=UTF-8'),
              data: FhirBase64Binary(wrapped('Wrapped words here')),
            ),
          ],
        ),
        // In the reader's language when there is a choice; Arabic words
        // right to left.
        note(
          'two',
          date: '2026-12-01T07:00:00Z',
          attachments: [
            plain('مرحبا بالمريض', lang: 'ar'),
            plain('English words', lang: 'en'),
          ],
        ),
        note('arabic', date: '2026-12-01T06:00:00Z', text: 'ملاحظة عربية'),
        // Opened at once, by its id (a procedure's note link).
        note('open', date: '2026-11-30T10:00:00Z', text: 'Opened by link'),
      ],
    );
    expect(find.text('Opened by link'), findsOneWidget);
    await tester.tap(find.text(l.notesAll));
    await tester.pumpAndSettle();

    for (final hidden in [
      'gone',
      'err',
      'doc-err',
      'other',
      'before',
    ]) {
      expect(find.text('Type $hidden'), findsNothing, reason: hidden);
    }
    final order = [
      'draft',
      'new',
      'mid',
      'old',
      'pdf',
      'wrapped',
      'two',
      'arabic',
      'open',
      'link',
      'lastyear',
      'undated',
    ];
    final ys = [
      for (final id in order)
        tester
            .getTopLeft(find.textContaining('Type $id', findRichText: true))
            .dy,
    ];
    expect(ys, orderedEquals([...ys]..sort()));
    // Days: this year's without the year, last year's with it, none.
    expect(find.text('Dec 3'), findsOneWidget);
    expect(find.text('Dec 3, 2025'), findsOneWidget);
    expect(find.text(l.notesNoDate), findsOneWidget);
    // A day with no time shows no time; its heading is that day.
    expect(find.text('Dec 2'), findsOneWidget);
    // Not yet signed, said beside the type.
    expect(
      find.text('Type draft · ${l.notesPreliminary}', findRichText: true),
      findsOneWidget,
    );
    // The first line with words, trimmed.
    expect(find.text('New first'), findsOneWidget);
    expect(find.text('Wrapped words here'), findsOneWidget);
    expect(find.text('English words'), findsOneWidget);
    expect(find.text('مرحبا بالمريض'), findsNothing);
    expect(find.text('A; B'), findsOneWidget);
    expect(find.text('%PDF-1.4'), findsNothing);
    TextDirection? dir(String t) =>
        tester.widget<Text>(find.text(t)).textDirection;
    expect(dir('ملاحظة عربية'), TextDirection.rtl);
    expect(dir('English words'), TextDirection.ltr);

    Future<void> read(String id) async {
      await tester.tap(find.textContaining('Type $id', findRichText: true));
      await tester.pumpAndSettle();
    }

    Future<void> back() async {
      await tester.tap(find.text(l.notesAll));
      await tester.pumpAndSettle();
    }

    await read('pdf');
    expect(find.text(l.notesNoText), findsOneWidget);
    await back();
    await read('link');
    expect(find.text(l.notesNoText), findsOneWidget);
    await back();
    await read('mid');
    expect(find.text('Author · Dec 2'), findsOneWidget);
    await back();
    await read('arabic');
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).textDirection,
      TextDirection.rtl,
    );
    await back();
    await read('draft');
    final drafted = DateTime.parse('2026-12-04T11:00:00Z').toLocal();
    expect(
      find.text(
        'Author · ${DateFormat.MMMd('en').format(drafted)}, '
        '${DateFormat.Hm('en').format(drafted)} · ${l.notesPreliminary}',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a patient with no notes', (tester) async {
    await open(
      tester,
      1440,
      page: 'notes',
      patientId: 'p2',
      seed: [buildPatient(id: 'p2')],
    );
    expect(find.text(l.notesNone), findsOneWidget);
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

const _roleCode = 'http://terminology.hl7.org/CodeSystem/v3-RoleCode';

Age _age(num value, String code, {String? unit}) => Age(
  value: FhirDecimal(value),
  unit: unit == null ? null : FhirString(unit),
  system: FhirUri('http://unitsofmeasure.org'),
  code: FhirCode(code),
);

CodeableConcept _code(String system, String code) => CodeableConcept(
  coding: [Coding(system: FhirUri(system), code: FhirCode(code))],
);

Quantity _qty(num v, String unit) => Quantity(
  value: FhirDecimal(v),
  unit: FhirString(unit),
  system: FhirUri('http://unitsofmeasure.org'),
  code: FhirCode(unit),
);

Quantity _pct(int v) => Quantity(
  value: FhirDecimal(v),
  unit: FhirString('%'),
  system: FhirUri('http://unitsofmeasure.org'),
  code: FhirCode('%'),
);
