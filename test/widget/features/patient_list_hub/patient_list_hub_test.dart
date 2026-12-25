import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter/rendering.dart'
    show RenderConstrainedBox, RenderParagraph;
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/fhir/patient_facts.dart';
import 'package:scarab/core/fhir/patient_list_service.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/features/patient_list_hub/screens/patient_list_hub_screen.dart';
import 'package:scarab/features/patient_list_hub/widgets/cell_measurer.dart';
import 'package:scarab/features/patient_list_hub/widgets/create_list_dialog.dart';
import 'package:scarab/features/patient_list_hub/widgets/patient_views.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';
import 'package:scarab/shared/providers/store_provider.dart';

import '../../../helpers/helpers.dart';

/// The Patients screen against the ten fake patients of patients-v15
/// (assets/demo_patients.json), on the prototype's day, at its three
/// sizes: phone 390, tablet 820, laptop 1440.
const _phone = Size(390, 844);
const _tablet = Size(820, 1180);
const _laptop = Size(1440, 900);

final _today = DateTime(2026, 11, 22);
final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

List<Resource> _demo() {
  final b = Bundle.fromJson(
    jsonDecode(File('assets/demo_patients.json').readAsStringSync())
        as Map<String, dynamic>,
  );
  return [for (final e in b.entry!) e.resource!];
}

String _idOf(String number) => _demo()
    .whereType<Patient>()
    .singleWhere((p) => p.identifier!.first.value!.valueString == number)
    .id!
    .valueString!;

class _Rig {
  late FhirStore store;
  final log = RecordingChartLog();
  final nav = NavigationLog();
}

Future<_Rig> _pump(
  WidgetTester tester, {
  Size size = _phone,
  bool clinician = true,
  List<FhirList> lists = const [],
  List<Resource> more = const [],
  DateTime Function()? clock,
}) async {
  final rig = _Rig();
  await tester.runAsync(() async {
    rig.store = await memoryStore(seed: [..._demo(), ...lists, ...more]);
  });
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        fhirStoreProvider.overrideWithValue(rig.store),
        patientListServiceProvider.overrideWithValue(
          PatientListService(store: rig.store),
        ),
        currentPractitionerIdProvider.overrideWithValue('pr1'),
        chartLogProvider.overrideWithValue(rig.log),
        clockProvider.overrideWithValue(clock ?? () => _today),
        opensChartsProvider.overrideWithValue(clinician),
        signedInNameProvider.overrideWithValue('Achieng Rose'),
        navigationLogProvider.overrideWithValue(rig.nav),
      ],
      child: MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const PatientListHubScreen(),
      ),
    ),
  );
  await _settle(tester);
  return rig;
}

/// Lets the in-memory store answer, then the frames that follow.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

FhirList _list(String id, String title, List<String> numbers) => buildFhirList(
  id: id,
  title: title,
  sourceReference: 'Practitioner/pr1',
  patientIds: [for (final n in numbers) _idOf(n)],
);

Finder _rowOf(String name) => find.ancestor(
  of: find.textContaining(name, findRichText: true),
  matching: find.byType(InkWell),
);

/// Scrolls the patients from the top to the end, half a screen at a time,
/// calling [each] at every stop and checking nothing overflowed: only the
/// rows near the screen are built (a SliverList), so a check of every row
/// is made as they pass. Back at the top after.
Future<void> _scrollThrough(WidgetTester tester, void Function() each) async {
  final scroll = tester.state<ScrollableState>(
    find
        .descendant(
          of: find.byType(CustomScrollView).first,
          matching: find.byType(Scrollable),
        )
        .first,
  );
  scroll.position.jumpTo(0);
  await tester.pumpAndSettle();
  while (true) {
    each();
    expect(tester.takeException(), isNull);
    final at = scroll.position;
    if (at.pixels >= at.maxScrollExtent) break;
    at.jumpTo(
      math.min(at.pixels + at.viewportDimension / 2, at.maxScrollExtent),
    );
    await tester.pumpAndSettle();
  }
  scroll.position.jumpTo(0);
  await tester.pumpAndSettle();
}

