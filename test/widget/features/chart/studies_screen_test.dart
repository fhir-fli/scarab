import 'dart:convert';
import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/demo_patient.dart';
import 'package:scarab/core/routing/router.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/features/chart/screens/studies_screen.dart';
import 'package:scarab/features/chart/widgets/chart_card.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/providers/store_provider.dart';

import '../../../helpers/helpers.dart';

/// The Studies page (the-tinkering visit-v33, visit-v44) with the fake
/// patient at the prototype's three widths, and with records made to
/// test what the fake patient does not have.
void main() {
  final l = lookupAppLocalizations(const Locale('en'));
  setUpAll(initializeDateFormatting);

  Future<void> load(WidgetTester tester) async {
    for (var i = 0; i < 50; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
  }

  Future<void> open(
    WidgetTester tester,
    double width, {
    String section = 'studies',
    List<Resource>? seed,
    String patientId = 'a8f59b39-fd98-51c1-98cc-09c3315fbad8',
    double height = 3000,
  }) async {
    tester.view.physicalSize = Size(width, height) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final store = (await tester.runAsync(() async {
      if (seed != null) return memoryStore(seed: seed);
      final d = await memoryDevice();
      await loadDemoPatient(
        d,
        File('assets/demo_patient.json').readAsStringSync(),
      );
      return memoryStore(device: d);
    }))!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fhirStoreProvider.overrideWithValue(store),
          chartLogProvider.overrideWithValue(RecordingChartLog()),
        ],
        child: MaterialApp.router(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: AppRouter().config(
            deepLinkBuilder: (_) =>
                DeepLink.path('/patient/$patientId/studies/$section'),
          ),
        ),
      ),
    );
    await load(tester);
    expect(find.byType(StudiesScreen), findsOneWidget);
  }

  /// A column head as the device's clock shows the time.
  String head(String instant) {
    final t = DateTime.parse(instant).toLocal();
    final day = DateFormat.yMMMd('en').format(t);
    return '$day\n${DateFormat.Hm('en').format(t)}';
  }

  /// The text of every rich text on screen.
  List<String> texts(WidgetTester tester) => [
    for (final w in tester.widgetList<RichText>(find.byType(RichText)))
      w.text.toPlainText(),
  ];

  /// The spans of the rich text holding [part], with their weight.
  List<(String, FontWeight?)> spansOf(WidgetTester tester, String part) {
    final rich = tester
        .widgetList<RichText>(find.byType(RichText))
        .firstWhere((w) => w.text.toPlainText().contains(part));
    final out = <(String, FontWeight?)>[];
    void walk(InlineSpan s, FontWeight? inherited) {
      final weight = s.style?.fontWeight ?? inherited;
      if (s is TextSpan) {
        if (s.text != null) out.add((s.text!, weight));
        for (final c in s.children ?? <InlineSpan>[]) {
          walk(c, weight);
        }
      }
    }

    walk(rich.text, null);
    return out;
  }

  for (final width in [390.0, 820.0, 1440.0]) {
    testWidgets('Studies of the fake patient at $width', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester, width);
      final all = texts(tester);

      // Every group, in the page's order: labs, imaging, tracings, pending.
      final order = [
        l.menuLabs,
        l.menuImaging,
        l.menuTracings,
        l.studiesPending,
      ].map(all.indexOf).toList();
      expect(order, everyElement(greaterThanOrEqualTo(0)));
      expect(order, orderedEquals([...order]..sort()));

      // The panels in the fixed order (P19).
      final bands = [
        for (final g in ['bmp', 'mgPhos', 'cbc', 'inflammatory', 'venousGas'])
          all.indexOf(l.labGroup(g).toUpperCase()),
      ];
      expect(bands, everyElement(greaterThanOrEqualTo(0)));
      expect(bands, orderedEquals([...bands]..sort()));

      // Every column says its day and year; the newest is on the right.
      for (final t in [
        '2026-12-06T08:20:00-06:00',
        '2026-12-06T08:38:00-06:00',
        '2026-12-06T10:30:00-06:00',
        '2026-12-06T12:00:00-06:00',
        '2026-12-07T05:10:00-06:00',
        '2026-12-08T05:05:00-06:00',
      ]) {
        expect(find.text(head(t)), findsOneWidget, reason: t);
      }
      final newest = tester.getTopLeft(
        find.text(head('2026-12-08T05:05:00-06:00')),
      );
      final older = tester.getTopLeft(
        find.text(head('2026-12-07T05:10:00-06:00')),
      );
      expect(newest.dx, greaterThan(older.dx));

      // Values as written: 4.0 is not 4.
      expect(find.text('4.0'), findsOneWidget);
      expect(find.text('1.0'), findsNWidgets(2));

      // The range with its unit: its own column on a wider screen, beside
      // the name on a phone.
      if (width < 600) {
        expect(all, contains('K  3.5–5.1 mmol/L'));
        expect(find.text(l.labRange), findsNothing);
      } else {
        expect(find.text('3.5–5.1 mmol/L'), findsOneWidget);
        expect(find.text('4.5–11.0 10³/µL'), findsOneWidget);
        expect(find.text('7.31–7.41'), findsOneWidget);
      }

      // Out of range: tinted, and a screen reader says so; in range: not.
      expect(
        find.bySemanticsLabel(l.labCellFlag('out', '3.4', '3.5–5.1 mmol/L')),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(l.labCellFlag('out', '7.28', '7.31–7.41')),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp('^139, ')),
        findsNothing,
      );
      expect(find.text(l.labKey('false')), findsOneWidget);

      // The red cell indices behind their button, which says one hidden
      // value is out of range (RDW 14.8 and 14.6 over 14.5).
      bool shows(String name) => texts(
        tester,
      ).any((t) => t == name || t.startsWith('$name  '));
      expect(shows('MCV'), isFalse);
      expect(
        all,
        contains('${l.labIndices('false')}  ${l.labHiddenOut(1)}'),
      );
      await tester.tap(
        find.textContaining(l.labIndices('false'), findRichText: true),
      );
      await tester.pump();
      expect(shows('MCV'), isTrue);
      expect(shows('RDW'), isTrue);
      expect(
        find.text(l.labIndices('true'), findRichText: true),
        findsOneWidget,
      );

      // Imaging and the ECG: what, when read, and the report as written,
      // its bold kept.
      expect(find.text('Chest X-ray, portable'), findsNWidgets(3));
      // Released the day it was taken: the time, on this device's clock.
      for (final t in [
        '12-07T08:10',
        '12-06T11:00',
        '12-06T10:05',
        '12-06T09:02',
      ]) {
        final hm = DateFormat.Hm(
          'en',
        ).format(DateTime.parse('2026-$t:00-06:00').toLocal());
        expect(
          find.text(l.studyIssued('Final', hm)),
          findsOneWidget,
          reason: t,
        );
      }
      final ct = spansOf(tester, 'Fractures of left ribs 7–9');
      expect(
        ct.where((s) => s.$2 == FontWeight.w700).map((s) => s.$1),
        ['Fractures of left ribs 7–9', 'Small left pneumothorax.'],
      );
      expect(
        ct.where((s) => s.$1.contains('the 8th displaced')).single.$2,
        isNot(FontWeight.w700),
      );
      expect(
        find.text(l.studyMachineRead(l.studyStatus('preliminary'))),
        findsOneWidget,
      );
      expect(all, contains('Sinus tachycardia 126. No ST changes.'));

      // Pending: the four tests not yet answered by a final report, the
      // ECG among them (its reading is the machine's), in the Orders
      // page's words.
      expect(find.text('Urinalysis'), findsOneWidget);
      expect(find.text('Collected — in lab'), findsOneWidget);
      expect(find.text('Cardiology read pending'), findsOneWidget);
      expect(
        find.text('Chest X-ray, portable, after clamping the chest tube'),
        findsOneWidget,
      );
      expect(find.text('ECG, 12-lead'), findsNWidgets(2));
      // The CBC due at 16:00: its row beside the CBC band.
      expect(find.text('CBC'), findsNWidgets(2));
      expect(
        find.textContaining(l.ordDueAt(''), findRichText: true),
        findsNWidgets(2),
      );
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  }

  testWidgets('the menu narrows the page to one group', (tester) async {
    await open(tester, 1440, section: 'imaging');
    expect(
      find.descendant(
        of: find.byType(StudiesScreen),
        matching: find.text(l.menuImaging),
      ),
      // The page's title and the group's heading, as the prototype.
      findsNWidgets(2),
    );
    expect(find.text('Chest X-ray, portable'), findsNWidgets(3));
    expect(find.text(l.labTest), findsNothing);
    expect(find.text(l.studiesPending), findsNothing);
    expect(find.text('ECG, 12-lead'), findsNothing);

    await open(tester, 1440, section: 'labs');
    expect(find.text(l.labTest), findsOneWidget);
    expect(find.text('Chest X-ray, portable'), findsNothing);

    await open(tester, 1440, section: 'micro');
    expect(find.text(l.studiesNone), findsOneWidget);
    expect(find.text(l.labTest), findsNothing);
  });

  testWidgets('what the fake patient does not have', (tester) async {
    final semantics = tester.ensureSemantics();
    const pid = 'sp';
    final patient = {'reference': 'Patient/$pid'};
    Map<String, dynamic> lab(
      String id,
      String code,
      String text, {
      Map<String, dynamic>? value,
      String? flag,
      String status = 'final',
      String unit = 'mmol/L',
      Object? low,
      Object? high,
      String? rangeText,
      String? at = '2026-12-09T08:00:00Z',
      String? absent,
    }) => {
      'resourceType': 'Observation',
      'id': id,
      'status': status,
      'category': [
        {
          'coding': [
            {
              'system':
                  'http://terminology.hl7.org/CodeSystem/observation-category',
              'code': 'laboratory',
            },
          ],
        },
      ],
      'code': {
        'coding': [
          {'system': 'http://loinc.org', 'code': code},
        ],
        'text': text,
      },
      'subject': patient,
      'effectiveDateTime': ?at,
      'valueQuantity': ?value,
      if (absent != null) 'dataAbsentReason': {'text': absent},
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
      if (low != null || rangeText != null)
        'referenceRange': [
          {
            if (low != null)
              'low': {
                'value': low,
                if (unit.isNotEmpty) ...{'unit': unit, 'code': unit},
              },
            if (high != null)
              'high': {
                'value': high,
                if (unit.isNotEmpty) ...{'unit': unit, 'code': unit},
              },
            'text': ?rangeText,
          },
        ],
    };
    Map<String, dynamic> q(num v, String unit, [String? comparator]) => {
      'value': v,
      'unit': unit,
      'code': unit,
      'comparator': ?comparator,
    };
    Map<String, dynamic> report(
      String id,
      Map<String, dynamic> category, {
      List<String> results = const [],
      String status = 'final',
      String? issued,
      String at = '2026-12-01T10:00:00Z',
      List<Map<String, dynamic>>? forms,
      List<String> basedOn = const [],
      String text = 'A report',
      String? conclusion,
    }) => {
      'resourceType': 'DiagnosticReport',
      'id': id,
      'status': status,
      'category': [
        {
          'coding': [category],
        },
      ],
      'code': {'text': text},
      'subject': patient,
      'effectiveDateTime': at,
      'issued': ?issued,
      if (results.isNotEmpty)
        'result': [
          for (final r in results) {'reference': 'Observation/$r'},
        ],
      'presentedForm': ?forms,
      'conclusion': ?conclusion,
      if (basedOn.isNotEmpty)
        'basedOn': [
          for (final b in basedOn) {'reference': 'ServiceRequest/$b'},
        ],
    };
    Map<String, dynamic> order(String id, String name) => {
      'resourceType': 'ServiceRequest',
      'id': id,
      'status': 'active',
      'intent': 'order',
      'category': [
        {
          'coding': [
            {'system': 'http://snomed.info/sct', 'code': '108252007'},
          ],
        },
      ],
      'code': {'text': name},
      'subject': patient,
    };
    const v2 = 'http://terminology.hl7.org/CodeSystem/v2-0074';
    final seed = <Resource>[
      buildPatient(id: pid),
      for (final m in [
        // Critical by the lab's flag: red.
        lab(
          'k',
          '2823-3',
          'K',
          value: q(6.9, 'mmol/L'),
          flag: 'HH',
          low: 3.5,
          high: 5.1,
        ),
        // Flagged normal but outside its range: tinted.
        lab(
          'na',
          '2951-2',
          'Na',
          value: q(150, 'mmol/L'),
          flag: 'N',
          low: 135,
          high: 145,
        ),
        // A comparator, a test of no known group.
        lab('trop', '89579-7', 'Troponin I, hs', value: q(0.01, 'ng/L', '<')),
        // A unit not the range's: shown, and not judged against it.
        lab(
          'hgb',
          '718-7',
          'Hgb',
          value: q(118, 'g/L'),
          unit: 'g/dL',
          low: 13.5,
          high: 17.5,
        ),
        // No value: why.
        lab(
          'cr',
          '2160-0',
          'Cr',
          absent: 'Haemolysed',
          unit: 'mg/dL',
          low: 0.7,
          high: 1.3,
        ),
        // Preliminary.
        lab(
          'glu',
          '2345-7',
          'Glucose',
          value: q(99, 'mg/dL'),
          status: 'preliminary',
          unit: 'mg/dL',
          low: 70,
          high: 140,
        ),
        // A range in words.
        {
          ...lab('hiv', '25835-0', 'HIV-1 RNA', rangeText: 'Not Detected'),
          'valueString': 'Not Detected',
        },
        // A hidden index, critical: its button is red.
        lab(
          'mcv',
          '787-2',
          'MCV',
          value: q(140, 'fL'),
          flag: 'HH',
          unit: 'fL',
          low: 80,
          high: 100,
        ),
        // A culture: read in its microbiology report, not the lab table.
        {
          ...lab('cx', '600-7', 'Blood culture'),
          'valueString': 'No growth at 48 hours',
        },
        report(
          'micro',
          {'system': v2, 'code': 'MB'},
          results: ['cx'],
          text: 'Blood culture',
          // Its words do not hide its result.
          conclusion: 'Reviewed',
        ),
        // A lab report's own words, its result in the table.
        report(
          'smear',
          {'system': v2, 'code': 'HM'},
          results: ['na'],
          text: 'Blood film',
          conclusion: 'Schistocytes seen',
        ),
        // No time taken: its own column, said so.
        lab('ca', '17861-6', 'Ca', value: q(11.0, 'mg/dL'), at: null),
        // A range with no unit: read in the value's.
        lab(
          'phos',
          '2777-1',
          'Phos',
          value: q(5.9, 'mg/dL'),
          unit: '',
          low: 2.5,
          high: 4.5,
        ),
        // Corrected.
        lab('mg', '19123-9', 'Mg', value: q(1.9, 'mg/dL'), status: 'corrected'),
        // Report text as base64 wrapped over lines (R4 base64Binary allows
        // whitespace; base64 the model rejects never reaches the page).
        report(
          'wrapped',
          {'system': 'http://loinc.org', 'code': 'LP29684-5'},
          text: 'Ultrasound abdomen',
          forms: [
            {
              'contentType': 'text/plain',
              'data': base64
                  .encode(utf8.encode('No free fluid in the abdomen.'))
                  .replaceAllMapped(RegExp('.{8}'), (m) => '${m[0]}\n'),
            },
          ],
        ),
        // A report as a PDF only.
        report(
          'pdf',
          {'system': 'http://loinc.org', 'code': 'LP29684-5'},
          text: 'MRI brain',
          forms: [
            {'contentType': 'application/pdf', 'url': 'Binary/x'},
          ],
          issued: '2026-12-02T09:00:00Z',
        ),
        // Answered: not pending. Not answered: pending.
        order('o1', 'Lipase'),
        order('o2', 'Ferritin'),
        // Answered by a final result naming it, with no report.
        order('o3', 'Amylase'),
        {
          ...lab('amy', '1798-8', 'Amylase', value: q(80, 'U/L')),
          'basedOn': [
            {'reference': 'ServiceRequest/o3'},
          ],
        },
        report(
          'ans',
          {'system': v2, 'code': 'LAB'},
          basedOn: ['o1'],
          text: 'Lipase report',
        ),
      ])
        Resource.fromJson(m),
    ];
    await open(tester, 1440, patientId: pid, seed: seed);
    final all = texts(tester);

    expect(
      find.bySemanticsLabel(l.labCellFlag('critical', '6.9', '3.5–5.1 mmol/L')),
      findsOneWidget,
    );
    final red = Theme.of(tester.element(find.byType(StudiesScreen)))
        .colorScheme
        .errorContainer;
    expect(
      tester
          .widgetList<Container>(
            find.ancestor(
              of: find.text('6.9'),
              matching: find.byType(Container),
            ),
          )
          .any((c) => (c.decoration as BoxDecoration?)?.color == red),
      isTrue,
    );
    expect(find.text(l.labKey('true')), findsOneWidget);
    expect(
      find.bySemanticsLabel(l.labCellFlag('out', '150', '135–145 mmol/L')),
      findsOneWidget,
    );
    expect(find.text('<0.01'), findsOneWidget);
    // A test of no known group: under Other tests, after the panels.
    final other = tester.getTopLeft(
      find.text(l.labGroup('other').toUpperCase()),
    );
    expect(
      tester.getTopLeft(find.text('Troponin I, hs')).dy,
      greaterThan(other.dy),
    );
    expect(tester.getTopLeft(find.text('Glucose')).dy, lessThan(other.dy));
    expect(find.text('118 g/L'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^118 g/L, ')), findsNothing);
    expect(find.text('Haemolysed'), findsOneWidget);
    expect(find.text('99 (${l.labStatusNote('preliminary')})'), findsOneWidget);
    expect(find.text('Not Detected'), findsNWidgets(2));
    expect(all, contains('${l.labIndices('false')}  ${l.labHiddenOut(1)}'));

    // The culture: under Microbiology, not in the table.
    expect(all, contains(l.menuMicro));
    expect(find.text('Blood culture'), findsOneWidget);

    // A PDF: said to be there; issued another day: that day.
    expect(find.text(l.studyAttached('application/pdf')), findsOneWidget);
    expect(
      find.text(
        l.studyIssued(
          'Final',
          dayAndTime(l, DateTime.parse('2026-12-02T09:00:00Z')),
        ),
      ),
      findsOneWidget,
    );

    expect(find.text('Ferritin'), findsOneWidget);
    expect(find.text('Lipase'), findsNothing);
    // Amylase: its row in the table, not pending.
    expect(find.text('Amylase'), findsOneWidget);
    expect(find.text(l.studiesPending), findsOneWidget);

    expect(all, contains('Schistocytes seen'));
    expect(find.text(l.labNoTime), findsOneWidget);
    expect(find.text('11.0'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text(l.labNoTime)).dx,
      lessThan(tester.getTopLeft(find.text('11.0')).dx + 1),
    );
    expect(
      find.bySemanticsLabel(l.labCellFlag('out', '5.9', '2.5–4.5')),
      findsOneWidget,
    );
    expect(find.text('1.9 (${l.labStatusNote('corrected')})'), findsOneWidget);
    expect(all, contains('No free fluid in the abdomen.'));
    final isolate = l.studyResultLine('Blood culture', 'No growth at 48 hours');
    expect(all, contains('Reviewed\n$isolate'));
    // The answering report has no results in the table: it has its row.
    expect(find.text('Lipase report'), findsOneWidget);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  test('a report as HTML keeps bold and breaks, and runs nothing', () {
    final spans = htmlSpans(
      '<p>Line <b>one</b> &amp; <strong>two</strong></p> '
      '<script>alert(1)</script><style>p{}</style><br/>x &lt;3 &#233; '
      '<table><tr><td>7</td><td>2</td></tr></table> &#x110000;',
    );
    expect(
      [for (final s in spans) (s as TextSpan).text],
      ['Line ', 'one', ' & ', 'two', '\n \nx <3 é 7  2  \n &#x110000;'],
    );
    expect(
      [for (final s in spans) (s as TextSpan).style?.fontWeight],
      [null, FontWeight.w700, null, FontWeight.w700, null],
    );
  });

  test('the HTML of a report in the fake patient is what the prototype '
      'shows', () {
    final bundle = jsonDecode(
      File('assets/demo_patient.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final forms = [
      for (final e in (bundle['entry'] as List).cast<Map<String, dynamic>>())
        if (e['resource'] case {
          'resourceType': 'DiagnosticReport',
          'presentedForm': final List<dynamic> pf,
        })
          for (final f in pf.cast<Map<String, dynamic>>())
            (
              f['contentType'] as String,
              utf8.decode(base64.decode(f['data'] as String)),
            ),
    ];
    expect(forms, hasLength(5));
    // XHTML, as notes are (2026-12-26 rich-text notes): one div in the
    // XHTML namespace, not a loose HTML fragment.
    expect(
      forms,
      contains((
        'application/xhtml+xml',
        '<div xmlns="http://www.w3.org/1999/xhtml"><b>Sinus tachycardia '
            '126.</b> No ST changes.</div>',
      )),
    );
    expect(forms.map((f) => f.$1).toSet(), {'application/xhtml+xml'});
  });
}
