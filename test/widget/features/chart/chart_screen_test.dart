import 'dart:convert';
import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_quill/flutter_quill.dart'
    show QuillEditor, QuillSimpleToolbar;
import 'package:flutter_quill_test/flutter_quill_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/demo_patient.dart';
import 'package:scarab/core/fhir/patient_facts.dart';
import 'package:scarab/core/routing/router.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/features/chart/allergy_record.dart';
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/features/chart/screens/allergies_screen.dart';
import 'package:scarab/features/chart/screens/demographics_screen.dart';
import 'package:scarab/features/chart/screens/history_screen.dart';
import 'package:scarab/features/chart/screens/medicines_screen.dart';
import 'package:scarab/features/chart/screens/not_built_screen.dart';
import 'package:scarab/features/chart/screens/notes_screen.dart';
import 'package:scarab/features/chart/screens/orders_screen.dart';
import 'package:scarab/features/chart/screens/overview_screen.dart';
import 'package:scarab/features/chart/screens/procedures_screen.dart';
import 'package:scarab/features/chart/screens/studies_screen.dart';
import 'package:scarab/features/chart/widgets/chart_banner.dart';
import 'package:scarab/features/chart/widgets/chart_card.dart';
import 'package:scarab/features/chart/widgets/write_pane.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/providers/store_provider.dart';

import '../../../helpers/helpers.dart';