/// Every text drawn while scrolling through the patients.
Future<String> _allText(WidgetTester tester) async {
  final seen = <String>{};
  await _scrollThrough(tester, () {
    for (final w in tester.widgetList<RichText>(find.byType(RichText))) {
      seen.add(w.text.toPlainText());
    }
  });
  return seen.join('\n');
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField).first, text);
  await _settle(tester);
}

void main() {
  // Widths and row heights measured in the font a phone draws them in
  // (Roboto, Material's default on Android), not the test font's square
  // glyphs, as write_pane_test does.
  setUpAll(() async {
    final fonts =
        '${Platform.environment['FLUTTER_ROOT']}'
        '/bin/cache/artifacts/material_fonts';
    final roboto = FontLoader('Roboto');
    for (final w in ['Regular', 'Medium', 'Bold']) {
      roboto.addFont(
        File('$fonts/Roboto-$w.ttf').readAsBytes().then(ByteData.sublistView),
      );
    }
    await roboto.load();
    // Record numbers are drawn in 'monospace'; Android's is Droid Sans
    // Mono, whose letters are 0.6 em wide, as DejaVu Sans Mono's are.
    final mono = FontLoader('monospace')
      ..addFont(
        File(
          '/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf',
        ).readAsBytes().then(ByteData.sublistView),
      );
    await mono.load();
  });

  for (final (label, size) in [
    ('phone', _phone),
    ('tablet', _tablet),
    ('laptop', _laptop),
  ]) {
    group('at $label width', () {
      testWidgets('lists everyone on the phone, with no overflow', (
        tester,
      ) async {
        await _pump(tester, size: size);
        expect(find.text(_en.ptOnPhone(10)), findsOneWidget);
        final text = await _allText(tester);
        for (final n in [
          'Esther Louis',
          'Marie Jean-Baptiste',
          'Mari Jean Baptiste',
          'Wisline Pierre',
        ]) {
          expect(text, contains(n), reason: n);
        }
      });

      testWidgets('shows every fact the search matches', (tester) async {
        await _pump(tester, size: size);
        final text = await _allText(tester);
        // Born: the date with its four-digit year, and the age.
        expect(text, contains('Mar 12, 1984'));
        expect(text, contains('42 years'));
        // No date of birth: the estimate says so by itself.
        expect(text, contains('about 62 years'));
        expect(text, contains('21 months'));
        // Number, where they live.
        expect(text, contains('00-731-9689-8'));
        expect(text, contains('Delmas 33'));
        expect(text, contains('Cité Soleil'));
        // Sex.
        expect(text, contains('Female'));
        expect(text, contains('(temporary name)'));
        // The caregiver: in a phone's row and the laptop's column; a
        // tablet shows it in the opened row.
        if (size != _tablet) expect(text, contains('Rose-Marie Joseph'));
        if (size != _phone) {
          // Phone and also known as, in the table.
          expect(text, contains('3712 4410'));
          expect(text, contains('Phone not recorded'));
          expect(text, contains('Also known as Manou'));
        }
      });

      testWidgets('a tap opens the row in place; again closes it', (
        tester,
      ) async {
        await _pump(tester, size: size);
        await tester.tap(_rowOf('Marie Jean-Baptiste').first);
        await _settle(tester);
        expect(find.text(_en.ptFactSimilar), findsOneWidget);
        // Named under Similar names, as well as in their own row.
        expect(
          find.text('Mari Jean Baptiste'),
          findsNWidgets(size == _phone ? 2 : 1),
        );
        expect(find.text(_en.ptNoList), findsOneWidget);
        expect(find.text(_en.ptOpenChart), findsOneWidget);
        if (size == _phone) {
          // Not in a phone row: phone and also known as.
          expect(find.text('3712 4410'), findsOneWidget);
          expect(find.text('Manou'), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
        await tester.tap(_rowOf('Marie Jean-Baptiste').first);
        await _settle(tester);
        expect(find.text(_en.ptFactSimilar), findsNothing);
      });
    });
  }

  group('many patients', () {
    // Patients made up for these tests, the same each run: varied names,
    // places and record numbers.
    List<Patient> many(int n) {
      final r = math.Random(n);
      // With the letter pairs Roboto sets further apart ("rt", "ET").
      const given = ['Ana', 'Robert', 'Wisline', 'Martha', 'Fabiola', 'Moïse'];
      const family = ['Pierre', 'Fortt', 'Akello', 'Hartford', 'ETienne'];
      const places = ['Delmas 33', 'Pétion-Ville', 'Laroo', 'Comayagüela'];
      return [
        for (var i = 0; i < n; i++)
          Patient(
            id: 'many-$i'.toFhirString,
            identifier: [
              Identifier(
                system: mrnSystem.toFhirUri,
                value:
                    '0${r.nextInt(10)}-${100 + r.nextInt(900)}-'
                            '${1000 + r.nextInt(9000)}-${r.nextInt(10)}'
                        .toFhirString,
              ),
            ],
            name: [
              HumanName(
                family: family[r.nextInt(family.length)].toFhirString,
                given: [given[r.nextInt(given.length)].toFhirString],
              ),
            ],
            gender: AdministrativeGender.female,
            birthDate: FhirDate.fromString('19${10 + r.nextInt(90)}-03-04'),
            address: [
              Address(text: places[r.nextInt(places.length)].toFhirString),
            ],
          ),
      ];
    }

    for (final (label, size, table) in [
      ('phone', _phone, false),
      ('laptop', _laptop, true),
    ]) {
      testWidgets('$label: of 310 patients, only the rows near the screen '
          'are built', (tester) async {
        await _pump(tester, size: size, more: many(300));
        expect(find.text(_en.ptOnPhone(310)), findsOneWidget);
        final rows = find.descendant(
          of: find.byType(table ? PatientTable : PatientTiles),
          matching: find.byType(InkWell),
        );
        // A screen's rows and a few more either side; not 310.
        expect(rows.evaluate().length, inInclusiveRange(5, 40));
        // Scrolled to the end, the last patients are built in their turn.
        await tester.drag(
          find.byType(CustomScrollView).first,
          const Offset(0, -100000),
        );
        await tester.pumpAndSettle();
        expect(rows.evaluate().length, inInclusiveRange(5, 40));
        expect(tester.takeException(), isNull);
      });
    }

    // Each column's cells, by where the column starts, scrolled through
    // every row: no cell wraps, and no column is wider than its widest
    // cell needs.
    Future<void> columnsFit(WidgetTester tester) async {
      final need = <int, double>{};
      final given = <int, double>{};
      void look() {
        final table = find.byType(PatientTable);
        for (final e
            in find
                .descendant(of: table, matching: find.byType(RichText))
                .evaluate()) {
          final r = e.renderObject! as RenderParagraph;
          final box = e.findAncestorRenderObjectOfType<RenderConstrainedBox>();
          if (box == null ||
              box.additionalConstraints.maxWidth.isInfinite ||
              e.findAncestorWidgetOfExactType<PatientPhoto>() != null) {
            continue;
          }
          final at = r.localToGlobal(Offset.zero).dx.round();
          final w = r.getMaxIntrinsicWidth(double.infinity);
          need[at] = math.max(need[at] ?? 0, w);
          given[at] = box.additionalConstraints.maxWidth;
          expect(
            w,
            lessThanOrEqualTo(given[at]! + 0.01),
            reason: '"${r.text.toPlainText()}" wraps',
          );
        }
      }

      await _scrollThrough(tester, look);
      expect(need.length, greaterThanOrEqualTo(5));
      for (final at in need.keys) {
        expect(
          given[at],
          lessThanOrEqualTo((need[at]! + CellMeasurer.slack).ceilToDouble()),
          reason: 'the column at $at is wider than its widest cell',
        );
      }
    }

    testWidgets('laptop: each column is as wide as its widest cell, every '
        'one of 310 measured, and no cell wraps', (tester) async {
      await _pump(tester, size: _laptop, more: many(300));
      await columnsFit(tester);
    });

    testWidgets("laptop, with the phone's bold text on: columns fit their "
        'cells drawn bold', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(boldText: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await _pump(tester, size: _laptop, more: many(300));
      expect(
        MediaQuery.boldTextOf(tester.element(find.byType(PatientTable))),
        isTrue,
      );
      await columnsFit(tester);
    });

    testWidgets('laptop: a redraw a moment later measures nothing again', (
      tester,
    ) async {
      // The real clock: each redraw reads a new moment of the same day.
      var tick = DateTime(2026, 11, 22, 9);
      await _pump(
        tester,
        size: _laptop,
        more: many(300),
        clock: () => tick = tick.add(const Duration(microseconds: 1)),
      );
      final before = CellMeasurer.layouts;
      final row = find
          .descendant(
            of: find.byType(PatientTable),
            matching: find.byType(InkWell),
          )
          .first;
      // Opened and closed: the table is drawn again, twice.
      await tester.tap(row);
      await _settle(tester);
      expect(find.text(_en.ptAddToList), findsOneWidget);
      await tester.tap(row);
      await _settle(tester);
      expect(CellMeasurer.layouts - before, 0);
    });
  });

  group('table columns', () {
    testWidgets('laptop: one column for each fact', (tester) async {
      await _pump(tester, size: _laptop);
      for (final h in [
        _en.ptColName,
        _en.ptColBorn,
        _en.ptColSex,
        _en.ptColLives,
        _en.ptColPhone,
        _en.ptColNumber,
        _en.ptColCaregiver,
      ]) {
        expect(find.text(h), findsOneWidget, reason: h);
      }
    });

    testWidgets('tablet: sex under born, phone under lives, no caregiver', (
      tester,
    ) async {
      await _pump(tester, size: _tablet);
      expect(find.text(_en.ptColSex), findsNothing);
      expect(find.text(_en.ptColPhone), findsNothing);
      expect(find.text(_en.ptColCaregiver), findsNothing);
      final born = tester
          .widgetList<RichText>(find.byType(RichText))
          .map((w) => w.text.toPlainText())
          .firstWhere((t) => t.startsWith('Mar 12, 1984'));
      expect(born, 'Mar 12, 1984\nFemale · 42 years');
      // The caregiver moves into the opened row.
      await tester.tap(_rowOf('Samuel Joseph').first);
      await _settle(tester);
      expect(find.text(_en.ptFactCaregiver), findsOneWidget);
      expect(find.text('Rose-Marie Joseph'), findsOneWidget);
    });

    for (final (label, size) in [('tablet', _tablet), ('laptop', _laptop)]) {
      testWidgets('$label: rows 48 to 56 high, a line under each, '
          'nothing wider than the window', (tester) async {
        await _pump(tester, size: size);
        final rows = find.descendant(
          of: find.byType(PatientTable),
          matching: find.byType(InkWell),
        );
        expect(rows, findsNWidgets(10));
        for (final r in rows.evaluate()) {
          final box = r.renderObject! as RenderBox;
          final words = [
            for (final t
                in find
                    .descendant(
                      of: find.byWidget(r.widget),
                      matching: find.byType(RichText),
                    )
                    .evaluate())
              (t.widget as RichText).text.toPlainText(),
          ].join(' | ');
          expect(box.size.height, inInclusiveRange(48, 56), reason: words);
          expect(box.size.width, lessThanOrEqualTo(size.width));
        }
        // The heading's line and one under each row.
        expect(
          find.descendant(
            of: find.byType(PatientTable),
            matching: find.byType(Divider),
          ),
          findsNWidgets(11),
        );
      });
    }
  });

  double lineOf(WidgetTester tester, String text) => tester
      .getSize(
        find.byWidgetPredicate(
          (w) => w is RichText && w.text.toPlainText() == text,
        ),
      )
      .height;

  testWidgets('squeezed (720 wide): the name wraps, the number and the '
      'dates keep their lines', (tester) async {
    await _pump(tester, size: const Size(720, 900));
    expect(tester.takeException(), isNull);
    expect(find.byType(PatientTable), findsOneWidget);
    final one = lineOf(tester, '00-173-8015-1');
    expect(lineOf(tester, '00-731-9689-8'), one);
    expect(
      lineOf(tester, 'Mar 12, 1984\nFemale · 42 years'),
      lessThan(2.5 * one),
    );
    // The name and what is said under it take the rest, wrapping.
    expect(
      lineOf(tester, 'Marie Jean-Baptiste\nAlso known as Manou · Similar name'),
      greaterThan(lineOf(tester, 'Esther Louis')),
    );
  });

  testWidgets("too narrow for the table (640 wide): the phone's rows", (
    tester,
  ) async {
    await _pump(tester, size: const Size(640, 900));
    expect(tester.takeException(), isNull);
    expect(find.byType(PatientTiles), findsOneWidget);
    expect(find.text(_en.ptColNumber), findsNothing);
    expect(find.text('Mar 12, 1984 (42 years) · Female'), findsOneWidget);
    // These rows show no phone and no also known as: opened, the row does.
    await tester.tap(_rowOf('Marie Jean-Baptiste').first);
    await _settle(tester);
    expect(find.text(_en.ptFactPhone), findsOneWidget);
    expect(find.text('3712 4410'), findsOneWidget);
    expect(find.text(_en.ptFactAka), findsOneWidget);
  });

  testWidgets('1150 wide, a table without the caregiver column: the '
      'opened row has the caregiver', (tester) async {
    await _pump(tester, size: const Size(1150, 900));
    expect(tester.takeException(), isNull);
    expect(find.byType(PatientTable), findsOneWidget);
    expect(find.text(_en.ptColCaregiver), findsNothing);
    await tester.tap(_rowOf('Samuel Joseph').first);
    await _settle(tester);
    expect(find.text(_en.ptFactCaregiver), findsOneWidget);
    expect(find.text('Rose-Marie Joseph'), findsOneWidget);
  });

  testWidgets('phone: a line between rows, and born then sex first', (
    tester,
  ) async {
    await _pump(tester);
    // Each patient's row, and whether a line is drawn above it.
    final lineAbove = <String, bool>{};
    await _scrollThrough(tester, () {
      for (final row in tester.widgetList<Column>(
        find.ancestor(
          of: find.byType(PatientTile),
          matching: find.byType(Column),
        ),
      )) {
        final tiles = row.children.whereType<PatientTile>();
        if (tiles.isEmpty) continue;
        lineAbove[tiles.single.patient.id] = row.children.first is Divider;
      }
    });
    expect(lineAbove, hasLength(10));
    // A line between rows: above every row but the first.
    expect(lineAbove.values.where((line) => line), hasLength(9));
    expect(find.text('Mar 12, 1984 (42 years) · Female'), findsOneWidget);
    expect(find.text('about 30 years · Male'), findsOneWidget);
  });

  group('search', () {
    testWidgets('narrows as you type, and each search is logged', (
      tester,
    ) async {
      final rig = await _pump(tester);
      await _type(tester, 'Manou');
      expect(find.text(_en.ptFound(1)), findsOneWidget);
      expect(
        find.textContaining('Marie Jean-Baptiste', findRichText: true),
        findsOneWidget,
      );
      expect(rig.log.calls, ['searched Patient?_content=Manou']);
    });

    testWidgets('by phone, number, birth year and caregiver', (tester) async {
      await _pump(tester, size: _laptop);
      for (final (q, n) in [
        ('4890 1123', 3),
        ('00-979-6614', 1),
        ('1984', 1),
        ('Rose-Marie', 1),
      ]) {
        await _type(tester, q);
        expect(find.text(_en.ptFound(n)), findsOneWidget, reason: q);
      }
    });

    testWidgets('nothing found says what to try', (tester) async {
      await _pump(tester);
      await _type(tester, 'zzz');
      expect(find.text(_en.ptNoneFound('zzz')), findsOneWidget);
    });

    testWidgets('similar names are marked among the hits', (tester) async {
      await _pump(tester);
      await _type(tester, 'Marie');
      expect(find.text(_en.ptSimilar), findsNWidgets(2));
      await _type(tester, 'Manou');
      expect(find.text(_en.ptSimilar), findsNothing);
    });

    testWidgets('clearing the search lists everyone again', (tester) async {
      await _pump(tester);
      await _type(tester, 'Manou');
      await tester.tap(find.byTooltip(_en.ptClearSearch));
      await _settle(tester);
      expect(find.text(_en.ptOnPhone(10)), findsOneWidget);
    });
  });

  group('roles', () {
    testWidgets('a clinician opens the chart from an opened row', (
      tester,
    ) async {
      final rig = await _pump(tester);
      await tester.tap(_rowOf('Esther Louis').first);
      await _settle(tester);
      await tester.tap(find.text(_en.ptOpenChart));
      expect(rig.nav.pushedPatientIds, [_idOf('00-173-8015-1')]);
    });

    testWidgets('registration is not offered the chart', (tester) async {
      await _pump(tester, clinician: false);
      await tester.tap(_rowOf('Esther Louis').first);
      await _settle(tester);
      expect(find.text(_en.ptNoList), findsOneWidget);
      expect(find.text(_en.ptOpenChart), findsNothing);
    });
  });

  group('lists', () {
    final home = [
      () =>
          _list('l1', 'Follow up tomorrow', ['00-359-1609-0', '00-773-5052-B']),
    ];

    Future<void> openLists(WidgetTester tester) async {
      await tester.tap(find.text(_en.ptLists).last);
      await _settle(tester);
    }

    testWidgets('a clinician opens the chart from a list', (tester) async {
      final rig = await _pump(tester, lists: [home.first()]);
      await openLists(tester);
      expect(find.text('Follow up tomorrow'), findsOneWidget);
      expect(find.text(_en.ptListCount(2)), findsOneWidget);
      await tester.tap(find.text('Follow up tomorrow'));
      await _settle(tester);
      await tester.tap(_rowOf('Wisline Pierre').first);
      await _settle(tester);
      expect(rig.nav.pushedPatientIds, [_idOf('00-773-5052-B')]);
    });

    testWidgets('for registration, a list patient opens in place', (
      tester,
    ) async {
      final rig = await _pump(
        tester,
        clinician: false,
        lists: [home.first()],
      );
      await openLists(tester);
      await tester.tap(find.text('Follow up tomorrow'));
      await _settle(tester);
      await tester.tap(_rowOf('Wisline Pierre').first);
      await _settle(tester);
      expect(rig.nav.pushedPatientIds, isEmpty);
      expect(find.text(_en.ptFactTwin), findsOneWidget);
    });

    testWidgets('new list, add patients, remove one, delete the list', (
      tester,
    ) async {
      await _pump(tester, size: _tablet);
      await openLists(tester);
      expect(find.text(_en.ptNoLists), findsOneWidget);

      await tester.tap(find.byTooltip(_en.ptNewList));
      await _settle(tester);
      expect(find.byType(CreateListDialog), findsOneWidget);
      await tester.tap(find.text(_en.create));
      await _settle(tester);
      expect(find.text(_en.ptListNameNeeded), findsOneWidget);
      await tester.enterText(
        find.descendant(
          of: find.byType(CreateListDialog),
          matching: find.byType(TextField),
        ),
        'Ward 3',
      );
      await tester.tap(find.text(_en.create));
      await _settle(tester);
      expect(find.text(_en.ptListEmpty), findsOneWidget);

      await tester.tap(find.byTooltip(_en.ptAddPatients));
      await _settle(tester);
      expect(find.text(_en.ptAddTo('Ward 3')), findsOneWidget);
      await tester.tap(_rowOf('Esther Louis').first);
      await _settle(tester);
      expect(find.text('Esther Louis added to Ward 3'), findsOneWidget);
      // Already on the list: no longer offered.
      expect(_rowOf('Esther Louis'), findsNothing);
      await tester.tap(find.byTooltip(_en.ptDoneAdding));
      await _settle(tester);
      expect(find.text(_en.ptListCount(1)), findsOneWidget);

      await tester.tap(find.byTooltip(_en.ptRemoveFrom('Esther Louis')));
      await _settle(tester);
      expect(find.text(_en.ptRemoveTitle('Esther Louis')), findsOneWidget);
      await tester.tap(find.text(_en.ptRemove));
      await _settle(tester);
      expect(find.text(_en.ptListEmpty), findsOneWidget);

      await tester.tap(find.byTooltip(_en.ptDeleteList));
      await _settle(tester);
      expect(find.text(_en.ptDeleteBody(0)), findsOneWidget);
      await tester.tap(find.text(_en.delete));
      await _settle(tester);
      expect(find.text(_en.ptNoLists), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a list name already used is refused', (tester) async {
      await _pump(tester, lists: [home.first()]);
      await openLists(tester);
      await tester.tap(find.text(_en.ptNewList));
      await _settle(tester);
      await tester.enterText(
        find.descendant(
          of: find.byType(CreateListDialog),
          matching: find.byType(TextField),
        ),
        'follow up TOMORROW',
      );
      await tester.tap(find.text(_en.create));
      await _settle(tester);
      expect(
        find.text(_en.ptListExists('follow up TOMORROW')),
        findsOneWidget,
      );
    });

    testWidgets('Add to list from an opened row ticks and unticks lists', (
      tester,
    ) async {
      final rig = await _pump(tester, lists: [home.first()]);
      await tester.tap(_rowOf('Esther Louis').first);
      await _settle(tester);
      await tester.tap(find.text(_en.ptAddToList));
      await _settle(tester);
      await tester.tap(
        find.widgetWithText(CheckboxListTile, 'Follow up tomorrow'),
      );
      await tester.pump();
      await tester.tap(find.text(_en.ptSave));
      await _settle(tester);
      expect(find.text(_en.ptListsUpdated), findsOneWidget);
      late FhirList saved;
      await tester.runAsync(() async {
        saved =
            (await rig.store.read(resourceType: 'List', id: 'l1'))! as FhirList;
      });
      expect(
        saved.entry!.map((e) => e.item.reference!.valueString),
        contains('Patient/${_idOf('00-173-8015-1')}'),
      );
      // The opened row now names the list.
      expect(find.text('Follow up tomorrow'), findsOneWidget);
    });
  });

  // Material 3 navigation bar: "Re-selecting the currently active
  // destination should reset the scroll position to the top of the page."
  group('re-selecting a tab', () {
    const short = Size(390, 420);
    ScrollPosition pos(WidgetTester tester) => tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(CustomScrollView).first,
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;

    testWidgets('Patients scrolls back to the top', (tester) async {
      await _pump(tester, size: short);
      await tester.drag(
        find.byType(CustomScrollView).first,
        const Offset(0, -300),
      );
      await _settle(tester);
      expect(pos(tester).pixels, greaterThan(0));
      await tester.tap(find.text(_en.ptPatients).last);
      await _settle(tester);
      expect(pos(tester).pixels, 0);
    });

    testWidgets('Lists scrolls its index back to the top', (tester) async {
      await _pump(
        tester,
        size: short,
        lists: [
          for (var i = 0; i < 12; i++)
            _list('l$i', 'List number $i', ['00-359-1609-0']),
        ],
      );
      await tester.tap(find.text(_en.ptLists).last);
      await _settle(tester);
      await tester.drag(
        find.byType(CustomScrollView).first,
        const Offset(0, -300),
      );
      await _settle(tester);
      expect(pos(tester).pixels, greaterThan(0));
      await tester.tap(find.text(_en.ptLists).last);
      await _settle(tester);
      expect(pos(tester).pixels, 0);
      expect(find.text('List number 0'), findsOneWidget);
    });

    testWidgets('inside one list, Lists goes back to the index', (
      tester,
    ) async {
      await _pump(
        tester,
        lists: [
          _list('l1', 'Follow up tomorrow', ['00-359-1609-0']),
        ],
      );
      await tester.tap(find.text(_en.ptLists).last);
      await _settle(tester);
      await tester.tap(find.text('Follow up tomorrow'));
      await _settle(tester);
      expect(find.text(_en.ptNewList), findsNothing);
      await tester.tap(find.text(_en.ptLists).last);
      await _settle(tester);
      expect(find.text(_en.ptNewList), findsOneWidget);
    });
  });
}
