import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/demo_patient.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/routing/router.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/security/sign_in_audit.dart';
import 'package:scarab/features/chart/note_writer.dart';
import 'package:scarab/features/chart/screens/notes_screen.dart';
import 'package:scarab/features/chart/widgets/write_pane.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/providers/store_provider.dart';

import '../../../helpers/helpers.dart';

/// Saving and signing a progress note in the note pane (the-tinkering
/// visit-v50, accepted 2026-12-12), on the fake patient, at the
/// prototype's three widths.
void main() {
  const id = 'a8f59b39-fd98-51c1-98cc-09c3315fbad8';
  final l = lookupAppLocalizations(const Locale('en'));
  const me = AuditPerson(
    practitionerId: 'pr-osei',
    personId: 'person-osei',
    name: 'Dr. B. Osei',
  );

  // The tabs' words measured in the font a phone draws them in (Roboto,
  // Material's default on Android), not the test font's square glyphs.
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
  });

  /// Lets the store's reads and writes finish: they run outside the
  /// test's fake time. Fake time moves on too, past the pause before a
  /// save.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// The demo patient in a store with no checks, made outside the fake
  /// clock.
  Future<DeviceStore> demoDevice(WidgetTester tester) async =>
      (await tester.runAsync(_loadDemo))!;

  /// The demo patient, as a clinician sees it.
  Future<FhirStore> demoStore(WidgetTester tester) async =>
      (await tester.runAsync(
        () async => memoryStore(device: await _loadDemo()),
      ))!;

  Future<void> open(
    WidgetTester tester,
    FhirStore store,
    double width, {
    String page = 'overview',
    Locale locale = const Locale('en'),
    double height = 900,
  }) async {
    tester.view.physicalSize = Size(width, height) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fhirStoreProvider.overrideWithValue(store),
          chartLogProvider.overrideWithValue(RecordingChartLog()),
          noteAuthorProvider.overrideWithValue(me),
        ],
        child: MaterialApp.router(
          locale: locale,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: AppRouter().config(
            deepLinkBuilder: (_) => DeepLink.path('/patient/$id/$page'),
          ),
        ),
      ),
    );
    await settle(tester);
    // Phones and tablets open the note from the bar or the button.
    if (find.byType(WritePane).evaluate().isEmpty) {
      await tester.tap(
        find.text(lookupAppLocalizations(locale).writeNote).last,
      );
      await settle(tester);
    }
    expect(find.byType(WritePane), findsOneWidget);
  }

  /// Closes the app: the next [open] starts from the store alone.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  }

  Future<List<DocumentReference>> mine(
    WidgetTester tester,
    FhirStore store,
  ) async => [
    for (final r in (await tester.runAsync(
      () => store.search(
        resourceType: 'DocumentReference',
        parameters: {
          'subject': ['Patient/$id'],
        },
      ),
    ))!)
      if (r is DocumentReference &&
          (r.author ?? []).any(
            (a) => a.reference?.valueString == 'Practitioner/pr-osei',
          ))
        r,
  ];

  String words(DocumentReference d) => utf8.decode(
    base64.decode(d.content.single.attachment.data!.valueString!),
  );

  Finder box(int i) => find
      .descendant(
        of: find.byType(WritePane),
        matching: find.byType(TextField),
      )
      .at(i);

  /// The box of the part named [name] (its Semantics label).
  Finder part(String name) => find.descendant(
    of: find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.label == name,
    ),
    matching: find.byType(TextField),
  );

  ButtonStyleButton signNote(WidgetTester tester) =>
      tester.widget<ButtonStyleButton>(
        find.ancestor(
          of: find.text(l.noteSign),
          matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
        ),
      );

  String hm(DateTime t) => DateFormat.Hm('en').format(t.toLocal());

  for (final width in [390.0, 820.0, 1440.0]) {
    testWidgets('a note is saved as it is typed and signed once, at $width', (
      tester,
    ) async {
      final store = await demoStore(tester);
      await open(tester, store, width);

      // All three parts' tabs in sight, inside the pane.
      final pane = tester.getRect(find.byType(WritePane));
      for (final t in [l.tabIntervalHistory, l.tabExam, l.tabAssessmentPlan]) {
        final r = tester.getRect(
          find.descendant(of: find.byType(WritePane), matching: find.text(t)),
        );
        expect(
          pane.contains(r.topLeft) &&
              pane.contains(r.bottomRight - const Offset(1, 1)),
          isTrue,
          reason: '$t at $r in $pane',
        );
        // Whole: not faded, not cut short.
        final p = tester.renderObject<RenderParagraph>(
          find.descendant(of: find.byType(TabBar), matching: find.text(t)),
        );
        expect(
          p.didExceedMaxLines || p.debugHasOverflowShader,
          isFalse,
          reason: '$t is cut off at $width',
        );
      }

      // Nothing written: nothing to sign.
      expect(find.text(l.noteNothingWritten), findsOneWidget);
      expect(signNote(tester).onPressed, isNull);

      await tester.enterText(box(0), 'Slept well. Chest tube draining less.');
      await settle(tester);
      var notes = await mine(tester, store);
      expect(notes, hasLength(1));
      final draft = notes.single;
      expect(draft.docStatus?.valueString, 'preliminary');
      expect(draft.status.valueString, 'current');
      expect(draft.authenticator, isNull);
      expect(
        words(draft),
        '${l.tabIntervalHistory}\nSlept well. Chest tube draining less.',
      );
      expect(draft.meta?.profile?.single.valueString, noteProfile);
      expect(draft.type?.coding?.single.code?.valueString, '11506-3');
      expect(draft.subject?.reference?.valueString, 'Patient/$id');
      expect(
        draft.context?.encounter?.single.reference?.valueString,
        startsWith('Encounter/'),
      );
      // The fake patient is test data; so is a note about it.
      expect(isTestRecord(draft), isTrue);
      expect(
        find.text(l.noteDraftSaved(hm(draft.date!.valueDateTime!))),
        findsOneWidget,
      );
      expect(signNote(tester).onPressed, isNotNull);

      // The app closes and opens again: the draft is back where it was.
      await close(tester);
      await open(tester, store, width);
      expect(
        tester.widget<TextField>(box(0)).controller!.text,
        'Slept well. Chest tube draining less.',
      );
      expect(
        find.text(l.noteDraftSaved(hm(draft.date!.valueDateTime!))),
        findsOneWidget,
      );

      // Sign asks first, in the pane; Cancel keeps the note.
      await tester.tap(find.text(l.noteSign));
      await settle(tester);
      expect(find.text(l.noteSignAsk('Dr. B. Osei')), findsOneWidget);
      await tester.tap(find.text(l.cancel));
      await settle(tester);
      expect(find.text(l.noteSign), findsOneWidget);
      expect(
        tester.widget<TextField>(box(0)).controller!.text,
        isNotEmpty,
      );

      // Typing while the question shows takes it back.
      await tester.tap(find.text(l.noteSign));
      await settle(tester);
      await tester.enterText(
        box(0),
        'Slept well. Chest tube draining less. Pain 3/10.',
      );
      await settle(tester);
      expect(find.text(l.noteSignAsk('Dr. B. Osei')), findsNothing);
      expect(find.text(l.noteSign), findsOneWidget);

      // Signed: final, its signer, the same record; the pane empties.
      await tester.tap(find.text(l.noteSign));
      await settle(tester);
      await tester.tap(find.text(l.noteSignConfirm));
      await settle(tester);
      notes = await mine(tester, store);
      expect(notes, hasLength(1));
      final signed = notes.single;
      expect(signed.id?.valueString, draft.id?.valueString);
      expect(signed.docStatus?.valueString, 'final');
      expect(
        signed.authenticator?.reference?.valueString,
        'Practitioner/pr-osei',
      );
      expect(
        words(signed),
        '${l.tabIntervalHistory}\n'
        'Slept well. Chest tube draining less. Pain 3/10.',
      );
      expect(tester.widget<TextField>(box(0)).controller!.text, isEmpty);
      expect(
        find.text(l.noteSigned(hm(signed.date!.valueDateTime!))),
        findsOneWidget,
      );
      expect(signNote(tester).onPressed, isNull);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Notes shows a draft marked, and the signed note unmarked', (
    tester,
  ) async {
    final store = await demoStore(tester);
    await open(tester, store, 1440, page: 'notes');
    expect(find.byType(NotesScreen), findsOneWidget);
    await tester.enterText(box(0), 'Slept well.');
    await tester.tap(
      find.descendant(
        of: find.byType(WritePane),
        matching: find.text(l.tabAssessmentPlan),
      ),
    );
    await settle(tester);
    await tester.enterText(part(l.tabAssessmentPlan), 'Keep chest tube.');
    await settle(tester);
    expect(find.text(l.notesPreliminary), findsWidgets);
    // The list's preview is the words, not the part's name.
    expect(find.text('Slept well.'), findsWidgets);
    expect(
      find.text(
        '${l.tabIntervalHistory}\nSlept well.\n\n'
        '${l.tabAssessmentPlan}\nKeep chest tube.',
        findRichText: true,
      ),
      findsWidgets,
    );
    await tester.tap(find.text(l.noteSign));
    await settle(tester);
    await tester.tap(find.text(l.noteSignConfirm));
    await settle(tester);
    expect(find.text(l.notesPreliminary), findsNothing);
    expect(find.text('Slept well.'), findsWidgets);
  });

  testWidgets('words that are only spaces make no draft; typed then deleted, '
      'the draft goes', (tester) async {
    final store = await demoStore(tester);
    await open(tester, store, 1440);
    await tester.enterText(box(0), '   ');
    await settle(tester);
    expect(await mine(tester, store), isEmpty);
    expect(find.text(l.noteNothingWritten), findsOneWidget);
    await tester.enterText(box(0), 'x');
    await settle(tester);
    expect(await mine(tester, store), hasLength(1));
    await tester.enterText(box(0), '');
    await settle(tester);
    expect(await mine(tester, store), isEmpty);
    expect(find.text(l.noteNothingWritten), findsOneWidget);
  });

  testWidgets('closing the pane before the pause still saves', (
    tester,
  ) async {
    final store = await demoStore(tester);
    await open(tester, store, 1440);
    await tester.enterText(box(0), 'Typed, then closed at once.');
    await tester.tap(find.byTooltip(l.closeNote));
    await close(tester);
    final notes = await mine(tester, store);
    expect(notes, hasLength(1));
    expect(words(notes.single), contains('Typed, then closed at once.'));
  });

  testWidgets('closing the chart while signing leaves the signed note '
      'alone, not a draft copy beside it', (tester) async {
    final store = await demoStore(tester);
    await open(tester, store, 1440);
    await tester.enterText(box(0), 'First words.');
    await settle(tester);
    // More words, signed before the pause ends, then the chart closes.
    await tester.enterText(box(0), 'First words. More.');
    await tester.pump();
    await tester.tap(find.text(l.noteSign));
    await tester.pump();
    await tester.tap(find.text(l.noteSignConfirm));
    await tester.pump();
    await close(tester);
    final notes = await mine(tester, store);
    expect(notes, hasLength(1));
    expect(notes.single.docStatus?.valueString, 'final');
    expect(words(notes.single), contains('First words. More.'));
  });

  testWidgets('while a signature is written the parts cannot be typed in, '
      'so nothing typed then is wiped', (tester) async {
    final store = await demoStore(tester);
    await open(tester, store, 1440);
    await tester.enterText(box(0), 'First words.');
    await settle(tester);
    await tester.tap(find.text(l.noteSign));
    await settle(tester);
    await tester.tap(find.text(l.noteSignConfirm));
    await tester.pump();
    expect(find.text(l.noteSigning), findsOneWidget);
    expect(tester.widget<TextField>(box(0)).readOnly, isTrue);
    await settle(tester);
    expect(tester.widget<TextField>(box(0)).readOnly, isFalse);
    final notes = await mine(tester, store);
    expect(notes.single.docStatus?.valueString, 'final');
  });

  testWidgets('a draft written in French reopens in its parts with the app '
      'in English, and stays French', (tester) async {
    final store = await demoStore(tester);
    final fr = lookupAppLocalizations(const Locale('fr'));
    final names = [fr.tabIntervalHistory, fr.tabExam, fr.tabAssessmentPlan];
    await tester.runAsync(
      () => store.create(
        ProgressNote(
          patientId: id,
          author: me,
          names: names,
          parts: const ['A dormi.', 'Abdomen souple.', 'Continuer.'],
          language: 'fr',
        ).record(DateTime(2026, 12, 8, 7)),
      ),
    );
    await open(tester, store, 1440);
    expect(tester.widget<TextField>(box(0)).controller!.text, 'A dormi.');
    await tester.tap(find.text(l.tabExam));
    await settle(tester);
    expect(
      tester.widget<TextField>(part(l.tabExam)).controller!.text,
      'Abdomen souple.',
    );
    await tester.enterText(part(l.tabExam), 'Abdomen souple. Pas de douleur.');
    await settle(tester);
    final note = (await mine(tester, store)).single;
    expect(note.content.single.attachment.language?.valueString, 'fr');
    expect(
      words(note),
      '${names[0]}\nA dormi.\n\n${names[1]}\nAbdomen souple. Pas de '
      'douleur.\n\n${names[2]}\nContinuer.',
    );
  });

  testWidgets('a save that fails says so', (tester) async {
    final store = _FailingStore(device: await demoDevice(tester));
    await open(tester, store, 1440);
    await tester.enterText(box(0), 'Words that will not save.');
    await settle(tester);
    expect(find.text(l.noteNotSaved), findsOneWidget);
    final live = tester.widget<Semantics>(
      find
          .ancestor(
            of: find.text(l.noteNotSaved),
            matching: find.byType(Semantics),
          )
          .first,
    );
    expect(live.properties.liveRegion, isTrue);
  });

  testWidgets("on a 390-wide phone the three parts' names are in sight and "
      'whole in every language', (tester) async {
    final store = await demoStore(tester);
    for (final locale in AppLocalizations.supportedLocales) {
      final x = lookupAppLocalizations(locale);
      await open(tester, store, 390, locale: locale);
      final pane = tester.getRect(find.byType(WritePane));
      for (final t in [x.tabIntervalHistory, x.tabExam, x.tabAssessmentPlan]) {
        final name = find.descendant(
          of: find.byType(TabBar),
          matching: find.text(t),
        );
        final r = tester.getRect(name);
        expect(
          pane.contains(r.topLeft) &&
              pane.contains(r.bottomRight - const Offset(1, 1)),
          isTrue,
          reason: '${locale.languageCode}: $t at $r in $pane',
        );
        final p = tester.renderObject<RenderParagraph>(name);
        expect(
          p.didExceedMaxLines || p.debugHasOverflowShader,
          isFalse,
          reason: '${locale.languageCode}: $t is cut off',
        );
      }
      await close(tester);
    }
  });

  // Grey 2026-12-20 (the tabs scrolled out of sight): on a small phone the
  // pane opens tall enough for its tabs, four lines of box and Sign note,
  // all in sight without scrolling.
  testWidgets('on a small phone (360 x 640) the tabs, the box and Sign note '
      'are all in sight, in every language', (tester) async {
    final store = await demoStore(tester);
    for (final locale in AppLocalizations.supportedLocales) {
      final x = lookupAppLocalizations(locale);
      await open(tester, store, 360, height: 640, locale: locale);
      // The phone's own bars: status 24 at the top, three-button
      // navigation 48 at the bottom.
      tester.view.padding = const FakeViewPadding(top: 48, bottom: 96);
      tester.view.viewPadding = tester.view.padding;
      await settle(tester);
      final pane = tester.getRect(find.byType(WritePane));
      final r = tester.getRect(find.byType(TabBarView));
      // Four lines of text (96) and the box's padding (12 above, 12 below).
      expect(r.height, greaterThanOrEqualTo(120), reason: '$locale: $r');
      await tester.enterText(box(0), 'Words.');
      await settle(tester);
      for (final f in [find.byType(TabBar), find.text(x.noteSign)]) {
        final s = tester.getRect(f);
        expect(
          s.top >= pane.top - 0.5 && s.bottom <= pane.bottom + 0.5,
          isTrue,
          reason: '$locale: $f at $s in $pane',
        );
      }
      await tester.tap(find.text(x.noteSign));
      await tester.pump();
      expect(find.text(x.noteSignConfirm), findsOneWidget, reason: '$locale');
      await tester.tap(find.text(x.cancel));
      await settle(tester);
      await close(tester);
    }
  });

  testWidgets('another note type shows no Sign', (tester) async {
    final store = await demoStore(tester);
    await open(tester, store, 1440);
    await tester.enterText(box(0), 'Progress words.');
    await settle(tester);
    await tester.tap(find.text(l.noteProgress));
    await settle(tester);
    await tester.tap(find.text(l.noteProcedure).last);
    await settle(tester);
    expect(find.text(l.noteSign), findsNothing);
    expect(find.text(l.noteDraftSaved(''), findRichText: true), findsNothing);
  });

  testWidgets('focus: Sign when asked, Sign note after Cancel, the first '
      'part once signed', (tester) async {
    final store = await demoStore(tester);
    await open(tester, store, 1440);
    await tester.enterText(box(0), 'Words.');
    await settle(tester);
    await tester.tap(find.text(l.noteSign));
    await settle(tester);
    bool focused(String label) =>
        tester
            .widget<ButtonStyleButton>(
              find.ancestor(
                of: find.text(label),
                matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
              ),
            )
            .focusNode ==
        FocusManager.instance.primaryFocus;
    expect(focused(l.noteSignConfirm), isTrue);
    await tester.tap(find.text(l.cancel));
    await settle(tester);
    expect(focused(l.noteSign), isTrue);
    await tester.tap(find.text(l.noteSign));
    await settle(tester);
    await tester.tap(find.text(l.noteSignConfirm));
    await settle(tester);
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<TextField>()
          ?.controller,
      same(tester.widget<TextField>(box(0)).controller),
    );
  });

  test('a draft written here reads back into its parts', () {
    final names = [l.tabIntervalHistory, l.tabExam, l.tabAssessmentPlan];
    final note = ProgressNote(
      patientId: id,
      author: me,
      names: names,
      parts: const ['Slept.\nAte.', '', 'Plan: home.\nPhysical exam'],
      language: 'en',
    );
    expect(
      note.text,
      '${names[0]}\nSlept.\nAte.\n\n${names[2]}\nPlan: home.\nPhysical exam',
    );
    // "Physical exam" after the plan is words, not a part's name.
    expect(ProgressNote.partsOf(note.text, names), [
      'Slept.\nAte.',
      '',
      'Plan: home.\nPhysical exam',
    ]);
    // A draft written elsewhere, with no names: all in the first part.
    expect(ProgressNote.partsOf('Just words', names), ['Just words', '', '']);
    // An earlier part's name, even after a blank line, stays words.
    final earlier = ProgressNote(
      patientId: id,
      author: me,
      names: names,
      parts: ['A', '', 'x\n\n${names[0]}\ny'],
      language: 'en',
    );
    expect(ProgressNote.partsOf(earlier.text, names), [
      'A',
      '',
      'x\n\n${names[0]}\ny',
    ]);
    // A later part's name on its own line inside a part stays words.
    final inside = ProgressNote(
      patientId: id,
      author: me,
      names: names,
      parts: ['', 'x\n${names[2]}\ny', ''],
      language: 'en',
    );
    expect(ProgressNote.partsOf(inside.text, names), [
      '',
      'x\n${names[2]}\ny',
      '',
    ]);
    // The phone's own offset, written as RFC 3339 wants it.
    final t = DateTime.utc(2026, 12, 8, 13, 40).toLocal();
    final o = t.timeZoneOffset;
    String two(int n) => n.toString().padLeft(2, '0');
    expect(
      offsetTime(DateTime.utc(2026, 12, 8, 13, 40)),
      '${t.year}-${two(t.month)}-${two(t.day)}T${two(t.hour)}:'
      '${two(t.minute)}:00${o.isNegative ? '-' : '+'}'
      '${two(o.inHours.abs())}:${two(o.inMinutes.abs() % 60)}',
    );
  });
}

/// A store whose writes all fail, as a full disk would.
class _FailingStore extends FhirStore {
  _FailingStore({required super.device})
    : super(
        personId: testPersonId,
        access: clinicianAccess,
        onRefused: (_) {},
      );

  @override
  Future<Resource> create(Resource resource) =>
      Future.error(StateError('disk full'));

  @override
  Future<Resource> update(Resource resource) =>
      Future.error(StateError('disk full'));
}

Future<DeviceStore> _loadDemo() async {
  final d = await memoryDevice();
  await loadDemoPatient(d, File('assets/demo_patient.json').readAsStringSync());
  return d;
}