/// The chart of the fake patient (tool/demo_patient.py, from the-tinkering
/// visit-v44) at the prototype's three widths: phone, tablet, laptop.
void main() {
  const id = 'a8f59b39-fd98-51c1-98cc-09c3315fbad8';
  final l = lookupAppLocalizations(const Locale('en'));
  // What the chart reported as shown, for the open below (the log of who
  // looked; the session's writing of it is tested in chart_audit_test).
  late RecordingChartLog log;

  /// Lets the store's reads finish: they run outside the test's fake time.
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
          chartLogProvider.overrideWithValue(log = RecordingChartLog()),
        ],
        child: MaterialApp.router(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: AppRouter().config(
            deepLinkBuilder: (_) => DeepLink.path('/patient/$patientId/$page'),
          ),
        ),
      ),
    );
    await load(tester);
    expect(
      find.byType(
        const {
              'overview': OverviewScreen,
              'history': HistoryScreen,
              'meds': MedicinesScreen,
              'notes': NotesScreen,
              'procedures': ProceduresScreen,
              'orders': OrdersScreen,
              'demographics': DemographicsScreen,
              'allergies': AllergiesScreen,
            }[page.split('?').first] ??
            (page.startsWith('studies/') ? StudiesScreen : null) ??
            NotBuiltScreen,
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
        '${l.bannerNumber} 00-120-5307-Y',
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
      // A problem's start says its year, this year's too.
      expect(find.text(at('2026-12-06T07:30:00-06:00')), findsOneWidget);
      expect(find.text(at('2026-12-06T08:35:00-06:00')), findsOneWidget);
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
      // Every column of the vitals says its day with its year: the table
      // scrolls sideways, so the column where the day changed can be out
      // of sight.
      final heads = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data ?? '')
          .where((t) => RegExp(r'^(\S.*\n)?\d\d:\d\d$').hasMatch(t))
          .toList();
      expect(heads, isNotEmpty);
      for (final h in heads) {
        expect(
          h,
          matches(RegExp(r'^[A-Z][a-z]{2} \d{1,2}, 2026\n')),
          reason: h,
        );
      }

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
    expect(find.text(l.allergyRecorded('Jul 2, 2024')), findsOneWidget);

    await tester.tap(find.text(l.allergiesViewAll));
    await load(tester);
    expect(find.byType(AllergiesScreen), findsOneWidget);
  });

  testWidgets('a page change and what was typed survive a resize', (
    tester,
  ) async {
    await open(tester, 1440);
    await typeNote(tester, 'Slept better.');
    await tester.tap(find.text(l.menuStudies));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(
      find.descendant(
        of: find.byType(StudiesScreen),
        matching: find.text(l.menuStudies),
      ),
      findsOneWidget,
    );

    tester.view.physicalSize = const Size(820, 900) * 2;
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(StudiesScreen), findsOneWidget);
    expect(noteShown(tester), ['Slept better.\n']);
    expect(tester.takeException(), isNull);
  });

  // A second of frames with real time between them, so the store's reads
  // finish: pumpAndSettle can wait forever on a page still loading (it hung
  // for 10 minutes on GitHub's runner, 2026-12-10).
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  // Frames until [f] shows (or is gone), up to 30 s: a page opened from
  // the menu took over a second on GitHub's runner (2026-12-10).
  List<Type> shown() => [
    for (final e
        in find
            .byWidgetPredicate((w) => '${w.runtimeType}'.endsWith('Screen'))
            .evaluate())
      e.widget.runtimeType,
  ];
  Future<void> until(WidgetTester tester, Finder f, {bool gone = false}) async {
    for (var i = 0; i < 300; i++) {
      if (f.evaluate().isEmpty == gone) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 80));
    }
    fail(
      '${gone ? 'Never went' : 'Never showed'}: $f. '
      'Drawers: ${find.byType(Drawer).evaluate().length}; screens: '
      '${shown()}',
    );
  }

  group('the phone banner and bar (the-tinkering visit-v48)', () {
    Rect rect(Finder f) => f.evaluate().isEmpty
        ? fail('not found: $f')
        : (f.evaluate().first.findRenderObject()! as RenderBox).paintBounds
              .shift(
                (f.evaluate().first.findRenderObject()! as RenderBox)
                    .localToGlobal(Offset.zero),
              );
    Finder button(String text) => find.ancestor(
      of: find.text(text),
      matching: find.byWidgetPredicate(
        (w) => w is ButtonStyleButton,
      ),
    );

    // Grey 2026-12-20: shorter, less empty space. Back, photo and name in
    // one row; the facts under them on the left, the allergies on the
    // right; the name opens Demographics.
    testWidgets('back, photo and name in a row; facts left, allergies '
        'right; Menu and Write note along the bottom', (tester) async {
      await open(tester, 390, height: 844);
      final back = rect(find.byTooltip(l.chartBack));
      final photo = rect(find.text('JR'));
      final name = rect(find.text('Ramírez, Jefferson'));
      final allergy = rect(button(l.allergiesKnown(2)));
      final menu = rect(button(l.chartMenu));
      final write = rect(button(l.writeNote));

      final dob = rect(find.textContaining(l.bannerDob, findRichText: true));
      expect(photo.left, greaterThan(back.right));
      expect((photo.center.dy - back.center.dy).abs(), lessThan(2));
      expect(name.left, greaterThan(photo.right));
      expect((name.center.dy - back.center.dy).abs(), lessThan(2));
      expect(dob.top, greaterThan(back.bottom - 1));
      expect(allergy.top, greaterThan(back.bottom - 1));
      expect(allergy.left, greaterThan(dob.right));
      expect(
        find.widgetWithText(TextButton, l.bannerDemographics),
        findsNothing,
      );
      // The bar is the last thing on the screen, Menu then Write note.
      expect(menu.top, greaterThan(allergy.bottom));
      expect(menu.bottom, greaterThan(844 - 80));
      expect(write.top, moreOrLessEquals(menu.top, epsilon: 1));
      expect(write.left, greaterThan(menu.right));
      // No menu button in the banner, no floating button over the chart.
      expect(find.byIcon(Icons.menu), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(tester.takeException(), isNull);
    });

    // Grey 2026-12-20: a handle between the chart and the note; while
    // typing on a phone the note takes the room above the keyboard.
    Future<void> phoneBars(WidgetTester tester) async {
      tester.view.padding = const FakeViewPadding(top: 48, bottom: 96);
      tester.view.viewPadding = tester.view.padding;
      await settle(tester);
    }

    Future<void> openNote(WidgetTester tester) async {
      await tester.tap(find.text(l.writeNote).last);
      await until(tester, find.widgetWithText(Tab, l.tabIntervalHistory));
      await settle(tester);
    }

    Finder handle() => find.bySemanticsLabel(l.noteSize);
    double noteHeight(WidgetTester tester) =>
        tester.getSize(find.byType(WritePane)).height;

    testWidgets('dragging the handle up gives the note more room, down '
        'less, never below its least (265)', (tester) async {
      await open(tester, 390, height: 844);
      await phoneBars(tester);
      await openNote(tester);
      final start = noteHeight(tester);
      // Past the drag slop first, so the whole 100 counts.
      final g = await tester.startGesture(tester.getCenter(handle()));
      await g.moveBy(const Offset(0, -(kTouchSlop + 1)));
      await g.moveBy(const Offset(0, -100));
      await g.up();
      await settle(tester);
      expect(noteHeight(tester), moreOrLessEquals(start + 100, epsilon: 1));
      await tester.drag(handle(), const Offset(0, 600));
      await settle(tester);
      expect(noteHeight(tester), moreOrLessEquals(265, epsilon: 0.5));
      // The note's tabs and Sign note are still in sight at its least.
      final pane = tester.getRect(find.byType(WritePane));
      for (final f in [find.byType(TabBar), find.text(l.noteSign)]) {
        final r = tester.getRect(f);
        expect(
          r.top >= pane.top - 0.5 && r.bottom <= pane.bottom + 0.5,
          isTrue,
          reason: '$f at $r in $pane',
        );
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('a screen reader steps the note between its least, half and '
        'all, and is offered only steps that move it', (tester) async {
      final semantics = tester.ensureSemantics();
      // A tall phone: the least (265) is under half.
      await open(tester, 400, height: 1100);
      await phoneBars(tester);
      await openNote(tester);
      var node = tester.getSemantics(handle());
      expect(node.value, '50%');
      expect(
        node.getSemanticsData().hasAction(SemanticsAction.increase),
        isTrue,
      );
      expect(
        node.getSemanticsData().hasAction(SemanticsAction.decrease),
        isTrue,
      );
      tester.semantics.decrease(find.semantics.byLabel(l.noteSize));
      await settle(tester);
      expect(noteHeight(tester), moreOrLessEquals(265, epsilon: 0.5));
      node = tester.getSemantics(handle());
      expect(
        node.getSemanticsData().hasAction(SemanticsAction.decrease),
        isFalse,
      );
      tester.semantics.increase(find.semantics.byLabel(l.noteSize));
      await settle(tester);
      tester.semantics.increase(find.semantics.byLabel(l.noteSize));
      await settle(tester);
      node = tester.getSemantics(handle());
      expect(node.value, '100%');
      expect(
        node.getSemanticsData().hasAction(SemanticsAction.increase),
        isFalse,
      );

      // A small phone: the least is above half, so the note opens at its
      // least and there is no smaller step to offer.
      await open(tester, 360, height: 640);
      await phoneBars(tester);
      await openNote(tester);
      node = tester.getSemantics(handle());
      expect(
        node.getSemanticsData().hasAction(SemanticsAction.decrease),
        isFalse,
      );
      expect(
        node.getSemanticsData().hasAction(SemanticsAction.increase),
        isTrue,
      );
      semantics.dispose();
    });

    testWidgets('typing in the note with the keyboard up gives it the room; '
        'a closed note never keeps the chart hidden', (tester) async {
      await open(tester, 390, height: 844);
      await phoneBars(tester);
      await openNote(tester);
      await tester.quillGiveFocus(find.byType(QuillEditor).first);
      tester.view.viewInsets = const FakeViewPadding(bottom: 363 * 2);
      addTearDown(tester.view.resetViewInsets);
      await settle(tester);
      // The chart is kept but hidden; the banner stays.
      expect(
        find.byType(OverviewScreen, skipOffstage: false),
        findsOneWidget,
      );
      expect(find.byType(OverviewScreen), findsNothing);
      expect(find.text('Ramírez, Jefferson').hitTestable(), findsOneWidget);
      expect(handle().hitTestable(), findsNothing);

      // Closed while typing, the keyboard still up, then opened again
      // without typing in it: the chart shows.
      await tester.tap(find.byTooltip(l.closeNote));
      await settle(tester);
      await openNote(tester);
      expect(find.byType(OverviewScreen), findsOneWidget);
      expect(handle().hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets("on a phone the patient's name opens Demographics", (
      tester,
    ) async {
      await open(tester, 390, height: 844);
      await tester.tap(find.text('Ramírez, Jefferson'));
      await until(tester, find.byType(DemographicsScreen));
      await settle(tester);
      expect(find.byType(DemographicsScreen), findsOneWidget);
    });

    testWidgets('a small phone at 200% text with the note open draws '
        'without errors', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(tester, 360, height: 640);
      await phoneBars(tester);
      expect(tester.takeException(), isNull);
      // The banner leaves the chart room: at most 40% of the screen under
      // the status bar (24).
      expect(
        tester.getSize(find.byType(ChartBanner)).height,
        lessThanOrEqualTo((640 - 24) * 0.4 + 0.5),
      );
      await openNote(tester);
      expect(tester.takeException(), isNull);
      await tester.quillGiveFocus(find.byType(QuillEditor).first);
      tester.view.viewInsets = const FakeViewPadding(bottom: 363 * 2);
      addTearDown(tester.view.resetViewInsets);
      await settle(tester);
      expect(tester.takeException(), isNull);
      // The formatting row open too (visit-v53).
      await tester.tap(find.byTooltip(l.textFormatting));
      await settle(tester);
      expect(find.byType(QuillSimpleToolbar), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Menu opens the chart menu; a page from it closes it', (
      tester,
    ) async {
      await open(tester, 390, height: 844);
      expect(find.byType(Drawer), findsNothing);
      await tester.tap(find.text(l.chartMenu));
      await until(tester, find.byType(Drawer));
      await settle(tester);
      expect(find.byType(Drawer), findsOneWidget);
      final item = find.descendant(
        of: find.byType(Drawer),
        matching: find.text(l.menuDemographics),
      );
      // As the every-screen test does: the item may be below the drawer's
      // fold.
      await tester.ensureVisible(item);
      await tester.pump();
      await tester.tap(item);
      await until(tester, find.byType(DemographicsScreen));
      await until(tester, find.byType(Drawer), gone: true);
      expect(find.byType(Drawer), findsNothing);
      expect(find.byType(DemographicsScreen), findsOneWidget);
    });

    testWidgets('Write note opens the note, Hide note hides it, and what '
        'was typed is still there when it opens again', (tester) async {
      await open(tester, 390, height: 844);
      expect(find.widgetWithText(Tab, l.tabIntervalHistory), findsNothing);
      await tester.tap(find.text(l.writeNote));
      await until(tester, find.widgetWithText(Tab, l.tabIntervalHistory));
      expect(find.widgetWithText(Tab, l.tabIntervalHistory), findsOne);
      expect(find.text(l.hideNote), findsOneWidget);
      await typeNote(tester, 'Slept better.');

      await tester.tap(find.text(l.hideNote));
      await until(
        tester,
        find.widgetWithText(Tab, l.tabIntervalHistory),
        gone: true,
      );
      expect(find.widgetWithText(Tab, l.tabIntervalHistory), findsNothing);
      expect(find.text(l.hideNote), findsNothing);

      await tester.tap(find.text(l.writeNote));
      await until(tester, find.byType(QuillEditor));
      expect(noteShown(tester), ['Slept better.\n']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the note reopens on the part it was left on', (tester) async {
      await open(tester, 390, height: 844);
      await tester.tap(find.text(l.writeNote));
      await settle(tester);
      await tester.tap(find.widgetWithText(Tab, l.tabExam));
      await settle(tester);
      await typeNote(tester, 'Chest clear.');
      await tester.tap(find.text(l.hideNote));
      await settle(tester);
      await tester.tap(find.text(l.writeNote));
      await settle(tester);
      expect(noteShown(tester), ['Chest clear.\n']);
    });

    testWidgets('the bar is 54 high with a line above, and says whether the '
        'note is open', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester, 390, height: 844);
      final bar = find.ancestor(
        of: find.byType(BottomAppBar),
        matching: find.byType(DecoratedBox),
      );
      expect(tester.getSize(bar.first).height, 54);
      final border =
          (tester.widget<DecoratedBox>(bar.first).decoration as BoxDecoration)
                  .border!
              as Border;
      expect(border.top.width, 2);
      expect(
        tester.getSemantics(find.text(l.writeNote)),
        isSemantics(isExpanded: false, hasExpandedState: true),
      );
      await tester.tap(find.text(l.writeNote));
      await settle(tester);
      expect(
        tester.getSemantics(find.text(l.hideNote)),
        isSemantics(isExpanded: true, hasExpandedState: true),
      );
      semantics.dispose();
    });
  });

  testWidgets("a laptop's close button keeps what was typed too", (
    tester,
  ) async {
    await open(tester, 1440);
    await typeNote(tester, 'Slept better.');
    await tester.tap(find.byTooltip(l.closeNote));
    await settle(tester);
    expect(find.byType(QuillEditor), findsNothing);
    await tester.tap(find.byType(FloatingActionButton));
    await settle(tester);
    expect(noteShown(tester), ['Slept better.\n']);
  });

  testWidgets('tablets keep the menu at the side and no bottom bar', (
    tester,
  ) async {
    await open(tester, 820);
    expect(find.text(l.chartMenu), findsNothing);
    expect(find.byType(BottomAppBar), findsNothing);
    expect(find.byType(FloatingActionButton), findsOneWidget);
    expect(find.text(l.menuDemographics), findsOneWidget);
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
          DateFormat.yMMMd('en').format(d),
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
        final d = DateFormat.yMMMd('en').format(DateTime.parse(t).toLocal());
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
      id: FhirId(id),
      status: MedicationRequestStatus(status),
      intent: MedicationRequestIntent('order'),
      medicationX: CodeableConcept(text: FhirString('Drug $id')),
      subject: patient,
      supportingInformation: home,
    );
    MedicationStatement home(String id, String status) => MedicationStatement(
      id: FhirId(id),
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
          id: FhirId('m1'),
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
        // Recorded as a month and a day, with no time.
        order('vague', 'active').copyWith(
          dosageInstruction: [
            Dosage(
              timing: Timing(
                repeat: TimingRepeat(
                  boundsX: Period(start: FhirDateTime.fromString('2026-11')),
                ),
              ),
            ),
          ],
        ),
        given('vague', '2026-11-20'),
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
        DateFormat.yMMMd('en').format(d),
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
    // Started in a month: the month, no made-up day; given on a day: the
    // day, no made-up time.
    expect(find.text('Nov 2026'), findsOneWidget);
    expect(find.text('Nov 20, 2026'), findsOneWidget);
    expect(find.textContaining('00:00'), findsNothing);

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
        final day = find.text(DateFormat.yMMMd('en').format(n.at));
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
          '${oldest.author} · ${DateFormat.yMMMd('en').format(oldest.at)}, $hm',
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
      id: FhirId(id),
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
          id: FhirId('stay'),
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
    // Days: every one with its year, this year's too; none.
    expect(find.text(day('2026-12-03T10:00:00Z')), findsOneWidget);
    expect(find.text('Dec 3, 2025'), findsOneWidget);
    expect(find.text(l.notesNoDate), findsOneWidget);
    // A day with no time shows no time; its heading is that day.
    expect(find.text('Dec 2, 2026'), findsOneWidget);
    // Not yet signed: marked beside the type (visit-v50).
    expect(
      find.textContaining('Type draft', findRichText: true),
      findsOneWidget,
    );
    expect(find.text(l.notesPreliminary), findsOneWidget);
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
    expect(find.text('Author · ${day('2026-12-02')}'), findsOneWidget);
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
        'Author · ${DateFormat.yMMMd('en').format(drafted)}, '
        '${DateFormat.Hm('en').format(drafted)}',
      ),
      findsOneWidget,
    );
    // The reader marks it too, not only the list (visit-v50); the list
    // is out of sight while a note is read here.
    expect(find.text(l.notesPreliminary), findsOneWidget);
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

  // Whether the menu marks a page as the one shown (in bold).
  bool marked(WidgetTester tester, String label) =>
      tester
          .widget<Text>(
            find
                .descendant(
                  of: find.byType(InkWell),
                  matching: find.text(label),
                )
                .first,
          )
          .style
          ?.fontWeight ==
      FontWeight.w700;

  group('the log of who looked', () {
    // Every chart page, from the route table itself rather than a list
    // written here, plus a page name outside it.
    final chart = AppRouter().routes.singleWhere(
      (r) => r.path == '/patient/:patientId',
    );
    final pages = [
      for (final r in chart.children!)
        if (!r.path.startsWith(':')) r.path.replaceAll(':section', 'studies'),
    ];

    test('the route table has the chart pages built so far', () {
      expect(pages, hasLength(9));
      expect(pages, contains('allergies'));
      expect(pages, contains('demographics'));
      expect(pages, contains('studies/studies'));
    });

    // A Studies group is logged by its name (imaging), as the menu names
    // it.
    for (final page in [
      ...pages,
      'studies/imaging',
      'labs',
      'no-such-page',
    ]) {
      testWidgets('opening $page logs it shown once, naming the patient', (
        tester,
      ) async {
        await open(tester, 1440, page: page);
        expect(log.calls, [
          'shown $id ${page.split('/').last}',
        ]);
        expect(log.patients.single.name, 'Ramírez, Jefferson');
      });
    }

    testWidgets('a page opened from the menu is logged, and leaving the '
        'chart closes it', (tester) async {
      await open(tester, 1440);
      await tester.tap(find.text(l.menuMeds));
      // Medicines reads the store, which runs outside the fake clock.
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      expect(find.byType(MedicinesScreen), findsOneWidget);
      // The chart leaves the screen (here, the whole app does).
      await tester.pumpWidget(const SizedBox());
      expect(log.calls, [
        'shown $id overview',
        'shown $id meds',
        'closed $id',
      ]);
    });
  });

  testWidgets('the menu marks the page a link opened', (tester) async {
    await open(tester, 1440, page: 'meds');
    expect(marked(tester, l.menuMeds), isTrue);
    expect(marked(tester, l.menuOverview), isFalse);
  });

  for (final width in [390.0, 820.0, 1440.0]) {
    testWidgets('the Procedures of the fake patient at $width', (
      tester,
    ) async {
      await open(tester, width, page: 'procedures', height: 1200);
      String time(String t) {
        final at = DateTime.parse(t).toLocal();
        final day = DateFormat.yMMMd('en').format(at);
        return '$day, ${DateFormat.Hm('en').format(at)}';
      }

      double y(Finder f) => tester.getTopLeft(f).dy;
      final rows = [
        (time('2026-12-06T10:15:00-06:00'), 'Chest tube, left'),
        (time('2026-12-06T08:40:00-06:00'), 'Needle decompression, left chest'),
        ('2015', 'Open reduction and internal fixation, left wrist'),
      ];
      for (final (at, what) in rows) {
        expect(find.text(what, findRichText: true), findsOneWidget);
        expect(find.text(at), findsOneWidget);
        // Its time on its line.
        expect(
          (y(find.text(at)) - y(find.text(what, findRichText: true))).abs(),
          lessThan(4),
        );
      }
      expect(
        find.text('Emergency department · Dr. A. Mensah'),
        findsNWidgets(2),
      );
      expect(find.text('Regional hospital'), findsOneWidget);
      // This stay, newest first; then Earlier.
      expect(
        [
          y(find.text(l.procStay)),
          y(find.text(rows[0].$2, findRichText: true)),
          y(find.text(rows[1].$2, findRichText: true)),
          y(find.text(l.procEarlier)),
          y(find.text(rows[2].$2, findRichText: true)),
        ],
        orderedEquals(
          [
            y(find.text(l.procStay)),
            y(find.text(rows[0].$2, findRichText: true)),
            y(find.text(rows[1].$2, findRichText: true)),
            y(find.text(l.procEarlier)),
            y(find.text(rows[2].$2, findRichText: true)),
          ]..sort(),
        ),
      );
      // The two notes, beside the name (under it on a phone).
      final links = find.text('Procedure note');
      expect(links, findsNWidgets(2));
      final name = find.text(rows[0].$2, findRichText: true);
      if (width < 600) {
        expect(y(links.first), greaterThan(y(name)));
      } else {
        expect(
          tester.getTopLeft(links.first).dx,
          greaterThan(tester.getTopRight(name).dx),
        );
      }

      // A note link opens that note on Notes, marked in the menu.
      await tester.tap(links.first);
      // The notes load off the test clock; the loading bar never settles.
      for (var i = 0; i < 30; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      expect(find.byType(NotesScreen), findsOneWidget);
      final chestTube = demoNotes.firstWhere(
        (n) => n.text.startsWith('Procedure: left chest tube'),
      );
      expect(find.text(chestTube.text), findsOneWidget);
      // The menu shows beside the page from tablet width up.
      if (width >= 600) expect(marked(tester, l.menuNotes), isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('what Procedures shows and what it does not', (tester) async {
    const pid = 'p1';
    Procedure proc(
      String id, {
      String status = 'completed',
      Object? performed,
      bool stay = false,
      List<Reference>? report,
      Reference? location,
      List<Reference>? who,
      String? name,
    }) => Procedure(
      id: FhirId(id),
      status: EventStatus(status),
      subject: Reference(reference: FhirString('Patient/$pid')),
      code: CodeableConcept(text: FhirString(name ?? 'Proc $id')),
      performedX: switch (performed) {
        final String d => FhirDateTime.fromString(d),
        final PerformedXProcedure x => x,
        _ => null,
      },
      encounter: stay
          ? Reference(reference: FhirString('Encounter/stay'))
          : null,
      report: report,
      location: location,
      performer: [
        for (final w in who ?? <Reference>[]) ProcedurePerformer(actor: w),
      ],
    );
    final note = DocumentReference(
      id: FhirId('pn'),
      status: DocumentReferenceStatus.current,
      subject: Reference(reference: FhirString('Patient/$pid')),
      type: CodeableConcept(text: FhirString('Operative note')),
      content: [
        DocumentReferenceContent(
          attachment: Attachment(url: FhirUrl('https://example.org/n')),
        ),
      ],
    );
    await open(
      tester,
      1440,
      page: 'procedures',
      height: 1600,
      patientId: pid,
      seed: [
        buildPatient(id: pid),
        Encounter(
          id: FhirId('stay'),
          status: EncounterStatus.inProgress,
          class_: Coding(code: FhirCode('IMP')),
          subject: Reference(reference: FhirString('Patient/$pid')),
          period: Period(
            start: FhirDateTime.fromString('2026-11-29T00:00:00Z'),
          ),
        ),
        note,
        note.copyWith(
          id: FhirId('pn-err'),
          docStatus: CompositionStatus.enteredInError,
        ),
        // A note of an earlier stay.
        DocumentReference(
          id: FhirId('oldnote'),
          status: DocumentReferenceStatus.current,
          subject: Reference(reference: FhirString('Patient/$pid')),
          type: CodeableConcept(text: FhirString('Old op note')),
          date: FhirInstant.fromString('2019-04-01T10:00:00Z'),
          content: [
            DocumentReferenceContent(
              attachment: Attachment(
                contentType: FhirCode('text/plain'),
                data: FhirBase64Binary(
                  base64.encode(utf8.encode('Old operative words')),
                ),
              ),
            ),
          ],
          context: DocumentReferenceContext(
            encounter: [Reference(reference: FhirString('Encounter/old'))],
          ),
        ),
        Location(id: FhirId('loc'), name: FhirString('Theatre 2')),
        PractitionerRole(
          id: FhirId('role'),
          practitioner: Reference(reference: FhirString('Practitioner/doc')),
        ),
        Device(
          id: FhirId('robot'),
          deviceName: [
            DeviceDeviceName(
              name: FhirString('Surgical robot'),
              type: DeviceNameType.userFriendlyName,
            ),
          ],
        ),
        Practitioner(
          id: FhirId('doc'),
          name: [
            HumanName(
              given: [FhirString('Ama')],
              family: FhirString('Owusu'),
            ),
          ],
        ),
        // Named to this stay; dated in it with no stay named.
        proc(
          'named',
          performed: '2026-11-30T09:00:00Z',
          stay: true,
          report: [Reference(reference: FhirString('DocumentReference/pn'))],
          location: Reference(reference: FhirString('Location/loc')),
          who: [
            Reference(reference: FhirString('Practitioner/doc')),
            Reference(display: FhirString('K. Otieno')),
          ],
        ),
        proc(
          'dated',
          performed: '2026-12-01T09:00:00Z',
          status: 'in-progress',
        ),
        proc('stopped', performed: '2026-12-01T08:00:00Z', status: 'stopped'),
        // Before this stay: earlier.
        proc(
          'before',
          performed: '2024-05-02',
          report: [
            // A note entered in error, and a report not a note: no link.
            Reference(reference: FhirString('DocumentReference/pn-err')),
            Reference(reference: FhirString('DiagnosticReport/x')),
          ],
        ),
        proc('month', performed: '2015-03'),
        proc(
          'oldop',
          performed: '2019-04-01T09:00:00Z',
          report: [
            Reference(reference: FhirString('DocumentReference/oldnote')),
          ],
          who: [
            Reference(reference: FhirString('PractitionerRole/role')),
            Reference(reference: FhirString('Device/robot')),
          ],
        ),
        proc(
          'a3',
          name: 'Proc unk',
          status: 'unknown',
          performed: FhirString('long ago'),
        ),
        proc(
          'a4',
          name: 'Proc from',
          performed: Range(
            low: Quantity(
              value: FhirDecimal(30),
              unit: FhirString('yr'),
              system: FhirUri('http://unitsofmeasure.org'),
              code: FhirCode('a'),
            ),
          ),
        ),
        proc(
          'period',
          performed: Period(start: FhirDateTime.fromString('2010-07-01')),
        ),
        proc(
          'a2',
          name: 'Proc age',
          performed: Age(
            value: FhirDecimal(30),
            unit: FhirString('yr'),
            system: FhirUri('http://unitsofmeasure.org'),
            code: FhirCode('a'),
          ),
        ),
        proc('a1', name: 'Proc words', performed: FhirString('as a child')),
        proc('a0', name: 'Proc none'),
        // Not something done.
        for (final st in [
          'preparation',
          'not-done',
          'on-hold',
          'entered-in-error',
        ])
          proc(st, status: st, performed: '2026-12-02T09:00:00Z'),
      ],
    );
    for (final hidden in [
      'preparation',
      'not-done',
      'on-hold',
      'entered-in-error',
    ]) {
      expect(find.text('Proc $hidden', findRichText: true), findsNothing);
    }
    double y(String t) =>
        tester.getTopLeft(find.text(t, findRichText: true)).dy;
    final order = [
      l.procStay,
      'Proc dated · ${l.procInProgress}',
      'Proc stopped · ${l.procStopped}',
      'Proc named',
      l.procEarlier,
      'Proc before',
      'Proc oldop',
      'Proc month',
      'Proc period',
      // No time to place them: by name.
      'Proc age',
      'Proc from',
      'Proc none',
      'Proc unk · ${l.procStatusUnknown}',
      'Proc words',
    ];
    expect(
      [for (final t in order) y(t)],
      orderedEquals([for (final t in order) y(t)]..sort()),
    );
    String day(String t) {
      final at = DateTime.parse(t).toLocal();
      return '${DateFormat.yMMMd('en').format(at)}, '
          '${DateFormat.Hm('en').format(at)}';
    }

    for (final when in [
      day('2026-11-30T09:00:00Z'),
      'May 2, 2024',
      'Mar 2015',
      'Jul 1, 2010',
      l.atAge('30'),
      l.procAgeFrom('30'),
      'as a child',
      l.procDateUnknown,
    ]) {
      expect(find.text(when), findsOneWidget, reason: when);
    }
    expect(find.text('Theatre 2 · Ama Owusu, K. Otieno'), findsOneWidget);
    expect(find.text('Operative note'), findsOneWidget);
    // A role names its person; a device its name.
    expect(find.text('Ama Owusu, Surgical robot'), findsOneWidget);
    // Two links: the note entered in error and the report gave none.
    expect(
      find.descendant(
        of: find.byType(ProceduresScreen),
        matching: find.byType(TextButton),
      ),
      findsNWidgets(2),
    );
    // A note of an earlier stay opens, though Notes lists this stay's.
    await tester.tap(find.text('Old op note'));
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(find.byType(NotesScreen), findsOneWidget);
    expect(find.text('Old operative words'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('procedures with no stay under way are all earlier', (
    tester,
  ) async {
    await open(
      tester,
      390,
      page: 'procedures',
      patientId: 'p2',
      seed: [
        buildPatient(id: 'p2'),
        Procedure(
          id: FhirId('x'),
          status: EventStatus.completed,
          subject: Reference(reference: FhirString('Patient/p2')),
          code: CodeableConcept(text: FhirString('Appendicectomy')),
        ),
      ],
    );
    expect(find.text(l.historyNone), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Appendicectomy', findRichText: true)).dy,
      greaterThan(tester.getTopLeft(find.text(l.procEarlier)).dy),
    );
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

  testWidgets('no known food allergy alone is not an allergy, and does '
      'not read as no known allergies', (tester) async {
    await open(
      tester,
      1440,
      patientId: 'p1',
      seed: [
        buildPatient(id: 'p1'),
        buildAllergy(id: 'food', patientId: 'p1').copyWith(
          clinicalStatus: _code(_allergyClinical, 'active'),
          code: CodeableConcept(
            coding: [
              Coding(
                system: FhirUri('http://snomed.info/sct'),
                code: FhirCode('429625007'),
              ),
            ],
          ),
        ),
      ],
    );
    expect(find.text(l.allergiesNotAsked), findsOneWidget);
    expect(find.text(l.allergiesNone), findsNothing);
    expect(find.text(l.allergiesKnown(1)), findsNothing);
    // The record has a code and no words: it is named, not shown as a number.
    await tester.tap(find.text(l.allergiesNotAsked));
    await tester.pumpAndSettle();
    expect(find.text('No known food allergy'), findsOneWidget);
    expect(find.textContaining('429625007'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  group('the allergy button', () {
    const pid = 'p1';
    String at(String t) {
      final d = DateTime.parse(t).toLocal();
      return [
        DateFormat.yMMMd('en').format(d),
        DateFormat.Hm('en').format(d),
      ].join(' ');
    }

    AllergyIntolerance noneKnown() =>
        buildAllergy(id: 'nka', patientId: pid).copyWith(
          clinicalStatus: _code(_allergyClinical, 'active'),
          code: CodeableConcept(
            coding: [
              Coding(
                system: FhirUri('http://snomed.info/sct'),
                code: FhirCode('716186003'),
                display: FhirString('No known allergy'),
              ),
            ],
          ),
        );
    AllergyIntoleranceReaction reaction(List<String> words, [String? sev]) =>
        AllergyIntoleranceReaction(
          manifestation: [
            for (final w in words) CodeableConcept(text: FhirString(w)),
          ],
          severity: sev == null ? null : AllergyIntoleranceSeverity(sev),
        );
    Future<void> tapButton(WidgetTester tester, String words) async {
      await tester.tap(find.text(words));
      await tester.pumpAndSettle();
    }

    // The banner alone, given what the read of the allergies came to.
    Future<void> banner(
      WidgetTester tester,
      AsyncValue<AllergyRecord> allergies,
    ) => tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ChartBanner(
            patient: buildPatient(id: pid),
            allergies: allergies,
            phone: false,
            onDemographics: () {},
            onAllAllergies: () {},
          ),
        ),
      ),
    );

    testWidgets('allergies that cannot be read: the banner says so, and '
        'names no state', (tester) async {
      await banner(tester, AsyncError(StateError('x'), StackTrace.empty));
      expect(find.text(l.allergiesUnread), findsOneWidget);
      for (final s in [l.allergiesNotAsked, l.allergiesNone]) {
        expect(find.text(s), findsNothing);
      }
    });

    testWidgets('allergies still being read: the banner names no state', (
      tester,
    ) async {
      await banner(tester, const AsyncLoading());
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      for (final s in [l.allergiesNotAsked, l.allergiesNone]) {
        expect(find.text(s), findsNothing);
      }
    });

    testWidgets('nobody has asked', (tester) async {
      await open(
        tester,
        1440,
        patientId: pid,
        seed: [buildPatient(id: pid)],
      );
      await tapButton(tester, l.allergiesNotAsked);
      expect(find.text(l.allergiesNotAskedYet), findsOneWidget);
      expect(find.text(l.allergiesNotConfirmed), findsNothing);
      await tester.tap(find.text(l.allergiesOpen));
      await load(tester);
      expect(find.byType(AllergiesScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('none known, with who confirmed it and when', (tester) async {
      await open(
        tester,
        1440,
        patientId: pid,
        seed: [
          buildPatient(id: pid),
          noneKnown(),
          _allergyList(
            pid,
            entries: ['nka'],
            date: '2026-12-20T09:15:00Z',
            by: 'Dr. B. Osei',
          ),
        ],
      );
      expect(find.text(l.allergiesKnown(1)), findsNothing);
      await tapButton(tester, l.allergiesNone);
      // The button and the popup's line.
      expect(find.text(l.allergiesNone), findsNWidgets(2));
      expect(
        find.text(
          l.allergiesConfirmedBy(at('2026-12-20T09:15:00Z'), 'Dr. B. Osei'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('none known on record that no list confirms', (tester) async {
      await open(
        tester,
        1440,
        patientId: pid,
        seed: [
          buildPatient(id: pid),
          noneKnown(),
        ],
      );
      await tapButton(tester, l.allergiesNone);
      expect(find.text(l.allergiesNotConfirmed), findsOneWidget);
    });

    testWidgets('could not ask, with the reason and who tried', (tester) async {
      await open(
        tester,
        1440,
        patientId: pid,
        seed: [
          buildPatient(id: pid),
          _allergyList(
            pid,
            reason: 'unavailable',
            why: 'Unconscious, no family here',
            date: '2026-12-21T22:40:00Z',
            by: 'Dr. B. Osei',
          ),
        ],
      );
      await tapButton(tester, l.allergiesCouldNotAsk);
      expect(
        find.text(l.allergiesCouldNotAskWhy('Unconscious, no family here')),
        findsOneWidget,
      );
      expect(
        find.text(
          l.allergiesTriedBy(at('2026-12-21T22:40:00Z'), 'Dr. B. Osei'),
        ),
        findsOneWidget,
      );
      expect(find.text(l.allergiesNone), findsNothing);
    });

    testWidgets('confirmed, and could not ask, with nobody named', (
      tester,
    ) async {
      await open(
        tester,
        1440,
        patientId: pid,
        seed: [
          buildPatient(id: pid),
          noneKnown(),
          _allergyList(pid, entries: ['nka'], date: '2026-12-20T09:15:00Z'),
        ],
      );
      await tapButton(tester, l.allergiesNone);
      expect(
        find.text(l.allergiesConfirmedAt(at('2026-12-20T09:15:00Z'))),
        findsOneWidget,
      );
    });

    testWidgets('could not ask, with no reason in words and nobody named', (
      tester,
    ) async {
      await open(
        tester,
        1440,
        patientId: pid,
        seed: [
          buildPatient(id: pid),
          _allergyList(
            pid,
            reason: 'unavailable',
            date: '2026-12-21T22:40:00Z',
          ),
        ],
      );
      await tapButton(tester, l.allergiesCouldNotAsk);
      expect(find.text(l.allergiesCouldNotAsk), findsNWidgets(2));
      expect(
        find.text(l.allergiesTriedAt(at('2026-12-21T22:40:00Z'))),
        findsOneWidget,
      );
    });

    for (final (written, shown) in [
      ('2026-12-05', 'Dec 5, 2026'),
      ('2026', '2026'),
    ]) {
      testWidgets('a confirmation dated $written shows no time or day that '
          'was not written', (tester) async {
        await open(
          tester,
          1440,
          patientId: pid,
          seed: [
            buildPatient(id: pid),
            noneKnown(),
            _allergyList(pid, entries: ['nka'], date: written, by: 'Dr. X'),
          ],
        );
        await tapButton(tester, l.allergiesNone);
        expect(
          find.text(l.allergiesConfirmedBy(shown, 'Dr. X')),
          findsOneWidget,
        );
      });
    }

    testWidgets('a list from elsewhere that says nil known: none known, with '
        'who said so', (tester) async {
      await open(
        tester,
        1440,
        patientId: pid,
        seed: [
          buildPatient(id: pid),
          _allergyList(
            pid,
            reason: 'nilknown',
            date: '2026-12-20T09:15:00Z',
            by: 'Dr. B. Osei',
          ),
        ],
      );
      await tapButton(tester, l.allergiesNone);
      expect(
        find.text(
          l.allergiesConfirmedBy(at('2026-12-20T09:15:00Z'), 'Dr. B. Osei'),
        ),
        findsOneWidget,
      );
      expect(find.text(l.allergiesNotAsked), findsNothing);
    });

    testWidgets('an allergy beside an old none known reads as the allergy', (
      tester,
    ) async {
      await open(
        tester,
        1440,
        patientId: pid,
        seed: [
          buildPatient(id: pid),
          noneKnown(),
          buildAllergy(id: 'a', patientId: pid, text: 'Latex'),
        ],
      );
      expect(find.text(l.allergiesKnown(1)), findsOneWidget);
      expect(find.text(l.allergiesNone), findsNothing);
    });

    testWidgets('every reaction with its severity, and when it happened', (
      tester,
    ) async {
      AllergyIntolerance a(String id, String text) =>
          buildAllergy(id: id, patientId: pid, text: text);
      await open(
        tester,
        1440,
        patientId: pid,
        seed: [
          buildPatient(id: pid),
          a('a1', 'Penicillin').copyWith(
            reaction: [
              reaction(['Hives', 'Wheeze'], 'severe'),
              reaction(['Rash'], 'mild'),
              reaction(['Vomiting']),
            ],
            onsetX: FhirDateTime.fromString('2019-03'),
          ),
          a('a2', 'Peanut').copyWith(onsetX: FhirString('As a small child')),
          a('a3', 'Latex').copyWith(onsetX: _age(7, 'a')),
          a('a4', 'Codeine').copyWith(
            onsetX: Period(
              start: FhirDateTime.fromString('2015'),
              end: FhirDateTime.fromString('2016'),
            ),
          ),
          a('a5', 'Iodine'),
          a('a6', 'Aspirin').copyWith(
            onsetX: Range(low: _qty(4, 'yr'), high: _qty(6, 'yr')),
          ),
        ],
      );
      await tapButton(tester, l.allergiesKnown(6));
      expect(find.text(l.allergyWhen('4 yr–6 yr')), findsOneWidget);
      expect(find.text('Hives, Wheeze · severe'), findsOneWidget);
      expect(find.text('Rash · mild'), findsOneWidget);
      expect(find.text('Vomiting'), findsOneWidget);
      expect(find.text(l.allergyWhen('Mar 2019')), findsOneWidget);
      expect(find.text(l.allergyWhen('As a small child')), findsOneWidget);
      expect(find.text(l.allergyWhen('at age 7')), findsOneWidget);
      expect(find.text(l.allergyWhen('2015 – 2016')), findsOneWidget);
      // Iodine: no onset; five of the six have no reaction.
      expect(find.text(l.allergyWhenNone), findsOneWidget);
      expect(find.text(l.allergyReactionNone), findsNWidgets(5));
      // Each is named once, and nothing says when it was recorded.
      expect(find.text('Penicillin'), findsOneWidget);
      expect(find.textContaining('Recorded'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    test('when it began, in words, for every form an onset can take', () {
      String? when(FhirBase? onset) => allergyWhenWords(
        l,
        AllergyIntolerance(
          patient: Reference(reference: FhirString('Patient/$pid')),
          onsetX: onset as OnsetXAllergyIntolerance?,
        ),
      );
      FhirDateTime d(String s) => FhirDateTime.fromString(s);
      Quantity q(num v, {String? unit, String? code}) => Quantity(
        value: FhirDecimal(v),
        unit: unit == null ? null : FhirString(unit),
        code: code == null ? null : FhirCode(code),
      );
      expect(when(null), isNull);
      expect(when(d('2019')), '2019');
      expect(when(d('2019-03')), 'Mar 2019');
      expect(when(d('2019-03-04')), 'Mar 4, 2019');
      expect(when(FhirString('As a small child')), 'As a small child');
      expect(when(FhirString('  ')), isNull);
      expect(when(_age(7, 'a')), 'at age 7');
      expect(when(_age(6, 'mo')), '6 mo');
      // "<1" is not "1": the comparator changes what the number means.
      expect(
        when(_age(1, 'a').copyWith(comparator: QuantityComparator('<'))),
        'at age \u2066<1\u2069',
      );
      expect(
        when(_age(6, 'mo').copyWith(comparator: QuantityComparator('>'))),
        '\u2066>6\u2069 mo',
      );
      expect(when(const Age()), isNull);
      expect(when(Period(start: d('2015'), end: d('2016'))), '2015 – 2016');
      // One end only is said to be one end, never read as the day itself.
      expect(when(Period(start: d('2015-06'))), 'from Jun 2015');
      expect(when(Period(end: d('2016-03-04'))), 'until Mar 4, 2016');
      expect(when(const Period()), isNull);
      expect(
        when(
          Range(
            low: q(4, unit: 'yr'),
            high: q(6, unit: 'yr'),
          ),
        ),
        'at age 4–6',
      );
      expect(
        when(
          Range(
            low: q(3, code: 'mo'),
            high: q(5, code: 'mo'),
          ),
        ),
        '3 mo–5 mo',
      );
      expect(when(Range(high: q(5, code: 'a'))), 'at age 5 or younger');
      expect(when(Range(low: q(30, code: 'a'))), 'at age 30 or older');
      // Months are never put into words that say years.
      expect(when(Range(high: q(18, code: 'mo'))), '18 mo or younger');
      expect(when(Range(low: q(18, code: 'mo'))), '18 mo or older');
      final es = lookupAppLocalizations(const Locale('es'));
      expect(ageRangeText(es, Range(high: q(18, code: 'mo'))), '18 mo o menos');
      expect(ageRangeText(es, Range(high: q(5, code: 'a'))), es.procAgeTo('5'));
      // Ends in different units each keep their unit.
      expect(
        when(
          Range(
            low: q(6, code: 'mo'),
            high: q(2, unit: 'yr', code: 'a'),
          ),
        ),
        '6 mo–2 yr',
      );
      expect(
        when(
          Range(
            low: q(6, code: 'mo'),
            high: q(2, code: 'a'),
          ),
        ),
        '6 mo–2 a',
      );
      expect(when(Range(low: Quantity(unit: FhirString('mo')))), isNull);
      expect(when(const Range()), isNull);
    });

    test(
      'a reaction in words: signs, severity, when, and what was written',
      () {
        CodeableConcept words(String w) => CodeableConcept(text: FhirString(w));
        List<String> lines(AllergyIntoleranceReaction r) =>
            allergyReactionLines(l, r);
        expect(
          lines(
            AllergyIntoleranceReaction(
              manifestation: [words('Hives'), words('Wheeze')],
              severity: AllergyIntoleranceSeverity('severe'),
              onset: FhirDateTime.fromString('2012-06-12'),
              description: FhirString('Throat closed, needed adrenaline'),
            ),
          ),
          [
            'Hives, Wheeze · severe · Jun 12, 2012',
            'Throat closed, needed adrenaline',
          ],
        );
        // A severity outside the three codes is shown as written.
        expect(
          lines(
            AllergyIntoleranceReaction(
              manifestation: [words('Collapse')],
              severity: AllergyIntoleranceSeverity('fatal'),
            ),
          ),
          ['Collapse · fatal'],
        );
        // Blank words give way to the code's name, then its code; what was
        // written stands when no sign has words.
        expect(
          lines(
            AllergyIntoleranceReaction(
              manifestation: [
                CodeableConcept(
                  text: FhirString(' '),
                  coding: [
                    Coding(code: FhirCode('39579001')),
                    Coding(display: FhirString('Anaphylaxis')),
                  ],
                ),
              ],
            ),
          ),
          ['Anaphylaxis'],
        );
        expect(
          lines(
            AllergyIntoleranceReaction(
              manifestation: [const CodeableConcept()],
              description: FhirString('Swelled up'),
            ),
          ),
          ['Swelled up'],
        );
        expect(
          lines(
            const AllergyIntoleranceReaction(
              manifestation: [CodeableConcept()],
            ),
          ),
          isEmpty,
        );
      },
    );

    testWidgets('an allergy that names no substance says so, and is counted', (
      tester,
    ) async {
      await open(
        tester,
        1440,
        patientId: pid,
        seed: [
          buildPatient(id: pid),
          AllergyIntolerance(
            id: FhirId('b'),
            patient: Reference(reference: FhirString('Patient/$pid')),
            code: CodeableConcept(
              coding: [
                Coding(
                  system: FhirUri(
                    'http://www.nlm.nih.gov/research/umls/rxnorm',
                  ),
                  code: FhirCode('7980'),
                ),
              ],
            ),
          ),
          AllergyIntolerance(
            id: FhirId('a'),
            patient: Reference(reference: FhirString('Patient/$pid')),
            reaction: [
              reaction(['Collapse'], 'severe').copyWith(
                onset: FhirDateTime.fromString('2012-06-12'),
                description: FhirString('Needed adrenaline'),
              ),
            ],
          ),
        ],
      );
      await tapButton(tester, l.allergiesKnown(2));
      expect(find.text(l.allergySubstanceNone), findsOneWidget);
      // A substance recorded as a code alone is shown as that code.
      expect(find.text('7980'), findsOneWidget);
      expect(find.text('Collapse · severe · Jun 12, 2012'), findsOneWidget);
      expect(find.text('Needed adrenaline'), findsOneWidget);
    });

    for (final width in [390.0, 1440.0]) {
      testWidgets('long lines at $width and twice the text size wrap inside '
          'the popup: nothing is cut off', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        const signs = 'Hives, throat swelling, wheeze, low blood pressure';
        await open(
          tester,
          width,
          patientId: pid,
          seed: [
            buildPatient(id: pid),
            buildAllergy(
              id: 'a',
              patientId: pid,
              text: 'Amoxicillin with clavulanic acid, any strength',
            ).copyWith(
              reaction: [reaction(signs.split(', '), 'severe')],
              onsetX: FhirString('As a small child, in hospital'),
              recordedDate: FhirDateTime.fromString('2024-07-02'),
            ),
          ],
        );
        await tapButton(tester, l.allergiesKnown(1));
        final menu = tester.getRect(
          find
              .ancestor(
                of: find.text(l.allergiesViewAll),
                matching: find.byType(SizedBox),
              )
              .first,
        );
        expect(menu.left, greaterThanOrEqualTo(0));
        expect(menu.right, lessThanOrEqualTo(width));
        for (final line in [
          'Amoxicillin with clavulanic acid, any strength',
          '$signs · severe',
          l.allergyWhen('As a small child, in hospital'),
          l.allergyRecorded('Jul 2, 2024'),
          l.allergiesViewAll,
        ]) {
          final box = tester.getRect(find.text(line));
          expect(box.left, greaterThanOrEqualTo(menu.left), reason: line);
          expect(box.right, lessThanOrEqualTo(menu.right), reason: line);
        }
        // The line with the severity took more than one line.
        expect(
          tester.getSize(find.text('$signs · severe')).height,
          greaterThan(tester.getSize(find.text(l.allergiesViewAll)).height),
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('could not ask at 390 and twice the text size: the reason '
        'and who tried are whole', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(
        tester,
        390,
        patientId: pid,
        seed: [
          buildPatient(id: pid),
          _allergyList(
            pid,
            reason: 'unavailable',
            why: 'Unconscious, no family here',
            date: '2026-12-21T22:40:00Z',
            by: 'Dr. B. Osei',
          ),
        ],
      );
      await tapButton(tester, l.allergiesCouldNotAsk);
      for (final line in [
        l.allergiesCouldNotAskWhy('Unconscious, no family here'),
        l.allergiesTriedBy(at('2026-12-21T22:40:00Z'), 'Dr. B. Osei'),
      ]) {
        final box = tester.getRect(find.text(line));
        expect(box.left, greaterThanOrEqualTo(0), reason: line);
        expect(box.right, lessThanOrEqualTo(390), reason: line);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('thirty allergies with the on-screen keyboard up: the link '
        'stays above the keyboard', (tester) async {
      tester.view.viewInsets = const FakeViewPadding(bottom: 336 * 2);
      addTearDown(tester.view.resetViewInsets);
      await open(
        tester,
        390,
        height: 844,
        patientId: pid,
        seed: [
          buildPatient(id: pid),
          for (var i = 1; i <= 30; i++)
            buildAllergy(id: 'a$i', patientId: pid, text: 'Substance $i'),
        ],
      );
      await tapButton(tester, l.allergiesKnown(30));
      expect(
        tester.getBottomLeft(find.text(l.allergiesViewAll)).dy,
        lessThanOrEqualTo(844 - 336),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('thirty allergies with a keyboard alone: the arrow keys '
        'reach the last, and the list shows its scroll bar', (tester) async {
      await open(
        tester,
        1440,
        height: 700,
        patientId: pid,
        seed: [
          buildPatient(id: pid),
          for (var i = 1; i <= 30; i++)
            buildAllergy(id: 'a$i', patientId: pid, text: 'Substance $i'),
        ],
      );
      await tapButton(tester, l.allergiesKnown(30));
      // The list's own bar, the nearest above its rows, is always shown.
      final bar = tester.widget<Scrollbar>(
        find
            .ancestor(
              of: find.text('Substance 1'),
              matching: find.byType(Scrollbar),
            )
            .first,
      );
      expect(bar.thumbVisibility, isTrue);
      final last = find.text('Substance 30');
      // The row in focus is outlined.
      bool outlined(String row) => tester
          .widgetList<DecoratedBox>(
            find.ancestor(
              of: find.text(row),
              matching: find.byType(DecoratedBox),
            ),
          )
          .any(
            (b) =>
                b.position == DecorationPosition.foreground &&
                (b.decoration as BoxDecoration).border != null,
          );
      expect(outlined('Substance 1'), isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(outlined('Substance 1'), isTrue);
      expect(outlined('Substance 2'), isFalse);
      for (var i = 0; i < 29; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
      }
      expect(tester.getBottomLeft(last).dy, lessThanOrEqualTo(700 * 0.7 + 200));
      expect(
        tester.getTopLeft(last).dy,
        lessThan(tester.getTopLeft(find.text(l.allergiesViewAll)).dy),
      );
      // One more key reaches the link, and Enter opens the page.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await load(tester);
      expect(find.byType(AllergiesScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('no known food allergy is shown as recorded, under what the '
        'record says', (tester) async {
      await open(
        tester,
        1440,
        patientId: pid,
        seed: [
          buildPatient(id: pid),
          buildAllergy(id: 'food', patientId: pid).copyWith(
            clinicalStatus: _code(_allergyClinical, 'active'),
            code: CodeableConcept(
              coding: [
                Coding(
                  system: FhirUri('http://snomed.info/sct'),
                  code: FhirCode('429625007'),
                  display: FhirString('No known food allergy'),
                ),
              ],
            ),
          ),
        ],
      );
      await tapButton(tester, l.allergiesNotAsked);
      expect(find.text(l.allergiesNotAskedYet), findsOneWidget);
      expect(find.text('No known food allergy'), findsOneWidget);
    });

    testWidgets('no known food allergy beside an allergy: one allergy '
        'counted, both shown', (tester) async {
      await open(
        tester,
        1440,
        patientId: pid,
        seed: [
          buildPatient(id: pid),
          buildAllergy(id: 'a', patientId: pid, text: 'Latex'),
          buildAllergy(id: 'food', patientId: pid).copyWith(
            code: CodeableConcept(
              coding: [
                Coding(
                  system: FhirUri('http://snomed.info/sct'),
                  code: FhirCode('429625007'),
                  display: FhirString('No known food allergy'),
                ),
              ],
            ),
          ),
        ],
      );
      await tapButton(tester, l.allergiesKnown(1));
      expect(find.text('Latex'), findsOneWidget);
      expect(find.text('No known food allergy'), findsOneWidget);
    });

    for (final width in [390.0, 1440.0]) {
      testWidgets('thirty allergies at $width: the list scrolls and the link '
          'to the page stays on screen', (tester) async {
        await open(
          tester,
          width,
          height: 700,
          patientId: pid,
          seed: [
            buildPatient(id: pid),
            for (var i = 1; i <= 30; i++)
              buildAllergy(id: 'a$i', patientId: pid, text: 'Substance $i'),
          ],
        );
        await tapButton(tester, l.allergiesKnown(30));
        expect(tester.takeException(), isNull);
        final link = find.text(l.allergiesViewAll);
        expect(tester.getBottomLeft(link).dy, lessThanOrEqualTo(700));
        expect(tester.getTopLeft(link).dy, greaterThanOrEqualTo(0));
        // A finger moves the list.
        final first = find.text('Substance 1');
        final before = tester.getTopLeft(first).dy;
        await tester.drag(first, const Offset(0, -120));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(first).dy, lessThan(before - 60));
        // Every allergy can be reached.
        final last = find.text('Substance 30');
        await tester.scrollUntilVisible(
          last,
          200,
          scrollable: find
              .ancestor(
                of: find.text('Substance 1'),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(tester.getBottomLeft(last).dy, lessThanOrEqualTo(700));
        await tester.tap(link);
        await load(tester);
        expect(find.byType(AllergiesScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  for (final width in [390.0, 820.0, 1440.0]) {
    testWidgets('the Orders of the fake patient at $width', (tester) async {
      await open(tester, width, page: 'orders', height: 3600);
      double y(Finder f) => tester.getTopLeft(f).dy;
      const osei = 'Dr. B. Osei';
      // Each group newest first by the time shown, then by name: the
      // order, its detail, when, the status, who ordered it when.
      final care = [
        (
          'Clamp the left chest tube',
          'at 10:00; unclamp and call the doctor if short of breath or SpO2 '
              'below 92%',
          l.ordWhen('from', at('2026-12-08T10:00:00-06:00')),
          'Clamped at 10:00',
          '$osei, ${at('2026-12-08T07:40:00-06:00')}',
        ),
        (
          'Oxygen by nasal cannula',
          'wean to room air, keep SpO2 94% or above',
          l.ordWhen('from', at('2026-12-08T07:40:00-06:00')),
          l.ordStatus('active'),
          '$osei, ${at('2026-12-08T07:40:00-06:00')}',
        ),
        (
          'Chest tube on water seal',
          'check every 4 hours for swing and bubbling; record drainage',
          l.ordWhen('from', at('2026-12-07T14:00:00-06:00')),
          l.ordStatus('active'),
          '$osei, ${at('2026-12-07T08:15:00-06:00')}',
        ),
        (
          'Activity',
          'walk with help; no lifting',
          l.ordWhen('from', at('2026-12-07T08:15:00-06:00')),
          l.ordStatus('active'),
          '$osei, ${at('2026-12-07T08:15:00-06:00')}',
        ),
        (
          'Observations',
          'every 4 hours: HR, BP, RR, SpO2, temperature, pain',
          l.ordWhen('from', at('2026-12-07T08:15:00-06:00')),
          l.ordStatus('active'),
          '$osei, ${at('2026-12-07T08:15:00-06:00')}',
        ),
        (
          l.ordDiet,
          'normal diet',
          l.ordWhen('from', at('2026-12-06T11:00:00-06:00')),
          l.ordStatus('active'),
          '$osei, ${at('2026-12-06T11:00:00-06:00')}',
        ),
        (
          'Incentive spirometer',
          '10 times an hour while awake',
          l.ordWhen('from', at('2026-12-06T11:00:00-06:00')),
          l.ordStatus('active'),
          '$osei, ${at('2026-12-06T11:00:00-06:00')}',
        ),
      ];
      final tests = [
        (
          'CBC',
          '',
          l.ordWhen('due', at('2026-12-08T16:00:00-06:00')),
          '${l.ordStatus('ordered')} — '
              '${l.ordDueAt(at('2026-12-08T16:00:00-06:00'))}',
          '',
        ),
        (
          'Chest X-ray, portable, after clamping the chest tube',
          '',
          l.ordWhen('due', at('2026-12-08T14:00:00-06:00')),
          '${l.ordStatus('ordered')} — '
              '${l.ordDueAt(at('2026-12-08T14:00:00-06:00'))}',
          '$osei, ${at('2026-12-08T07:40:00-06:00')}',
        ),
        (
          'Urinalysis',
          '',
          l.ordWhen('taken', at('2026-12-06T09:05:00-06:00')),
          'Collected — in lab',
          '',
        ),
        (
          'ECG, 12-lead',
          '',
          l.ordWhen('done', at('2026-12-06T08:25:00-06:00')),
          'Cardiology read pending',
          '',
        ),
      ];
      final referrals = [
        (
          'Physiotherapy',
          'chest physiotherapy and mobilising after rib fractures',
          l.ordWhen('from', at('2026-12-08T07:40:00-06:00')),
          '${l.ordStatus('requested')} · to see today',
          '$osei, ${at('2026-12-08T07:40:00-06:00')}',
        ),
        (
          'Social work',
          'no way home on discharge; lives 2 hours away',
          l.ordWhen('from', at('2026-12-07T09:00:00-06:00')),
          l.ordStatus('requested'),
          '$osei, ${at('2026-12-07T09:00:00-06:00')}',
        ),
      ];
      Finder row(String name) => find.text(name, findRichText: true);
      final all = [...care, ...tests, ...referrals];
      final tops = [for (final r in all) y(row(r.$1))];
      for (final (name, detail, time, status, by) in all) {
        expect(row(name), findsOneWidget, reason: name);
        if (detail.isNotEmpty) expect(find.text(detail), findsOneWidget);
        // Each row's own when, status and who: inside this row, before the
        // next one starts; when and status level with the name on a wide
        // page.
        final top = y(row(name));
        final next = [
          for (final t in tops)
            if (t > top) t,
          y(find.text(l.ordTests)),
          y(find.text(l.menuMeds).last),
          y(find.text(l.ordReferrals)),
          double.infinity,
        ].where((t) => t > top).reduce((a, b) => a < b ? a : b);
        bool inRow(Finder f, {bool level = false}) => f.evaluate().any((e) {
          final d = tester.getTopLeft(find.byWidget(e.widget)).dy;
          return d > top - 4 && d < (level ? top + 4 : next);
        });
        final wide = width >= 600;
        expect(inRow(find.text(time), level: wide), isTrue, reason: time);
        expect(inRow(find.text(status), level: wide), isTrue, reason: status);
        if (by.isNotEmpty) {
          expect(inRow(find.text(by)), isTrue, reason: by);
        }
        if (width >= 600) {
          // When beside the order; status beside when.
          expect(
            tester.getTopLeft(find.text(time).first).dx,
            greaterThan(tester.getTopRight(row(name)).dx),
          );
        }
      }
      final bands = [l.ordCare, l.ordTests, l.menuMeds, l.ordReferrals];
      final names = [
        for (final g in [care, tests]) ...g.map((r) => r.$1),
      ];
      final order = [
        y(find.text(bands[0])),
        for (final n in names.take(care.length)) y(row(n)),
        y(find.text(bands[1])),
        for (final n in names.skip(care.length)) y(row(n)),
        y(find.text(bands[2]).last),
        y(find.text(bands[3])),
        for (final r in referrals) y(row(r.$1)),
      ];
      expect(order, orderedEquals([...order]..sort()));
      // Medicines: the Medicines page's 7 orders, name and dose together.
      for (final m in [
        'morphine 2.5 mg',
        'amlodipine 5 mg',
        'enoxaparin 40 mg',
        'senna 15 mg',
        'ibuprofen 400 mg',
      ]) {
        expect(
          find.text(m.replaceAll(' ', ' '), findRichText: true),
          findsNothing,
        );
        expect(
          find.textContaining(m.replaceAll(' ', ' '), findRichText: true),
          findsOneWidget,
          reason: m,
        );
      }
      expect(
        find.textContaining('paracetamol 1 g', findRichText: true),
        findsNWidgets(2),
      );
      // The held medicine stays in Current, with why and when to restart.
      expect(find.text(l.medStatus('onhold')), findsOneWidget);
      expect(
        find.text('on enoxaparin; restart when enoxaparin stops'),
        findsOneWidget,
      );
      expect(
        find.text(l.ordWhen('held', at('2026-12-07T08:15:00-06:00'))),
        findsOneWidget,
      );
      // Paracetamol by mouth and into the vein: each row names the other.
      expect(find.text(l.ordTwice), findsNWidgets(2));
      expect(
        find.textContaining(
          l.ordAlso(
            'paracetamol 1 g intravenous every 6 hours when required, '
            'Dr. K. Boateng ${at('2026-12-07T23:10:00-06:00')}',
          ),
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          l.ordAlso(
            'paracetamol 1 g oral every 6 hours, '
            '$osei ${at('2026-12-06T11:00:00-06:00')}',
          ),
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(find.text(l.ordNone), findsNothing);

      // Past: the replaced and the stopped orders; nothing else.
      await tester.tap(find.text(l.medPast));
      await tester.pump();
      expect(row('Observations'), findsOneWidget);
      expect(
        find.text(l.ordReplacedAt(at('2026-12-07T08:15:00-06:00'))),
        findsOneWidget,
      );
      expect(row('Chest tube to suction'), findsOneWidget);
      expect(
        find.text(l.ordStoppedAt(at('2026-12-07T14:00:00-06:00'))),
        findsOneWidget,
      );
      expect(
        find.text('Dr. A. Mensah, ${at('2026-12-06T10:15:00-06:00')}'),
        findsOneWidget,
      );
      expect(find.text(l.ordNone), findsNWidgets(3));
      expect(find.text(l.ordResultsInStudies), findsNothing);
      expect(row('Clamp the left chest tube'), findsNothing);

      // The link to Medicines opens it, marked in the menu.
      await tester.tap(find.text(l.ordDosesInMedicines));
      for (var i = 0; i < 30; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      expect(find.byType(MedicinesScreen), findsOneWidget);
      if (width >= 600) expect(marked(tester, l.menuMeds), isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Results in Studies opens Studies', (tester) async {
    await open(tester, 1440, page: 'orders', height: 3600);
    await tester.tap(find.text(l.ordResultsInStudies));
    // Studies reads the store, which runs outside the fake clock; the
    // page change runs on it.
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(OrdersScreen), findsNothing);
    expect(
      find.descendant(
        of: find.byType(StudiesScreen),
        matching: find.text(l.menuStudies),
      ),
      findsOneWidget,
    );
  });

  test("a date says its year, this year's too", () async {
    await initializeDateFormatting();
    final f = l.formatLocale;
    final now = DateTime.now();
    String day(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
    final thisYear = DateTime(now.year, 1, 15);
    final lastYear = DateTime(now.year - 1, 12, 7);
    // A time in another year says the year too.
    final at = DateTime.utc(now.year - 1, 12, 7, 15);
    expect(
      writtenTime(l, FhirDateTime.fromString(at.toIso8601String())),
      '${DateFormat.yMMMd(f).format(at.toLocal())} '
      '${DateFormat.Hm(f).format(at.toLocal())}',
    );
    // This year's day says its year too.
    expect(
      writtenTime(l, FhirDateTime.fromString(day(thisYear))),
      'Jan 15, ${now.year}',
    );
    expect(
      writtenTime(l, FhirDateTime.fromString(day(lastYear))),
      DateFormat.yMMMd(f).format(lastYear),
    );
    // A problem begun today or last year says the day with its year; one
    // begun in a month says the month and year, not the written digits.
    Condition onset(String written) => Condition(
      subject: Reference(reference: FhirString('Patient/p')),
      onsetX: FhirDateTime.fromString(written),
    );
    final today = DateTime.now().toUtc().toIso8601String();
    expect(
      problemWhen(l, onset(today)),
      '${DateFormat.yMMMd(f).format(DateTime.parse(today).toLocal())} '
      '${DateFormat.Hm(f).format(DateTime.parse(today).toLocal())}',
    );
    expect(problemWhen(l, onset('2025-12-07')), 'Dec 7, 2025');
    expect(problemWhen(l, onset('2018-03')), l.problemSince('Mar 2018'));
    expect(problemWhen(l, onset('2018')), l.problemSince('2018'));
    // A problem that is over: the year where this device is.
    const late = '2026-12-31T20:00:00-06:00';
    expect(
      problemWhen(
        l,
        onset(late).copyWith(
          clinicalStatus: CodeableConcept(
            coding: [Coding(code: FhirCode('resolved'))],
          ),
        ),
      ),
      '${DateTime.parse(late).toLocal().year}',
    );
    // The day of a time as precise as it was written.
    expect(writtenDay(l, FhirDateTime.fromString('2026')), '2026');
    expect(writtenDay(l, FhirDateTime.fromString('2026-11')), 'Nov 2026');
    expect(
      writtenDay(l, FhirDateTime.fromString('2026-11-20')),
      'Nov 20, 2026',
    );
    expect(
      writtenDay(l, FhirDateTime.fromString('2026-11-20T12:00:00Z')),
      DateFormat.yMMMd(f).format(DateTime.utc(2026, 11, 20, 12).toLocal()),
    );
  });

  testWidgets('a vitals set or an allergy recorded without a time', (
    tester,
  ) async {
    const pid = 'p1';
    final patient = Reference(reference: FhirString('Patient/$pid'));
    Observation pulse(String at, int bpm) => Observation(
      status: ObservationStatus('final'),
      category: [
        CodeableConcept(
          coding: [
            Coding(
              system: FhirUri(
                'http://terminology.hl7.org/CodeSystem/observation-category',
              ),
              code: FhirCode('vital-signs'),
            ),
          ],
        ),
      ],
      code: CodeableConcept(
        coding: [
          Coding(
            system: FhirUri('http://loinc.org'),
            code: FhirCode('8867-4'),
          ),
        ],
      ),
      subject: patient,
      effectiveX: FhirDateTime.fromString(at),
      valueX: Quantity(value: FhirDecimal(bpm)),
    );
    await open(
      tester,
      1440,
      patientId: pid,
      seed: [
        buildPatient(id: pid),
        pulse('2026-11-20', 80),
        pulse('2026-11-21T14:00:00Z', 90),
        AllergyIntolerance(
          patient: patient,
          code: CodeableConcept(text: FhirString('Latex')),
          recordedDate: FhirDateTime.fromString('2024-07'),
        ),
      ],
    );
    expect(find.text('80'), findsOneWidget);
    // The day alone over the set with no time; day and time over the other.
    expect(find.text('Nov 20, 2026'), findsOneWidget);
    final t = DateTime.utc(2026, 11, 21, 14).toLocal();
    expect(
      find.text(
        '${DateFormat.yMMMd('en').format(t)}\n${DateFormat.Hm('en').format(t)}',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('00:00'), findsNothing);
    // An allergy recorded in a month: the month in words, no crash.
    await tester.tap(find.text(l.allergiesKnown(1)));
    await tester.pumpAndSettle();
    expect(find.text(l.allergyRecorded('Jul 2024')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a note time is never on screen without its day', (
    tester,
  ) async {
    const pid = 'p1';
    DocumentReference note(String id, {String? date, String? start}) =>
        DocumentReference(
          id: FhirId(id),
          status: DocumentReferenceStatus.current,
          subject: Reference(reference: FhirString('Patient/$pid')),
          type: CodeableConcept(text: FhirString('Type $id')),
          date: date == null ? null : FhirInstant.fromString(date),
          author: [Reference(display: FhirString('Author'))],
          content: [
            DocumentReferenceContent(
              attachment: Attachment(
                contentType: FhirCode('text/plain'),
                data: FhirBase64Binary(base64.encode(utf8.encode('Words $id'))),
              ),
            ),
          ],
          context: start == null
              ? null
              : DocumentReferenceContext(
                  period: Period(start: FhirDateTime.fromString(start)),
                ),
        );
    await open(
      tester,
      390,
      page: 'notes',
      height: 700,
      patientId: pid,
      seed: [
        buildPatient(id: pid),
        for (var h = 0; h < 12; h++)
          note('d$h', date: '2026-12-03T${10 + h}:00:00Z'),
        // Covering a month: the month, no made-up day.
        note('month', start: '2026-11'),
      ],
    );
    final band = DateFormat.yMMMd(
      'en',
    ).format(DateTime.utc(2026, 12, 3, 10).toLocal());
    final list = find.byType(CustomScrollView);
    final top = tester.getTopLeft(list).dy;
    await tester.drag(list, const Offset(0, -400));
    await tester.pumpAndSettle();
    // Scrolled into the day's notes: its band still heads the list.
    expect(find.text('Type d0'), findsNothing);
    expect(find.text(band), findsOneWidget);
    expect(tester.getTopLeft(find.text(band)).dy, greaterThanOrEqualTo(top));
    await tester.drag(list, const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(find.text('Nov 2026'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('held and stopped orders use the Medicines words in every language', () {
    for (final locale in AppLocalizations.supportedLocales) {
      final t = lookupAppLocalizations(locale);
      final held = t.medStatus('onhold');
      final stopped = t.medStatus('stopped');
      expect(t.ordStatus('onhold'), held, reason: '$locale');
      expect(t.ordStatus('stopped'), stopped, reason: '$locale');
      expect(t.ordStoppedAt('X'), '$stopped X', reason: '$locale');
      expect(
        t.ordWhen('held', 'X'),
        '${held.toLowerCase()} X',
        reason: '$locale',
      );
    }
  });

  testWidgets('what Orders shows and what it does not', (tester) async {
    const pid = 'p1';
    final patient = Reference(reference: FhirString('Patient/$pid'));
    CodeableConcept sct(String code) => CodeableConcept(
      coding: [
        Coding(
          system: FhirUri('http://snomed.info/sct'),
          code: FhirCode(code),
        ),
      ],
    );
    ServiceRequest sr(
      String id, {
      String status = 'active',
      String intent = 'order',
      String? category = '9632001',
      String? name,
      String? authored,
      String? occurrence,
      Period? period,
      List<String>? replaces,
      String? profile,
    }) => ServiceRequest(
      id: FhirId(id),
      meta: profile == null
          ? null
          : FhirMeta(profile: [FhirCanonical(profile)]),
      status: RequestStatus(status),
      intent: RequestIntent(intent),
      category: category == null ? null : [sct(category)],
      code: CodeableConcept(text: FhirString(name ?? 'Order $id')),
      subject: patient,
      authoredOn: authored == null ? null : FhirDateTime.fromString(authored),
      occurrenceX: occurrence != null
          ? FhirDateTime.fromString(occurrence)
          : period,
      replaces: [
        for (final r in replaces ?? <String>[])
          Reference(reference: FhirString('ServiceRequest/$r')),
      ],
    );
    Task task(
      String id,
      String order, {
      String status = 'in-progress',
      String? words,
      String? start,
      bool focusOnly = false,
    }) => Task(
      id: FhirId(id),
      status: TaskStatus(status),
      intent: TaskIntent('order'),
      businessStatus: words == null
          ? null
          : CodeableConcept(text: FhirString(words)),
      basedOn: focusOnly
          ? null
          : [Reference(reference: FhirString('ServiceRequest/$order'))],
      focus: focusOnly
          ? Reference(reference: FhirString('ServiceRequest/$order'))
          : null,
      for_: patient,
      executionPeriod: start == null
          ? null
          : Period(start: FhirDateTime.fromString(start)),
    );
    await open(
      tester,
      1440,
      page: 'orders',
      height: 2400,
      patientId: pid,
      seed: [
        buildPatient(id: pid),
        // Not orders: a plan, a draft, one entered in error.
        sr('plan', intent: 'plan', name: 'A plan'),
        sr('draft', status: 'draft', name: 'A draft'),
        sr('err', status: 'entered-in-error', name: 'An error'),
        // Care, newest first, undated last; the same name twice.
        sr('c1', name: 'Turn every 2 hours', authored: '2026-12-01T10:00:00Z'),
        sr('c2', name: 'turn every 2 hours', authored: '2026-12-03T10:00:00Z'),
        sr('c3', name: 'Undated B'),
        sr('c4', name: 'Undated A'),
        sr('hold', status: 'on-hold', name: 'Held order'),
        sr('odd', status: 'unknown', name: 'Odd order'),
        // Past: stopped with no end, replaced, done.
        sr('stop', status: 'revoked', name: 'Stopped order'),
        sr('old', status: 'revoked', name: 'Old order'),
        sr(
          'new',
          name: 'New order',
          authored: '2026-12-02T09:00:00Z',
          replaces: ['old'],
        ),
        sr('done', status: 'completed', name: 'Done order'),
        // Tests: the newest live progress wins; a cancelled one is not
        // read; progress may point by focus alone.
        sr('lab', category: '108252007', name: 'Lab test'),
        task('t1', 'lab', words: 'Older words', start: '2026-12-01T08:00:00Z'),
        task('t2', 'lab', words: 'Newer words', start: '2026-12-02T08:00:00Z'),
        task(
          't3',
          'lab',
          status: 'cancelled',
          words: 'Cancelled words',
          start: '2026-12-05T08:00:00Z',
        ),
        sr('img', category: '363679005', name: 'Imaging test'),
        task(
          't4',
          'img',
          status: 'completed',
          words: 'Read pending',
          start: '2026-12-04T08:00:00Z',
          focusOnly: true,
        ),
        // Referrals: by category, or by the transfer profile.
        sr('soc', category: '410606002', name: 'Social service'),
        sr(
          'xfer',
          category: null,
          name: 'Transfer',
          profile: 'http://fhirfli.dev/bumblebee/StructureDefinition/bumblebee-referral',
        ),
        // Not diet orders: a plan and a draft.
        for (final (id, status, intent) in [
          ('dplan', 'active', 'plan'),
          ('ddraft', 'draft', 'order'),
        ])
          NutritionOrder(
            id: FhirId(id),
            status: RequestStatus(status),
            intent: RequestIntent(intent),
            patient: patient,
            dateTime: FhirDateTime.fromString('2026-12-01T10:00:00Z'),
            oralDiet: NutritionOrderOralDiet(
              type: [CodeableConcept(text: FhirString('Diet $id'))],
            ),
          ),
        // Held medicines: the time shown is when it was held (R5
        // statusChanged, as an extension), never when it was written or
        // first given; blank when not recorded.
        for (final (id, changed) in [
          ('mheld', '2026-12-03T07:00:00Z'),
          ('mheld2', null),
        ])
          MedicationRequest(
            id: FhirId(id),
            extension_: [
              if (changed != null)
                FhirExtension(
                  url: FhirUri(statusChangedUrl),
                  valueX: FhirDateTime.fromString(changed),
                ),
            ],
            status: MedicationRequestStatus('on-hold'),
            intent: MedicationRequestIntent('order'),
            medicationX: CodeableConcept(text: FhirString('Held $id')),
            subject: patient,
            authoredOn: FhirDateTime.fromString('2026-12-01T07:00:00Z'),
            dosageInstruction: [
              Dosage(
                timing: Timing(
                  repeat: TimingRepeat(
                    boundsX: Period(
                      start: FhirDateTime.fromString('2026-11-30T07:00:00Z'),
                    ),
                  ),
                ),
              ),
            ],
          ),
        // Not orders: a proposed medicine, a draft one.
        for (final (id, status, intent) in [
          ('mprop', 'active', 'proposal'),
          ('mdraft', 'draft', 'order'),
        ])
          MedicationRequest(
            id: FhirId(id),
            status: MedicationRequestStatus(status),
            intent: MedicationRequestIntent(intent),
            medicationX: CodeableConcept(text: FhirString('Med $id')),
            subject: patient,
          ),
        // A stopped order whose progress was under way: its own status.
        sr(
          'stopped2',
          status: 'revoked',
          name: 'Clamp stopped',
          period: Period(end: FhirDateTime.fromString('2026-12-04T09:00:00Z')),
        ),
        task('t5', 'stopped2', words: 'Clamped', start: '2026-12-03T08:00:00Z'),
        // Under way with no words: in progress; a day without a time.
        sr('quiet', category: '108252007', name: 'Quiet test'),
        task('t6', 'quiet', start: '2026-12-05'),
        sr('dayonly', name: 'Day only', authored: '2026-12-05'),
        sr('monthonly', name: 'Month only', authored: '2026-11'),
        sr('yearonly', name: 'Year only', authored: '2025'),
        // Held with its work under way: held first, then where it got to.
        sr('hold2', status: 'on-hold', name: 'Held with work'),
        task('t7', 'hold2', words: 'Half done', start: '2026-12-03T08:00:00Z'),
        // Work paused, no words: held.
        sr('paused', category: '108252007', name: 'Paused test'),
        task('t8', 'paused', status: 'on-hold', start: '2026-12-02T09:00:00Z'),
        NutritionOrder(
          id: FhirId('diet'),
          status: RequestStatus('revoked'),
          intent: RequestIntent('order'),
          patient: patient,
          dateTime: FhirDateTime.fromString('2026-12-01T10:00:00Z'),
          oralDiet: NutritionOrderOralDiet(
            type: [CodeableConcept(text: FhirString('Soft'))],
            instruction: FhirString('no nuts'),
          ),
        ),
      ],
    );
    double y(String name) =>
        tester.getTopLeft(find.text(name, findRichText: true)).dy;
    expect(
      find.text(l.ordWhen('held', at('2026-12-03T07:00:00Z'))),
      findsOneWidget,
    );
    for (final t in ['2026-12-01T07:00:00Z', '2026-11-30T07:00:00Z']) {
      expect(find.text(l.ordWhen('held', at(t))), findsNothing);
      expect(find.text(l.ordWhen('from', at(t))), findsNothing);
    }
    expect(
      find.textContaining('Held\u00a0mheld2', findRichText: true),
      findsOneWidget,
    );
    // Held: the two medicines, the held care order and the paused test,
    // in the same word.
    expect(find.text(l.medStatus('onhold')), findsNWidgets(4));
    // In progress, and when, to the day.
    expect(find.text(l.ordStatus('inprogress')), findsOneWidget);
    expect(find.text(l.ordWhen('taken', day('2026-12-05'))), findsOneWidget);
    expect(find.text(l.ordWhen('from', day('2026-12-05'))), findsOneWidget);
    expect(find.text(day('2026-12-05')), findsOneWidget);
    expect(find.text(l.ordWhen('from', 'Nov 2026')), findsOneWidget);
    expect(find.text(l.ordWhen('from', '2025')), findsOneWidget);
    expect(find.text('${l.ordStatus('onhold')} · Half done'), findsOneWidget);
    expect(find.text('Half done'), findsNothing);
    expect(
      find.text(l.ordWhen('taken', at('2026-12-02T09:00:00Z'))),
      findsOneWidget,
    );
    for (final n in ['Med\u00a0mprop', 'Med\u00a0mdraft']) {
      expect(find.textContaining(n, findRichText: true), findsNothing);
    }
    for (final n in [
      'A plan',
      'A draft',
      'An error',
      'Diet dplan',
      'Diet ddraft',
    ]) {
      expect(find.text(n, findRichText: true), findsNothing);
    }
    final care = [
      'turn every 2 hours',
      'New order',
      'Turn every 2 hours',
      'Held order',
      'Odd order',
      'Undated A',
      'Undated B',
    ];
    final ys = [for (final n in care) y(n)];
    expect(ys, orderedEquals([...ys]..sort()));
    expect(find.text(l.ordTwice), findsNWidgets(2));
    expect(
      find.textContaining(
        l.ordAlso('Turn every 2 hours ${at('2026-12-01T10:00:00Z')}'),
        findRichText: true,
      ),
      findsOneWidget,
    );

    expect(find.text(l.ordStatus('unknown')), findsOneWidget);
    expect(find.text('Newer words'), findsOneWidget);
    expect(
      find.text(l.ordWhen('taken', at('2026-12-02T08:00:00Z'))),
      findsOneWidget,
    );
    expect(find.text('Older words'), findsNothing);
    expect(find.text('Cancelled words'), findsNothing);
    expect(find.text('Read pending'), findsOneWidget);
    expect(
      find.text(l.ordWhen('done', at('2026-12-04T08:00:00Z'))),
      findsOneWidget,
    );
    // An order with nothing dated shows a dash.
    expect(find.text('—'), findsWidgets);
    final refs = y(l.ordReferrals);
    expect(y('Social service'), greaterThan(refs));
    expect(y('Transfer'), greaterThan(refs));
    expect(y('Lab test'), lessThan(refs));
    for (final n in ['Stopped order', 'Old order', 'Done order', 'Soft']) {
      expect(find.text(n, findRichText: true), findsNothing);
    }

    await tester.tap(find.text(l.medPast));
    await tester.pump();
    expect(find.text(l.ordStatus('stopped')), findsNWidgets(2));
    expect(find.text('Clamped'), findsNothing);
    expect(
      find.text(l.ordStoppedAt(at('2026-12-04T09:00:00Z'))),
      findsOneWidget,
    );
    expect(
      find.text(l.ordReplacedAt(at('2026-12-02T09:00:00Z'))),
      findsOneWidget,
    );
    expect(find.text(l.ordStatus('completed')), findsOneWidget);
    expect(find.text('Soft; no nuts'), findsOneWidget);
    expect(find.text('New order', findRichText: true), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final width in [390.0, 820.0, 1440.0]) {
    testWidgets('the Demographics & social needs of the fake patient at '
        '$width', (tester) async {
      await open(tester, width, page: 'demographics', height: 1600);
      final born = DateTime(1982, 3, 11);
      final rows = [
        (l.demGiven, 'Jefferson'),
        (l.demFamily, 'Ramírez'),
        (l.demAka, l.demNotRecorded),
        (
          l.demDob,
          l.demBorn(
            DateFormat.yMMMMd(l.formatLocale).format(born),
            yearsOld(born),
          ),
        ),
        (l.demSex, l.gender('male')),
        (l.demGender, 'Man'),
        (l.demLanguage, l.demAlsoSpeaks('Spanish', 'English')),
        (l.demWhere, 'Barrio La Ceiba, house 14'),
        (l.demPhone, '+504 9812 4471'),
        (l.demContact, 'Lucía Ramírez, wife, +504 9812 4470'),
      ];
      final page = find.byType(DemographicsScreen);
      Finder on(Finder f) => find.descendant(of: page, matching: f);
      for (final (label, value) in rows) {
        final k = tester.getTopLeft(on(find.text(label)).first);
        final v = tester.getTopLeft(on(find.text(value)));
        // A phone puts the label on its own line (visit-v42, under 600).
        if (width < 600) {
          expect(v.dy, greaterThan(k.dy), reason: label);
        } else {
          expect(v.dy, k.dy, reason: label);
          expect(v.dx, greaterThan(k.dx), reason: label);
        }
      }
      // In the prototype's order.
      final tops = [
        for (final (label, _) in rows)
          tester.getTopLeft(on(find.text(label)).first).dy,
      ];
      expect(tops, orderedEquals([...tops]..sort()));

      // Social needs: the five domains in the tool's order.
      final domains = [
        for (final d in NeedDomain.values)
          tester.getTopLeft(on(find.text(l.snDomain(d.name)))).dy,
      ];
      expect(domains, orderedEquals([...domains]..sort()));
      expect(domains.first, greaterThan(tops.last));
      double y(Finder f) => tester.getTopLeft(f).dy;
      final living = on(find.text(l.snDomain('living')));
      final transport = on(find.text(l.snDomain('transport')));
      final noNeed = on(find.text(l.snVerdict('noNeed')));
      final need = on(find.text(l.snVerdict('need')));
      expect(noNeed, findsOneWidget);
      expect(need, findsOneWidget);
      final steady = on(
        find.textContaining(
          'Has a steady place to live',
          findRichText: true,
        ),
      );
      final way = on(
        find.textContaining(
          'No way home from the hospital; lives 2 hours away',
          findRichText: true,
        ),
      );
      final dec6 = on(find.text(l.snAsked(day('2026-12-06'))));
      final dec7 = on(find.text(l.snAsked(day('2026-12-07'))));
      if (width < 600) {
        expect(y(noNeed), greaterThan(y(living)));
        expect(y(need), greaterThan(y(transport)));
      } else {
        expect(y(noNeed), closeTo(y(living), 4));
        expect(y(need), closeTo(y(transport), 4));
      }
      expect(y(steady), closeTo(y(noNeed), 4));
      expect(y(way), closeTo(y(need), 4));
      expect(y(dec6), closeTo(y(steady), 4));
      expect(y(dec7), closeTo(y(way), 4));
      // Food, utilities and safety were not asked.
      expect(on(find.text(l.historyNotAsked)), findsNWidgets(3));
      for (final d in ['food', 'utilities', 'safety']) {
        final row = y(on(find.text(l.snDomain(d))));
        expect(
          find
              .text(l.historyNotAsked)
              .evaluate()
              .map((e) => tester.getTopLeft(find.byWidget(e.widget)).dy)
              .any((t) => width < 600 ? t > row && t < row + 40 : t == row),
          isTrue,
          reason: d,
        );
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the banner opens Demographics and the menu marks it', (
    tester,
  ) async {
    await open(tester, 1440);
    await tester.tap(find.text(l.bannerDemographics));
    await load(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(OverviewScreen), findsNothing);
    expect(find.byType(DemographicsScreen), findsOneWidget);
    expect(marked(tester, l.menuDemographics), isTrue);
    expect(marked(tester, l.menuOverview), isFalse);
  });

  testWidgets('a social need is not on the problem lists', (tester) async {
    await open(tester, 1440, height: 1600);
    expect(find.textContaining('No way home'), findsNothing);
    await tester.tap(find.text(l.menuHistory));
    await load(tester);
    await tester.pump(const Duration(seconds: 1));
    await load(tester);
    expect(find.byType(OverviewScreen), findsNothing);
    expect(find.byType(HistoryScreen), findsOneWidget);
    expect(find.text('Hypertension'), findsWidgets);
    expect(find.textContaining('No way home'), findsNothing);
  });

  const sdoh = 'http://hl7.org/fhir/us/core/CodeSystem/us-core-category';
  // The clinician's call on an area (an SDOHCC Observation Assessment).
  Observation assessed(
    String id,
    String pid,
    NeedDomain area,
    String day, {
    bool? need,
    String? words,
    String? absent,
    String status = 'final',
  }) => Observation(
    id: FhirId(id),
    status: ObservationStatus(status),
    category: [_code(sdoh, 'sdoh')],
    code: _code('http://snomed.info/sct', needFinding[area]!),
    subject: Reference(reference: FhirString('Patient/$pid')),
    effectiveX: FhirDateTime.fromString('2026-12-$day'),
    valueX: need == null ? null : FhirBoolean(need),
    note: words == null ? null : [Annotation(text: FhirMarkdown(words))],
    dataAbsentReason: absent == null
        ? null
        : _code(
            'http://terminology.hl7.org/CodeSystem/data-absent-reason',
            absent,
          ),
  );
  Condition need(
    String id,
    String pid,
    String words, {
    String status = 'active',
    String? from,
    String? verification,
  }) =>
      buildCondition(
        id: id,
        patientId: pid,
        clinicalStatus: status,
        displayText: words,
      ).copyWith(
        category: [
          _code(
            'http://hl7.org/fhir/us/core/CodeSystem/condition-category',
            'health-concern',
          ),
          _code(sdoh, 'sdoh'),
        ],
        verificationStatus: verification == null
            ? null
            : _code(_conditionVerification, verification),
        evidence: from == null
            ? null
            : [
                ConditionEvidence(
                  detail: [
                    Reference(reference: FhirString('Observation/$from')),
                  ],
                ),
              ],
      );

  testWidgets('what Demographics & social needs shows and what it does not', (
    tester,
  ) async {
    const pid = 'p1';
    await open(
      tester,
      1440,
      height: 2400,
      patientId: pid,
      page: 'demographics',
      seed: [
        Patient(
          id: FhirId(pid),
          // The official name, wherever it is in the list; an old name is
          // not one they are known by now.
          name: [
            HumanName(
              use: NameUse.usual,
              given: [FhirString('Jeff')],
              family: FhirString('Ramírez'),
            ),
            HumanName(
              use: NameUse.official,
              given: [FhirString('Jefferson'), FhirString('Andrés')],
              family: FhirString('Ramírez López'),
            ),
            HumanName(use: NameUse.old, text: FhirString('Old Name')),
            HumanName(text: FhirString('El Techero')),
          ],
          // About 40, estimated this year: the birth year it implies,
          // marked as a guess.
          birthDate: FhirDate.fromString('${DateTime.now().year - 40}'),
          extension_: [
            FhirExtension(
              url: FhirUri(birthDateEstimatedUrl),
              valueX: FhirBoolean(true),
            ),
          ],
          // None marked preferred: every language as recorded.
          communication: [
            PatientCommunication(
              language: CodeableConcept(text: FhirString('Garifuna')),
            ),
            PatientCommunication(
              language: CodeableConcept(
                coding: [
                  Coding(
                    system: FhirUri('urn:ietf:bcp:47'),
                    code: FhirCode('es'),
                    display: FhirString('Spanish'),
                  ),
                ],
              ),
            ),
          ],
          address: [
            Address(
              line: [FhirString('House 14')],
              city: FhirString('La Ceiba'),
              country: FhirString('HN'),
            ),
            Address(use: AddressUse.old, text: FhirString('Old house')),
          ],
          telecom: [
            ContactPoint(
              system: ContactPointSystem.email,
              value: FhirString('j@example.org'),
            ),
            ContactPoint(
              system: ContactPointSystem.phone,
              value: FhirString('+504 1111 1111'),
            ),
            ContactPoint(
              system: ContactPointSystem.phone,
              use: ContactPointUse.old,
              value: FhirString('+504 0000 0000'),
            ),
          ],
          contact: [
            PatientContact(
              relationship: [CodeableConcept(text: FhirString('neighbour'))],
              telecom: [
                ContactPoint(
                  system: ContactPointSystem.phone,
                  value: FhirString('+504 2222 2222'),
                ),
              ],
            ),
          ],
        ),
        // Living: the newest call stands (an entered-in-error one does
        // not), and the need recorded from it says what it is.
        assessed(
          'l1',
          pid,
          NeedDomain.living,
          '06',
          need: false,
          words: 'Steady',
        ),
        assessed('l2', pid, NeedDomain.living, '08', need: true),
        assessed(
          'l3',
          pid,
          NeedDomain.living,
          '09',
          need: false,
          words: 'Wrong',
          status: 'entered-in-error',
        ),
        need('n1', pid, 'Rent two months late', from: 'l2'),
        // Food: no need, in the clinician's words.
        assessed(
          'f1',
          pid,
          NeedDomain.food,
          '07',
          need: false,
          words: "Eats at her sister's",
        ),
        // Transportation: declined.
        assessed(
          't1',
          pid,
          NeedDomain.transport,
          '07',
          absent: 'asked-declined',
        ),
        // Utilities: a record with no call (not known) is not a call.
        assessed(
          'u1',
          pid,
          NeedDomain.utilities,
          '07',
          absent: 'asked-unknown',
        ),
        // Safety: a need, in the clinician's words.
        assessed(
          's1',
          pid,
          NeedDomain.safety,
          '07',
          need: true,
          words: 'Partner threatens her',
        ),
        // A need from no assessment has its own row; one over, refuted or
        // not social has none.
        need('n2', pid, 'Unemployed since the storm'),
        need('n3', pid, 'Was homeless', status: 'resolved'),
        need('n4', pid, 'Not true', verification: 'refuted'),
      ],
    );
    final page = find.byType(DemographicsScreen);
    Finder on(Finder f) => find.descendant(of: page, matching: f);
    double y(Finder f) => tester.getTopLeft(f).dy;
    void row(String label, Finder value) {
      expect(value, findsOneWidget, reason: label);
      expect(
        y(value),
        closeTo(y(on(find.text(label)).first), 4),
        reason: label,
      );
    }

    row(l.demGiven, on(find.text('Jefferson Andrés')));
    row(l.demFamily, on(find.text('Ramírez López')));
    row(l.demAka, on(find.text('Jeff Ramírez; El Techero')));
    row(l.demDob, on(find.text(l.demAgeEstimated(l.ptAge(40, 'years')))));
    // The guessed year is never shown as a date of birth, here or in the
    // banner; the banner says "about" and the age.
    expect(find.textContaining('${DateTime.now().year - 40}'), findsNothing);
    expect(
      find.textContaining('${l.bannerDob} ', findRichText: true),
      findsNothing,
    );
    expect(
      find.text(l.ptAbout(l.ptAge(40, 'years')), findRichText: true),
      findsOneWidget,
    );
    row(l.demSex, on(find.text(l.demNotRecorded)).at(0));
    row(l.demGender, on(find.text(l.demNotRecorded)).at(1));
    expect(on(find.text(l.demNotRecorded)), findsNWidgets(2));
    row(l.demLanguage, on(find.text('Garifuna, Spanish')));
    row(l.demWhere, on(find.text('House 14, La Ceiba, HN')));
    row(l.demPhone, on(find.text('+504 1111 1111')));
    row(l.demContact, on(find.text('neighbour, +504 2222 2222')));
    expect(find.textContaining('Old'), findsNothing);
    expect(find.textContaining('example.org'), findsNothing);
    expect(find.textContaining('0000'), findsNothing);

    Finder said(String words) =>
        on(find.textContaining(words, findRichText: true));
    String? tag(Finder words) {
      for (final v in ['need', 'noNeed', 'declined']) {
        final t = on(find.text(l.snVerdict(v)));
        if (t.evaluate().any(
          (e) => (y(find.byWidget(e.widget)) - y(words)).abs() < 4,
        )) {
          return v;
        }
      }
      return null;
    }

    final living = said('Rent two months late');
    row(l.snDomain('living'), living);
    expect(tag(living), 'need');
    expect(find.textContaining('Steady'), findsNothing);
    expect(find.textContaining('Wrong'), findsNothing);
    expect(
      y(on(find.text(l.snAsked(day('2026-12-08'))))),
      closeTo(y(living), 4),
    );
    final food = said("Eats at her sister's");
    row(l.snDomain('food'), food);
    expect(tag(food), 'noNeed');
    final transport = on(find.text(l.snVerdict('declined')));
    row(l.snDomain('transport'), transport);
    // Declined says so once, not again as the reason code.
    expect(find.textContaining('asked-declined'), findsNothing);
    row(l.snDomain('utilities'), on(find.text(l.historyNotAsked)));
    expect(find.textContaining('asked-unknown'), findsNothing);
    final safety = said('Partner threatens her');
    row(l.snDomain('safety'), safety);
    expect(tag(safety), 'need');
    final other = on(find.text('Unemployed since the storm'));
    row('Unemployed since the storm', other);
    expect(y(other), greaterThan(y(safety)));
    expect(find.textContaining('homeless'), findsNothing);
    expect(find.textContaining('Not true'), findsNothing);

    // A current social need is on neither problem list.
    for (final menu in [l.menuOverview, l.menuHistory]) {
      await tester.tap(
        find
            .descendant(of: find.byType(InkWell), matching: find.text(menu))
            .first,
      );
      // The page change waits on the store, then animates.
      await load(tester);
      await tester.pump(const Duration(seconds: 1));
      await load(tester);
      expect(find.byType(DemographicsScreen), findsNothing);
      expect(find.text('Unemployed since the storm'), findsNothing);
      expect(find.text('Rent two months late'), findsNothing);
      // One that is over is past history.
      expect(
        find.text('Was homeless'),
        menu == l.menuHistory ? findsOneWidget : findsNothing,
      );
    }
    expect(find.byType(HistoryScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('more of what Demographics shows', (tester) async {
    const pid = 'p2';
    await open(
      tester,
      1440,
      height: 2400,
      patientId: pid,
      page: 'demographics',
      seed: [
        buildPatient(id: pid, birthDate: '1982-03').copyWith(
          // A name written whole; US Core's gender identity extension.
          // A former name first in the list is not their name.
          name: [
            HumanName(
              given: [FhirString('Former')],
              family: FhirString('Shaw'),
              period: Period(end: FhirDateTime.fromString('2020-07-22')),
            ),
            HumanName(text: FhirString('Jefferson Ramírez')),
          ],
          extension_: [
            FhirExtension(
              url: FhirUri(
                'http://hl7.org/fhir/us/core/StructureDefinition/'
                'us-core-genderIdentity',
              ),
              valueX: CodeableConcept(text: FhirString('Woman')),
            ),
          ],
        ),
      ],
    );
    final page = find.byType(DemographicsScreen);
    Finder on(Finder f) => find.descendant(of: page, matching: f);
    double y(Finder f) => tester.getTopLeft(f).dy;
    expect(
      on(find.text(DateFormat.yMMMM(l.formatLocale).format(DateTime(1982, 3)))),
      findsOneWidget,
    );
    expect(
      y(on(find.text('Jefferson Ramírez'))),
      y(on(find.text(l.demName))),
    );
    expect(on(find.text(l.demGiven)), findsNothing);
    expect(find.textContaining('Shaw'), findsNothing);
    expect(
      y(on(find.text('Woman'))),
      y(on(find.text(l.demGender))),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Demographics shows only what is current', (tester) async {
    const pid = 'p3';
    final over = Period(end: FhirDateTime.fromString('2020-01-31'));
    ContactPoint phone(String v, [Period? p]) => ContactPoint(
      system: ContactPointSystem.phone,
      value: FhirString(v),
      period: p,
    );
    await open(
      tester,
      1440,
      height: 2400,
      patientId: pid,
      page: 'demographics',
      seed: [
        buildPatient(id: pid, birthDate: '1982').copyWith(
          address: [
            Address(text: FhirString('Old house'), period: over),
            Address(use: AddressUse.work, text: FhirString('The office')),
            Address(use: AddressUse.home, text: FhirString('Barrio Sur')),
          ],
          telecom: [phone('+504 1111', over), phone('+504 2222')],
          contact: [
            PatientContact(
              name: HumanName(text: FhirString('Ex Partner')),
              period: over,
            ),
            PatientContact(name: HumanName(text: FhirString('Ana Ruiz'))),
          ],
        ),
      ],
    );
    final page = find.byType(DemographicsScreen);
    Finder on(Finder f) => find.descendant(of: page, matching: f);
    for (final gone in ['Old house', 'The office', '+504 1111', 'Ex Partner']) {
      expect(find.textContaining(gone), findsNothing, reason: gone);
    }
    for (final shown in ['Barrio Sur', '+504 2222', 'Ana Ruiz']) {
      expect(on(find.textContaining(shown)), findsOneWidget, reason: shown);
    }
    // Born in 1982 only: 43 or 44, so no age on the banner.
    for (final years in [43, 44, 45]) {
      expect(find.text(l.bannerAge(years)), findsNothing);
    }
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

/// The patient's allergy list as the app stores it (bumblebee
/// BumblebeeAllergyList): [entries] are allergy ids; [reason] an
/// empty-reason code with [why] in words.
FhirList _allergyList(
  String patientId, {
  required String date,
  String? by,
  List<String> entries = const [],
  String? reason,
  String? why,
}) => FhirList(
  id: FhirId('allergies-$patientId'),
  status: ListStatus('current'),
  mode: ListMode('working'),
  code: _code(_loinc, '52472-8'),
  subject: Reference(reference: FhirString('Patient/$patientId')),
  date: FhirDateTime.fromString(date),
  source: Reference(
    reference: FhirString('Practitioner/dr'),
    display: by == null ? null : FhirString(by),
  ),
  entry: [
    for (final e in entries)
      ListEntry(
        item: Reference(reference: FhirString('AllergyIntolerance/$e')),
      ),
  ],
  emptyReason: reason == null
      ? null
      : CodeableConcept(
          coding: [
            Coding(
              system: FhirUri(
                'http://terminology.hl7.org/CodeSystem/list-empty-reason',
              ),
              code: FhirCode(reason),
            ),
          ],
          text: why == null ? null : FhirString(why),
        ),
);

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

/// A day as the chart writes it: always with its year (NHS CUI Date
/// Display D+Ta-0004).
String day(String iso) {
  final t = DateTime.parse(iso);
  return DateFormat.yMMMd('en').format(iso.length > 10 ? t.toLocal() : t);
}

/// A time as the Orders page writes it.
String at(String iso) =>
    '${day(iso)} ${DateFormat.Hm('en').format(DateTime.parse(iso).toLocal())}';

/// Types [text] into the note box in sight, in place of what it held, as
/// enterText does into a TextField (flutter_quill_test).
Future<void> typeNote(WidgetTester tester, String text) async {
  final f = find.byType(QuillEditor);
  await tester.quillGiveFocus(f);
  await tester.quillUpdateEditingValueWithSelection(
    f,
    '$text\n',
    TextSelection.collapsed(offset: text.length),
  );
}

/// The words of each note box in sight.
List<String> noteShown(WidgetTester tester) => [
  for (final e in tester.widgetList<QuillEditor>(find.byType(QuillEditor)))
    e.controller.document.toPlainText(),
];
