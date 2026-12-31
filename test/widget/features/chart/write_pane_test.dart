import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart'
    show FontLoader, LogicalKeyboardKey, SystemChannels;
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_quill/quill_delta.dart' show Delta;
import 'package:flutter_quill_test/flutter_quill_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/copied_from_rule.dart'
    show participantTypeSystem;
import 'package:scarab/core/fhir/demo_patient.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/fhir/note_xhtml.dart'
    show noteCopiedLabel, noteWebLink;
import 'package:scarab/core/routing/router.dart';
import 'package:scarab/core/security/person_id.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/security/sign_in_audit.dart';
import 'package:scarab/features/chart/chart_data.dart' show noteXhtml;
import 'package:scarab/features/chart/draft_rebuild.dart';
import 'package:scarab/features/chart/note_writer.dart';
import 'package:scarab/features/chart/screens/notes_screen.dart';
import 'package:scarab/features/chart/widgets/note_piece.dart';
import 'package:scarab/features/chart/widgets/write_pane.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/providers/store_provider.dart';
import 'package:url_launcher/url_launcher.dart' show LaunchMode;

import '../../../helpers/helpers.dart';

/// Saving and signing a progress note in the note pane (the-tinkering
/// visit-v50, accepted 2026-12-12), on the fake patient, at the
/// prototype's three widths.
void main() {
  const id = 'a8f59b39-fd98-51c1-98cc-09c3315fbad8';
  final l = lookupAppLocalizations(const Locale('en'));
  const me = AuditPerson(
    practitionerId: 'pr-osei',
    personId: testPersonId,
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
    bool pane = true,
    DraftClashes? clashes,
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
          draftClashesProvider.overrideWithValue(clashes),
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
    if (!pane) return;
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

  /// The note's plain-text copy.
  String words(DocumentReference d) => utf8.decode(
    base64.decode(
      d.content
          .singleWhere(
            (c) => c.attachment.contentType!.valueString!.startsWith(
              'text/plain',
            ),
          )
          .attachment
          .data!
          .valueString!,
    ),
  );

  /// The note's XHTML copy, read back into its parts' plain words: the
  /// same words as the plain copy, part by part.
  List<String> xhtmlWords(DocumentReference d) => [
    for (final p in noteXhtml(d)!.parts)
      [
        for (final op in p.ops)
          if (op['insert'] case final String s) s,
      ].join().trim(),
  ];

  Finder box(int i) => find
      .descendant(
        of: find.byType(WritePane),
        matching: find.byType(QuillEditor),
      )
      .at(i);

  /// Types [text] into the box [f] in place of what it held, as enterText
  /// does into a TextField (flutter_quill_test).
  Future<void> type(WidgetTester tester, Finder f, String text) async {
    await tester.quillGiveFocus(f);
    // The cursor at the end of the new words (quillUpdateEditingValue
    // leaves it at the old words' length, past the end of shorter ones).
    await tester.quillUpdateEditingValueWithSelection(
      f,
      '$text\n',
      TextSelection.collapsed(offset: text.length),
    );
  }

  /// The words in the box [f], with no formatting.
  String textOf(WidgetTester tester, Finder f) {
    final text = tester
        .widget<QuillEditor>(f)
        .controller
        .document
        .toPlainText();
    return text.substring(0, text.length - 1);
  }

  /// The box of the part named [name] (its Semantics label).
  Finder part(String name) => find.descendant(
    of: find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.label == name,
    ),
    matching: find.byType(QuillEditor),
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

      await type(tester, box(0), 'Slept well. Chest tube draining less.');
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
      // The same words saved first as XHTML, under the part's name.
      expect(
        draft.content.first.attachment.contentType?.valueString,
        'application/xhtml+xml',
      );
      expect(noteXhtml(draft)!.parts.single.name, l.tabIntervalHistory);
      expect(xhtmlWords(draft), ['Slept well. Chest tube draining less.']);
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
        textOf(tester, box(0)),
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
        textOf(tester, box(0)),
        isNotEmpty,
      );

      // Typing while the question shows takes it back.
      await tester.tap(find.text(l.noteSign));
      await settle(tester);
      await type(
        tester,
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
      expect(xhtmlWords(signed), [
        'Slept well. Chest tube draining less. Pain 3/10.',
      ]);
      expect(textOf(tester, box(0)), isEmpty);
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
    await type(tester, box(0), 'Slept well.');
    await tester.tap(
      find.descendant(
        of: find.byType(WritePane),
        matching: find.text(l.tabAssessmentPlan),
      ),
    );
    await settle(tester);
    await type(tester, part(l.tabAssessmentPlan), 'Keep chest tube.');
    await settle(tester);
    expect(find.text(l.notesPreliminary), findsWidgets);
    // The list's preview is the words, not the part's name.
    expect(find.text('Slept well.'), findsWidgets);
    // The reader shows the note as written: each part's name, then its
    // words, from the note's XHTML.
    Finder inNotes(Finder f) =>
        find.descendant(of: find.byType(NotesScreen), matching: f);
    expect(inNotes(find.text(l.tabIntervalHistory)), findsOneWidget);
    expect(inNotes(find.text(l.tabAssessmentPlan)), findsOneWidget);
    expect(
      [
        for (final e in tester.widgetList<QuillEditor>(
          inNotes(find.byType(QuillEditor)),
        ))
          e.controller.document.toPlainText(),
      ],
      ['Slept well.\n', 'Keep chest tube.\n'],
    );
    await tester.tap(find.text(l.noteSign));
    await settle(tester);
    await tester.tap(find.text(l.noteSignConfirm));
    await settle(tester);
    expect(find.text(l.notesPreliminary), findsNothing);
    expect(find.text('Slept well.'), findsWidgets);
  });

  // the-tinkering visit-v53 (accepted 2026-12-26): the underlined A opens
  // one row with exactly the formats note XHTML keeps; a format chosen
  // there is saved with the words.
  testWidgets('the underlined A opens the formatting row; bold is saved '
      'as XHTML', (tester) async {
    final store = await demoStore(tester);
    await open(tester, store, 390);
    expect(find.byType(QuillSimpleToolbar), findsNothing);
    await tester.tap(find.byTooltip(l.textFormatting));
    await settle(tester);
    expect(find.byType(QuillSimpleToolbar), findsOneWidget);
    expect(
      {
        for (final b in tester.widgetList<QuillToolbarToggleStyleButton>(
          find.byType(QuillToolbarToggleStyleButton),
        ))
          b.attribute.key +
              (b.attribute.value is String ? ':${b.attribute.value}' : ''),
      },
      {'bold', 'italic', 'underline', 'strike', 'list:bullet', 'list:ordered'},
    );
    for (final t in [
      QuillToolbarHistoryButton,
      QuillToolbarSearchButton,
      QuillToolbarToggleCheckListButton,
      QuillToolbarSelectHeaderStyleDropdownButton,
    ]) {
      expect(find.byType(t), findsNothing, reason: '$t');
    }
    expect(find.byType(QuillToolbarColorButton), findsNWidgets(2));
    expect(find.byType(QuillToolbarFontFamilyButton), findsOneWidget);
    expect(find.byType(QuillToolbarFontSizeButton), findsOneWidget);
    expect(find.byType(QuillToolbarIndentButton), findsNWidgets(2));
    expect(find.byType(QuillToolbarLinkStyleButton), findsOneWidget);
    expect(find.byType(QuillToolbarClearFormatButton), findsOneWidget);

    await type(tester, box(0), 'Afebrile overnight');
    await settle(tester);
    expect(noteXhtml((await mine(tester, store)).single)!.parts.single.ops, [
      {'insert': 'Afebrile overnight\n'},
    ]);
    // Bold alone, after the words were saved, is saved too.
    await tester.quillUpdateSelection(box(0), 0, 8);
    await tester.tap(
      find.descendant(
        of: find.byType(QuillSimpleToolbar),
        matching: find.byIcon(Icons.format_bold),
      ),
    );
    await settle(tester);
    final note = (await mine(tester, store)).single;
    expect(noteXhtml(note)!.parts.single.ops, [
      {
        'insert': 'Afebrile',
        'attributes': {'bold': true},
      },
      {'insert': ' overnight\n'},
    ]);
    expect(words(note), '${l.tabIntervalHistory}\nAfebrile overnight');
    await tester.tap(find.byTooltip(l.textFormatting));
    await settle(tester);
    expect(find.byType(QuillSimpleToolbar), findsNothing);
  });

  // Review 2026-12-26: a format the writer refuses (here inline code, as
  // Ctrl+` makes) used to stop every save. It is taken off the words on
  // screen, and the note saves.
  testWidgets('a format note XHTML does not keep is taken off and the note '
      'still saves', (tester) async {
    final store = await demoStore(tester);
    await open(tester, store, 1440);
    await type(tester, box(0), 'Heparin stopped');
    await settle(tester);
    final c = tester.widget<QuillEditor>(box(0)).controller
      ..formatText(0, 7, Attribute.inlineCode)
      ..formatText(0, 7, Attribute.bold)
      ..formatText(15, 0, Attribute.blockQuote);
    await settle(tester);
    expect(c.document.toDelta().toJson(), [
      {
        'insert': 'Heparin',
        'attributes': {'bold': true},
      },
      {'insert': ' stopped\n'},
    ]);
    final note = (await mine(tester, store)).single;
    expect(noteXhtml(note)!.parts.single.ops, c.document.toDelta().toJson());
    expect(find.text(l.noteNotSaved), findsNothing);

    // A heading and a list each pass alone; together the writer refuses
    // them (no heading in a list): the save keeps the list. (The editor's
    // own heading button swaps one for the other; a raw edit, as a paste
    // can make, holds both.)
    c.compose(
      Delta()
        ..retain(15)
        ..retain(1, {'header': 2, 'list': 'bullet'}),
      c.selection,
      ChangeSource.local,
    );
    await settle(tester);
    expect(c.document.toDelta().toJson().last, {
      'insert': '\n',
      'attributes': {'list': 'bullet'},
    });
    expect(
      noteXhtml((await mine(tester, store)).single)!.parts.single.ops.last,
      {
        'insert': '\n',
        'attributes': {'list': 'bullet'},
      },
    );
  });

  testWidgets('the plain copy keeps list marks and struck words', (
    tester,
  ) async {
    final store = await demoStore(tester);
    await open(tester, store, 1440);
    await type(tester, box(0), 'Heparin\nLabs');
    await settle(tester);
    tester.widget<QuillEditor>(box(0)).controller
      ..formatText(0, 7, Attribute.strikeThrough)
      ..formatText(0, 12, Attribute.ol);
    await settle(tester);
    expect(
      words((await mine(tester, store)).single),
      '${l.tabIntervalHistory}\n1. ~~Heparin~~\n2. Labs',
    );
  });

  testWidgets('the formatting row formats the part in sight after the tab '
      'changes', (tester) async {
    final store = await demoStore(tester);
    await open(tester, store, 1440);
    Finder tab(String name) => find.descendant(
      of: find.byType(WritePane),
      matching: find.text(name),
    );
    await type(tester, box(0), 'History words');
    await tester.tap(tab(l.tabExam));
    await settle(tester);
    await type(tester, part(l.tabExam), 'Exam words');
    await settle(tester);
    await tester.tap(tab(l.tabIntervalHistory));
    await settle(tester);
    await tester.tap(find.byTooltip(l.textFormatting));
    await settle(tester);
    // Only the tab changes now: nothing else redraws the pane.
    await tester.tap(tab(l.tabExam));
    await settle(tester);
    tester
        .widget<QuillEditor>(part(l.tabExam))
        .controller
        .updateSelection(
          const TextSelection(baseOffset: 0, extentOffset: 4),
          ChangeSource.local,
        );
    await tester.pump();
    await tester.tap(
      find.descendant(
        of: find.byType(QuillSimpleToolbar),
        matching: find.byIcon(Icons.format_bold),
      ),
    );
    await settle(tester);
    final parts = noteXhtml((await mine(tester, store)).single)!.parts;
    expect(parts.map((p) => p.ops), [
      [
        {'insert': 'History words\n'},
      ],
      [
        {
          'insert': 'Exam',
          'attributes': {'bold': true},
        },
        {'insert': ' words\n'},
      ],
    ]);
  });

  testWidgets('a draft reopens with its formatting; one with only plain '
      'words reopens with them', (tester) async {
    final store = await demoStore(tester);
    await open(tester, store, 1440);
    await type(tester, box(0), 'Afebrile overnight');
    await tester.quillUpdateSelection(box(0), 0, 8);
    tester
        .widget<QuillEditor>(box(0))
        .controller
        .formatSelection(
          Attribute.italic,
        );
    await settle(tester);
    await close(tester);
    await open(tester, store, 1440);
    expect(
      tester.widget<QuillEditor>(box(0)).controller.document.toDelta().toJson(),
      [
        {
          'insert': 'Afebrile',
          'attributes': {'italic': true},
        },
        {'insert': ' overnight\n'},
      ],
    );
    await close(tester);

    // A draft with only its text/plain copy (another app's, or one whose
    // XHTML this app refuses).
    final draft = (await mine(tester, store)).single;
    await tester.runAsync(
      () => store.update(
        draft.copyWith(
          content: [
            draft.content.singleWhere(
              (c) => c.attachment.contentType!.valueString!.startsWith(
                'text/plain',
              ),
            ),
          ],
        ),
      ),
    );
    await open(tester, store, 1440);
    expect(textOf(tester, box(0)), 'Afebrile overnight');
  });

  // Second review 2026-12-26.
  DocumentReference withXhtml(DocumentReference d, String xhtml) => d.copyWith(
    content: [
      for (final c in d.content)
        if (c.attachment.contentType!.valueString == 'application/xhtml+xml')
          c.copyWith(
            attachment: c.attachment.copyWith(
              data: FhirBase64Binary(base64.encode(utf8.encode(xhtml))),
            ),
          )
        else
          c,
    ],
  );
  const div = '<div xmlns="http://www.w3.org/1999/xhtml">';

  testWidgets('Notes shows a note whose part has a name and no words', (
    tester,
  ) async {
    final store = await demoStore(tester);
    final names = [l.tabIntervalHistory, l.tabExam, l.tabAssessmentPlan];
    final note = ProgressNote(
      patientId: id,
      author: me,
      names: names,
      parts: const ['Slept.', '', ''],
      language: 'en',
    ).record(DateTime(2026, 12, 8, 7), signed: true);
    await tester.runAsync(
      () => store.create(
        withXhtml(
          note,
          '$div<div><h2>${names[0]}</h2><p>Slept.</p></div>'
          '<div><h2>${names[1]}</h2></div></div>',
        ),
      ),
    );
    await open(tester, store, 1440, page: 'notes');
    await tester.tap(
      find.descendant(
        of: find.byType(NotesScreen),
        matching: find.text('Slept.'),
      ),
    );
    await settle(tester);
    expect(tester.takeException(), isNull);
    final shown = [
      for (final e in tester.widgetList<QuillEditor>(
        find.descendant(
          of: find.byType(NotesScreen),
          matching: find.byType(QuillEditor),
        ),
      ))
        e.controller.document.toPlainText(),
    ];
    expect(shown, ['Slept.\n', '\n']);
  });

  Future<FhirStore> openFormatted(
    WidgetTester tester,
    List<String> names,
    List<String> parts,
    String language,
    String xhtml, {
    double width = 1440,
    bool pane = true,
  }) async {
    final store = await demoStore(tester);
    final note = ProgressNote(
      patientId: id,
      author: me,
      names: names,
      parts: parts,
      language: language,
    ).record(DateTime(2026, 12, 8, 7), signed: true);
    await tester.runAsync(() => store.create(withXhtml(note, xhtml)));
    await open(tester, store, width, page: 'notes', pane: pane);
    // The new note's row, by its time (07:00).
    await tester.tap(
      find.descendant(
        of: find.byType(NotesScreen),
        matching: find.text(DateFormat.Hm().format(DateTime(2026, 12, 8, 7))),
      ),
    );
    await settle(tester);
    return store;
  }

  /// The copied runs in box [i]: each run's words and source.
  List<(String, String)> copiedIn(WidgetTester tester, int i) => [
    for (final op
        in tester
            .widget<QuillEditor>(box(i))
            .controller
            .document
            .toDelta()
            .toJson())
      if ((op['attributes'] as Map?)?['copied'] case final String value)
        (op['insert'] as String, noteCopiedLabel(value)),
  ];

  const signedNoteSource =
      'Copied from Progress note, Dr. B. Osei, Dec 8, 2026, 07:00';

  Future<FhirStore> openSignedNote(
    WidgetTester tester, {
    double width = 1440,
    bool pane = true,
  }) async {
    final names = [l.tabIntervalHistory, l.tabExam, l.tabAssessmentPlan];
    return openFormatted(
      tester,
      names,
      const ['Slept.', '', 'Heparin 5,000 units SC q8h.'],
      'en',
      '$div<div><h2>${names[0]}</h2><p>Slept.</p></div>'
          // The name as XML writes it ("Assessment &amp; plan").
          '<div><h2>${names[2].replaceAll('&', '&amp;')}</h2>'
          '<p><b>Heparin</b> 5,000 units SC '
          'q8h.</p></div></div>',
      width: width,
      pane: pane,
    );
  }

  testWidgets('Copy into my note puts the whole signed note into the part in '
      'sight, marked with where it came from, and saves it so', (
    tester,
  ) async {
    final store = await openSignedNote(tester);
    await tester.tap(find.text(l.notesCopyInto));
    await tester.pump();
    expect(find.text(l.notesCopiedInto), findsOneWidget);
    await settle(tester);
    expect(textOf(tester, box(0)), contains('Heparin 5,000 units SC q8h.'));
    expect(copiedIn(tester, 0), [
      (l.tabIntervalHistory, signedNoteSource),
      ('Slept.', signedNoteSource),
      (l.tabAssessmentPlan, signedNoteSource),
      ('Heparin', signedNoteSource),
      (' 5,000 units SC q8h.', signedNoteSource),
    ]);
    // Saved as a draft with the mark in its XHTML.
    final draft = (await mine(
      tester,
      store,
    )).singleWhere((d) => d.docStatus?.valueString == 'preliminary');
    final xhtml = utf8.decode(
      base64.decode(
        draft.content
            .firstWhere(
              (c) => c.attachment.contentType!.valueString!.startsWith(
                'application/xhtml',
              ),
            )
            .attachment
            .data!
            .valueString!,
      ),
    );
    // The mark names the signed note it came from by its id.
    final source = (await mine(
      tester,
      store,
    )).singleWhere((d) => d.docStatus?.valueString == 'final').id!.valueString!;
    expect(
      xhtml,
      matches(
        RegExp(
          '<span class="copied [a-z0-9]{10} from-${RegExp.escape(source)}" '
          'title="${RegExp.escape(signedNoteSource)}"><b>Heparin</b>',
        ),
      ),
    );
    expect(find.text(l.notesCopyInto), findsOneWidget);
  });

  testWidgets('Copy into my note opens the note pane when it was closed', (
    tester,
  ) async {
    await openSignedNote(tester);
    await tester.tap(find.byTooltip(l.closeNote));
    await settle(tester);
    expect(find.byType(WritePane), findsNothing);
    await tester.tap(find.text(l.notesCopyInto));
    await settle(tester);
    expect(find.byType(WritePane), findsOneWidget);
    expect(copiedIn(tester, 0), isNotEmpty);
  });

  testWidgets('on a phone, Copy into my note works before the note pane '
      'was ever opened, and opens it', (tester) async {
    await openSignedNote(tester, width: 400, pane: false);
    expect(find.byType(WritePane), findsNothing);
    await tester.tap(find.text(l.notesCopyInto));
    await settle(tester);
    expect(find.byType(WritePane), findsOneWidget);
    expect(copiedIn(tester, 0).map((r) => r.$1), contains('Slept.'));
  });

  testWidgets('copied words go after the words of a part whose cursor was '
      'never placed, and the cursor then sits after them', (tester) async {
    await openSignedNote(tester);
    final c = tester.widget<QuillEditor>(box(0)).controller
      ..replaceText(0, 0, 'Own words.', null)
      ..updateSelection(
        const TextSelection.collapsed(offset: 0),
        ChangeSource.silent,
      );
    await settle(tester);
    await tester.tap(find.text(l.notesCopyInto));
    await settle(tester);
    final text = c.document.toPlainText();
    expect(text, startsWith('Own words.${l.tabIntervalHistory}'));
    final end = text.indexOf('q8h.') + 4;
    expect(c.selection, TextSelection.collapsed(offset: end + 1));
  });

  testWidgets('a cursor the writer put at the start of a part takes the '
      'copied words there', (tester) async {
    await openSignedNote(tester);
    final c = tester.widget<QuillEditor>(box(0)).controller
      ..replaceText(0, 0, 'Own words.', null);
    await tester.quillGiveFocus(box(0));
    c.updateSelection(
      const TextSelection.collapsed(offset: 0),
      ChangeSource.local,
    );
    await settle(tester);
    await tester.tap(find.text(l.notesCopyInto));
    await settle(tester);
    expect(c.document.toPlainText(), startsWith(l.tabIntervalHistory));
    expect(c.document.toPlainText(), contains('q8h.\nOwn words.'));
  });

  testWidgets('copied words take the place of words selected in the part, '
      'and the cursor sits after them, nothing selected', (tester) async {
    await openSignedNote(tester);
    final piece = find
        .descendant(
          of: find.byType(NotePiece),
          matching: find.byType(QuillEditor),
        )
        .last;
    tester
        .widget<QuillEditor>(piece)
        .controller
        .updateSelection(
          const TextSelection(baseOffset: 0, extentOffset: 7),
          ChangeSource.local,
        );
    // The writer is in the part: its cursor is theirs.
    await tester.quillGiveFocus(box(0));
    final c = tester.widget<QuillEditor>(box(0)).controller
      ..replaceText(0, 0, 'Own words here.', null)
      ..updateSelection(
        const TextSelection(baseOffset: 4, extentOffset: 9),
        ChangeSource.silent,
      );
    await settle(tester);
    await tester.tap(find.text(l.notesCopyInto));
    await settle(tester);
    expect(c.document.toPlainText(), startsWith('Own Heparin here.'));
    expect(c.selection, const TextSelection.collapsed(offset: 11));
  });

  testWidgets('a paste the note cannot keep all of, inside copied words, '
      'still unmarks them and saves', (tester) async {
    final store = await openSignedNote(tester);
    await tester.tap(find.text(l.notesCopyInto));
    await settle(tester);
    final c = tester.widget<QuillEditor>(box(0)).controller;
    final at = c.document.toPlainText().indexOf('units');
    // A vertical tab, as a soft line break comes from Word, is taken out.
    c.replaceText(at, 0, 'X\u000BY ', null);
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(
      copiedIn(tester, 0).where((r) => r.$1.contains('units')),
      isEmpty,
    );
    final draft = (await mine(
      tester,
      store,
    )).singleWhere((d) => d.docStatus?.valueString == 'preliminary');
    expect(words(draft), contains('XY units'));
  });

  testWidgets('copied words the writer changes are no longer marked; words '
      'typed after them leave them marked', (tester) async {
    await openSignedNote(tester);
    await tester.tap(find.text(l.notesCopyInto));
    await settle(tester);
    final c = tester.widget<QuillEditor>(box(0)).controller;
    final text = c.document.toPlainText();
    // Typed after the copied words: they keep their mark, the typed
    // words take none.
    final end = text.indexOf('q8h.') + 4;
    c.replaceText(end, 0, ' Hold if bleeding.', null);
    await settle(tester);
    expect(
      copiedIn(tester, 0).map((r) => r.$1),
      contains(' 5,000 units SC q8h.'),
    );
    expect(textOf(tester, box(0)), contains('q8h. Hold if bleeding.'));
    expect(
      copiedIn(tester, 0).any((r) => r.$1.contains('bleeding')),
      isFalse,
    );
    // Changing the dose inside the copied words makes the whole copy the
    // writer's own, every line of it (visit-v55 unmarkEdited: the copy is
    // one span, unmarked once its words differ).
    final dose = c.document.toPlainText().indexOf('5,000');
    c.replaceText(dose, 5, '7,500', null);
    await settle(tester);
    expect(copiedIn(tester, 0), isEmpty);
  });

  testWidgets('two copies stay apart: changing one leaves the other '
      'marked', (tester) async {
    await openSignedNote(tester);
    await tester.tap(find.text(l.notesCopyInto));
    await settle(tester);
    await tester.tap(find.text(l.notesCopyInto));
    await settle(tester);
    final c = tester.widget<QuillEditor>(box(0)).controller;
    // The second copy follows the first; change its dose.
    final dose = c.document.toPlainText().lastIndexOf('5,000');
    c.replaceText(dose, 5, '7,500', null);
    await settle(tester);
    final runs = copiedIn(tester, 0).map((r) => r.$1).toList();
    expect(runs.where((r) => r == 'Slept.'), hasLength(1));
    expect(runs.where((r) => r.contains('7,500')), isEmpty);
  });

  /// The Provenance records stored about anything.
  Future<List<Provenance>> provenances(
    WidgetTester tester,
    FhirStore store,
  ) async => [
    for (final r in (await tester.runAsync(
      () => store.search(resourceType: 'Provenance', parameters: {}),
    ))!)
      if (r is Provenance) r,
  ];

  /// The signed note Notes opened (openSignedNote), by its id.
  Future<String> sourceId(WidgetTester tester, FhirStore store) async =>
      (await mine(tester, store))
          .singleWhere((d) => d.docStatus?.valueString == 'final')
          .id!
          .valueString!;

  Future<void> signNow(WidgetTester tester) async {
    await tester.tap(find.text(l.noteSign));
    await tester.pump();
    await tester.tap(find.text(l.noteSignConfirm));
    await settle(tester);
  }

  /// What a copied-from record says, checked whole: target the signed
  /// note, recorded at its signing, one agent (the signer, type author,
  /// for no one else), each source quoted, no version in any reference.
  void expectCopiedFrom(
    Provenance p, {
    required DocumentReference signed,
    required List<String> sources,
  }) {
    expect(p.target.map((t) => t.reference?.valueString), [
      'DocumentReference/${signed.id!.valueString}',
    ]);
    expect(p.recorded.valueString, signed.date!.valueString);
    final agent = p.agent.single;
    expect(agent.who.reference?.valueString, 'Practitioner/pr-osei');
    expect(agent.onBehalfOf, isNull);
    expect(
      agent.type!.coding!.map(
        (c) => '${c.system?.valueString}|${c.code?.valueString}',
      ),
      ['$participantTypeSystem|author'],
    );
    expect(p.entity!.map((e) => e.role.valueString), [
      for (final _ in sources) 'quotation',
    ]);
    expect(p.entity!.map((e) => e.what.reference?.valueString), [
      for (final s in sources) 'DocumentReference/$s',
    ]);
    expect(p.signature, isNull);
  }

  testWidgets('signing a note with copied words saves the record of the '
      'note they came from with it', (tester) async {
    final store = await openSignedNote(tester);
    final source = await sourceId(tester, store);
    await tester.tap(find.text(l.notesCopyInto));
    await settle(tester);
    // Copied twice from the one note: it is named once.
    await tester.tap(find.text(l.notesCopyInto));
    await settle(tester);
    await signNow(tester);
    final signed = (await mine(tester, store)).singleWhere(
      (d) => d.docStatus?.valueString == 'final' && d.id!.valueString != source,
    );
    expectCopiedFrom(
      (await provenances(tester, store)).single,
      signed: signed,
      sources: [source],
    );
    // The draft became the signed note: no second note.
    expect(await mine(tester, store), hasLength(2));
  });

  testWidgets('signing at once after Copy into my note, before the words '
      'were ever saved, saves the note and its record together', (
    tester,
  ) async {
    final store = await openSignedNote(tester);
    final source = await sourceId(tester, store);
    await tester.tap(find.text(l.notesCopyInto));
    // The words go in once the store answers; no clock time passes, so
    // the save's pause never ends: the note has no id yet.
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(await mine(tester, store), hasLength(1));
    await signNow(tester);
    final notes = await mine(tester, store);
    expect(notes, hasLength(2));
    final signed = notes.singleWhere((d) => d.id!.valueString != source);
    expect(signed.docStatus?.valueString, 'final');
    expectCopiedFrom(
      (await provenances(tester, store)).single,
      signed: signed,
      sources: [source],
    );
  });

  testWidgets('copied words the writer made their own name no source: no '
      'record is made', (tester) async {
    final store = await openSignedNote(tester);
    await tester.tap(find.text(l.notesCopyInto));
    await settle(tester);
    final c = tester.widget<QuillEditor>(box(0)).controller;
    final dose = c.document.toPlainText().indexOf('5,000');
    c.replaceText(dose, 5, '7,500', null);
    await settle(tester);
    await signNow(tester);
    expect(
      (await mine(
        tester,
        store,
      )).where((d) => d.docStatus?.valueString == 'final'),
      hasLength(2),
    );
    expect(await provenances(tester, store), isEmpty);
  });

  testWidgets('a note copied from that is gone since is not named, and the '
      'note still signs', (tester) async {
    final store = await openSignedNote(tester);
    final source = await sourceId(tester, store);
    await tester.tap(find.text(l.notesCopyInto));
    await settle(tester);
    // Taken off the phone by a sync: no person may delete a signed note.
    await tester.runAsync(
      () => store.deviceForTesting.delete(
        resourceType: 'DocumentReference',
        id: source,
      ),
    );
    await signNow(tester);
    final signed = (await mine(tester, store)).single;
    expect(signed.docStatus?.valueString, 'final');
    expect(signed.id!.valueString, isNot(source));
    expect(await provenances(tester, store), isEmpty);
  });

  testWidgets('copies from two notes name both, in the order copied', (
    tester,
  ) async {
    final store = await demoStore(tester);
    final names = [l.tabIntervalHistory, l.tabExam, l.tabAssessmentPlan];
    Future<String> signedAt(int hour, String words) async {
      final n = ProgressNote(
        patientId: id,
        author: me,
        names: names,
        parts: [words, '', ''],
        language: 'en',
      ).record(DateTime(2026, 12, 8, hour), signed: true);
      final stored = (await tester.runAsync(
        () => store.create(
          withXhtml(
            n,
            '$div<div><h2>${names[0]}</h2><p>$words</p></div></div>',
          ),
        ),
      ))!;
      return stored.id!.valueString!;
    }

    final first = await signedAt(7, 'Slept.');
    final second = await signedAt(8, 'Walked.');
    await open(tester, store, 1440, page: 'notes');
    Future<void> copyFrom(int hour) async {
      if (find.text(l.notesAll).evaluate().isNotEmpty) {
        await tester.tap(find.text(l.notesAll));
        await settle(tester);
      }
      await tester.tap(
        find.descendant(
          of: find.byType(NotesScreen),
          matching: find.text(
            DateFormat.Hm().format(DateTime(2026, 12, 8, hour)),
          ),
        ),
      );
      await settle(tester);
      await tester.tap(find.text(l.notesCopyInto));
      await settle(tester);
    }

    await copyFrom(7);
    await copyFrom(8);
    await signNow(tester);
    final signed = (await mine(tester, store)).singleWhere(
      (d) =>
          d.docStatus?.valueString == 'final' &&
          d.id!.valueString != first &&
          d.id!.valueString != second,
    );
    expectCopiedFrom(
      (await provenances(tester, store)).single,
      signed: signed,
      sources: [first, second],
    );
  });

  testWidgets('a note with no copied words is signed with no record', (
    tester,
  ) async {
    final store = await demoStore(tester);
    await open(tester, store, 1440);
    await type(tester, box(0), 'Own words.');
    await settle(tester);
    await signNow(tester);
    expect((await mine(tester, store)).single.docStatus?.valueString, 'final');
    expect(await provenances(tester, store), isEmpty);
  });

  testWidgets('selected words alone go in with Copy into my note', (
    tester,
  ) async {
    await openSignedNote(tester);
    final piece = find
        .descendant(
          of: find.byType(NotePiece),
          matching: find.byType(QuillEditor),
        )
        .last;
    tester
        .widget<QuillEditor>(piece)
        .controller
        .updateSelection(
          const TextSelection(baseOffset: 0, extentOffset: 7),
          ChangeSource.local,
        );
    await tester.pump();
    await tester.tap(find.text(l.notesCopyInto));
    await settle(tester);
    expect(copiedIn(tester, 0), [('Heparin', signedNoteSource)]);
  });

  testWidgets('a note with copied words says so, shades them, and tapping '
      'them tells where they came from', (tester) async {
    final names = [l.tabIntervalHistory, l.tabExam, l.tabAssessmentPlan];
    const source = 'Copied from Nursing note, R. Achieng, Dec 7, 2026, 23:10';
    await openFormatted(
      tester,
      names,
      const ['Pain 3/10.', '', ''],
      'en',
      '$div<div><h2>${names[0]}</h2><p>Seen. <span class="copied k3f9a2c1zz '
          'from-n2" '
          'title="$source">Pain 3/10 after morphine.</span></p></div></div>',
    );
    expect(
      find.text(l.notesHasCopied(source)),
      findsOneWidget,
    );
    await tester.tapOnText(find.textRange.ofSubstring('after morphine'));
    await tester.pump();
    expect(
      find.descendant(of: find.byType(SnackBar), matching: find.text(source)),
      findsOneWidget,
    );
    // The shade sits under the copied words only.
    final spans = <TextSpan>[];
    for (final p in tester.renderObjectList<RenderParagraph>(
      find.descendant(
        of: find.byType(NotesScreen),
        matching: find.byType(RichText),
      ),
    )) {
      p.text.visitChildren((s) {
        if (s is TextSpan && s.text != null) spans.add(s);
        return true;
      });
    }
    final shaded = spans
        .where((s) => s.style?.backgroundColor == const Color(0xFFE6ECF5))
        .map((s) => s.text)
        .join();
    expect(shaded, 'Pain 3/10 after morphine.');
  });

  testWidgets("Copy puts the whole note's words on the clipboard", (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await openSignedNote(tester);
    await tester.tap(find.text(l.notesCopy));
    await tester.pump();
    expect(
      copied,
      '${l.tabIntervalHistory}\nSlept.\n\n'
      '${l.tabAssessmentPlan}\nHeparin 5,000 units SC q8h.',
    );
    expect(find.text(l.notesCopied), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text(l.notesCopy), findsOneWidget);
  });

  testWidgets('a note not yet signed has Copy but not Copy into my note', (
    tester,
  ) async {
    final store = await demoStore(tester);
    const other = AuditPerson(
      practitionerId: 'pr-mensah',
      personId: 'person-mensah',
      name: 'Dr. A. Mensah',
    );
    final names = [l.tabIntervalHistory, l.tabExam, l.tabAssessmentPlan];
    final draft = ProgressNote(
      patientId: id,
      author: other,
      names: names,
      parts: const ['Unsigned words.', '', ''],
      language: 'en',
    ).record(DateTime(2026, 12, 8, 7));
    // Another clinician's draft, brought by a sync: no person writes a note
    // authored by someone else.
    await tester.runAsync(() => store.deviceForTesting.create(draft));
    await open(tester, store, 1440, page: 'notes');
    await tester.tap(
      find.descendant(
        of: find.byType(NotesScreen),
        matching: find.text(DateFormat.Hm().format(DateTime(2026, 12, 8, 7))),
      ),
    );
    await settle(tester);
    expect(find.text(l.notesCopy), findsOneWidget);
    expect(find.text(l.notesCopyInto), findsNothing);
  });

  testWidgets('in Notes, parts are 12 apart: the next name sits 12 under '
      'the last line of the part before', (tester) async {
    final names = [l.tabIntervalHistory, l.tabExam, l.tabAssessmentPlan];
    await openFormatted(
      tester,
      names,
      const ['Slept.', 'Soft abdomen.', ''],
      'en',
      '$div<div><h2>${names[0]}</h2><p>Slept.</p></div>'
          '<div><h2>${names[1]}</h2><p>Soft abdomen.</p></div></div>',
    );
    final reader = find.byType(NotesScreen);
    final firstPiece = find
        .descendant(of: reader, matching: find.byType(NotePiece))
        .first;
    final secondName = find.descendant(
      of: reader,
      matching: find.text(names[1]),
    );
    expect(
      tester.getTopLeft(secondName).dy - tester.getBottomLeft(firstPiece).dy,
      moreOrLessEquals(12, epsilon: 0.5),
    );
  });

  testWidgets('in Notes, a right-to-left note puts its part names at the '
      'right, over their words', (tester) async {
    final names = [l.tabIntervalHistory, l.tabExam, l.tabAssessmentPlan];
    await openFormatted(
      tester,
      names,
      const ['نام جيدا.', '', ''],
      'ar',
      '$div<div><h2>${names[0]}</h2><p dir="rtl">نام جيدا.</p></div></div>',
    );
    final reader = find.byType(NotesScreen);
    // The list's preview row shows the name too; the reader's is last.
    final name = find
        .descendant(of: reader, matching: find.text(names[0]))
        .last;
    final piece = find
        .descendant(of: reader, matching: find.byType(NotePiece))
        .first;
    expect(
      tester.getTopRight(name).dx,
      moreOrLessEquals(tester.getTopRight(piece).dx, epsilon: 1),
    );
    expect(
      tester.getTopLeft(name).dx,
      greaterThan(tester.getTopLeft(piece).dx + 40),
    );
  });

  testWidgets('in Notes, a long note builds only the pieces in sight', (
    tester,
  ) async {
    final names = [l.tabIntervalHistory, l.tabExam, l.tabAssessmentPlan];
    final lines = [for (var i = 0; i < 300; i++) 'Heparin line $i.'];
    await openFormatted(
      tester,
      names,
      [lines.join('\n'), '', ''],
      'en',
      '$div<div><h2>${names[0]}</h2>'
          '${lines.map((t) => '<p>$t</p>').join()}</div></div>',
    );
    // Built at all, in sight or not.
    final built = find
        .descendant(
          of: find.byType(NotesScreen),
          matching: find.byType(NotePiece, skipOffstage: false),
          skipOffstage: false,
        )
        .evaluate()
        .length;
    expect(built, greaterThan(0));
    // 300 lines are 15 pieces; a 900-high screen holds a few.
    expect(built, lessThan(8));
  });

  testWidgets('a draft whose formatted parts are named otherwise reopens '
      'from its plain words, none lost', (tester) async {
    final store = await demoStore(tester);
    final names = [l.tabIntervalHistory, l.tabExam, l.tabAssessmentPlan];
    final note = ProgressNote(
      patientId: id,
      author: me,
      names: names,
      parts: const ['Slept.', 'Soft abdomen.', ''],
      language: 'en',
    ).record(DateTime(2026, 12, 8, 7));
    await tester.runAsync(
      () => store.create(
        withXhtml(
          note,
          '$div<div><h2>${names[0]}</h2><p>Slept.</p></div>'
          '<div><h2>Examen</h2><p>Soft abdomen.</p></div></div>',
        ),
      ),
    );
    await open(tester, store, 1440);
    expect(textOf(tester, box(0)), 'Slept.');
    await tester.tap(
      find.descendant(
        of: find.byType(WritePane),
        matching: find.text(l.tabExam),
      ),
    );
    await settle(tester);
    expect(textOf(tester, part(l.tabExam)), 'Soft abdomen.');
  });

  testWidgets('signing at once after a refused pair of formats still signs '
      'the formatting', (tester) async {
    final store = await demoStore(tester);
    await open(tester, store, 1440);
    await type(tester, box(0), 'Heparin');
    await settle(tester);
    final c = tester.widget<QuillEditor>(box(0)).controller
      ..formatText(0, 7, Attribute.bold)
      ..compose(
        Delta()
          ..retain(7)
          ..retain(1, {'header': 2, 'list': 'bullet'}),
        const TextSelection.collapsed(offset: 0),
        ChangeSource.local,
      );
    // Sign within the save's pause: no draft save runs first.
    await tester.pump();
    await tester.tap(find.text(l.noteSign));
    await tester.pump();
    await tester.tap(find.text(l.noteSignConfirm));
    await settle(tester);
    final signed = (await mine(tester, store)).single;
    expect(signed.docStatus?.valueString, 'final');
    expect(noteXhtml(signed)!.parts.single.ops, [
      {
        'insert': 'Heparin',
        'attributes': {'bold': true},
      },
      {
        'insert': '\n',
        'attributes': {'list': 'bullet'},
      },
    ]);
    expect(c.document.toPlainText(), '\n');
  });

  // Review 2026-12-26: the formatting row ignores read-only, and a format
  // made while a slow signature is written started the save timer; that
  // save, after the signature, made a second draft of the signed words.
  testWidgets('a format made while a slow signature is written starts no '
      'second draft', (tester) async {
    final store = _SlowStore(device: await demoDevice(tester));
    await open(tester, store, 1440);
    await type(tester, box(0), 'First words.');
    await settle(tester);
    store.slow = true;
    await tester.tap(find.text(l.noteSign));
    await settle(tester);
    await tester.tap(find.text(l.noteSignConfirm));
    await tester.pump();
    expect(find.text(l.noteSigning), findsOneWidget);
    tester
        .widget<QuillEditor>(box(0))
        .controller
        .formatText(
          0,
          5,
          Attribute.bold,
        );
    // The save's pause passes while the signature is still being written.
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(l.noteSigning), findsOneWidget);
    await settle(tester);
    await settle(tester);
    final notes = await mine(tester, store);
    expect(notes.map((n) => n.docStatus?.valueString), ['final']);
  });

  testWidgets('the plain copy keeps an indented first line indented', (
    tester,
  ) async {
    final store = await demoStore(tester);
    await open(tester, store, 1440);
    await type(tester, box(0), 'a\nb');
    await settle(tester);
    tester.widget<QuillEditor>(box(0)).controller
      ..formatText(0, 3, Attribute.ul)
      ..formatText(0, 1, Attribute.indentL1)
      ..formatText(2, 1, Attribute.indentL2);
    await settle(tester);
    expect(
      words((await mine(tester, store)).single),
      '${l.tabIntervalHistory}\n  • a\n    • b',
    );
  });

  test('a note the converter refuses is saved with its plain copy alone', () {
    final record = const ProgressNote(
      patientId: id,
      author: me,
      names: ['A', 'B', 'C'],
      parts: ['code', '', ''],
      formatted: [
        [
          {
            'insert': 'code',
            'attributes': {'code': true},
          },
          {'insert': '\n'},
        ],
        [],
        [],
      ],
      language: 'en',
    ).record(DateTime(2026, 12, 8, 7));
    expect(
      [for (final c in record.content) c.attachment.contentType!.valueString],
      ['text/plain; charset=utf-8'],
    );
  });

  testWidgets('every note editor keeps record links as written and opens '
      'only web links', (tester) async {
    final store = await demoStore(tester);
    await open(tester, store, 1440, page: 'notes');
    await type(tester, box(0), 'Slept.');
    await settle(tester);
    // The pane's part in sight and the reader's.
    final editors = [
      for (final on in [WritePane, NotesScreen])
        tester.widget<QuillEditor>(
          find
              .descendant(
                of: find.byType(on),
                matching: find.byType(QuillEditor),
              )
              .first,
        ),
    ];
    for (final e in editors) {
      expect(e.config.transformLink, same(keepNoteLink));
      expect(e.config.onLaunchUrl, same(openNoteLink));
    }
    expect(keepNoteLink('Patient/123'), 'Patient/123');
    expect(noteWebLink('Patient/123'), isFalse);
    // A kept link that does not parse opens nothing, and does not throw.
    expect(() => openNoteLink('http://[x'), returnsNormally);
  });

  test('a note link opens in another app, never a page inside Scarab', () {
    final opened = <(Uri, LaunchMode)>[];
    Future<bool> launch(
      Uri url, {
      LaunchMode mode = LaunchMode.platformDefault,
    }) {
      opened.add((url, mode));
      return Future.value(true);
    }

    openNoteLink('https://example.org/a', launch: launch);
    expect(opened, [
      (Uri.parse('https://example.org/a'), LaunchMode.externalApplication),
    ]);
    // A record link opens nothing.
    openNoteLink('Patient/1', launch: launch);
    expect(opened, hasLength(1));
  });

  testWidgets('words that are only spaces make no draft; typed then deleted, '
      'the draft goes', (tester) async {
    final store = await demoStore(tester);
    await open(tester, store, 1440);
    await type(tester, box(0), '   ');
    await settle(tester);
    expect(await mine(tester, store), isEmpty);
    expect(find.text(l.noteNothingWritten), findsOneWidget);
    await type(tester, box(0), 'x');
    await settle(tester);
    expect(await mine(tester, store), hasLength(1));
    await type(tester, box(0), '');
    await settle(tester);
    expect(await mine(tester, store), isEmpty);
    expect(find.text(l.noteNothingWritten), findsOneWidget);
  });

  // HIPAA item 17 (164.312(c)(1)), measured 2026-12-28: a description
  // put on a draft elsewhere was gone after the next save in the pane.
  // HIPAA item 17 (164.312(c)(1)); Grey 2026-12-30. Measured 2026-12-29
  // before this: words a sync brought into the draft while the pane was
  // open were gone after the pane's next save.
  group('the draft changed on another device with the pane open', () {
    final names = [l.tabIntervalHistory, l.tabExam, l.tabAssessmentPlan];

    /// The draft with [parts] as its words, as another device's pane
    /// would save it.
    DocumentReference with_(DocumentReference draft, List<String> parts) =>
        ProgressNote(
          id: draft.id!.valueString,
          patientId: id,
          author: me,
          names: names,
          parts: parts,
          language: 'en',
        ).record(DateTime(2026, 12, 8, 8), held: draft);

    /// A draft saved in the pane, which stays open.
    Future<DocumentReference> saved(
      WidgetTester tester,
      FhirStore store,
    ) async {
      await open(tester, store, 1440);
      await type(tester, box(0), 'Afebrile overnight');
      await settle(tester);
      return (await mine(tester, store)).single;
    }

    List<String> parts(DocumentReference d) =>
        ProgressNote.partsOf(words(d), names);

    testWidgets('nothing unsaved here: the pane shows the new words, and '
        'saves nothing', (tester) async {
      final store = await demoStore(tester);
      final draft = await saved(tester, store);
      await tester.runAsync(
        () => store.update(
          with_(draft, ['Afebrile overnight. K 3.1, replaced.', 'Clear', '']),
        ),
      );
      final theirs = (await mine(tester, store)).single;
      await settle(tester);
      expect(textOf(tester, box(0)), 'Afebrile overnight. K 3.1, replaced.');
      final after = (await mine(tester, store)).single;
      expect(after.meta?.versionId, theirs.meta?.versionId);
      // The next words typed are saved over the version just shown.
      await type(tester, box(0), 'Afebrile overnight. K 3.1, replaced. Up.');
      await settle(tester);
      expect(parts((await mine(tester, store)).single), [
        'Afebrile overnight. K 3.1, replaced. Up.',
        'Clear',
        '',
      ]);
      expect(find.text(l.noteNotSaved), findsNothing);
    });

    testWidgets('a part changed only there and a part changed only here: '
        'each kept', (tester) async {
      final store = await demoStore(tester);
      final draft = await saved(tester, store);
      await type(tester, box(0), 'Afebrile overnight. Eating.');
      await tester.runAsync(
        () => store.update(
          with_(draft, ['Afebrile overnight', 'Chest clear', '']),
        ),
      );
      await settle(tester);
      expect(parts((await mine(tester, store)).single), [
        'Afebrile overnight. Eating.',
        'Chest clear',
        '',
      ]);
      expect(textOf(tester, box(0)), 'Afebrile overnight. Eating.');
    });

    testWidgets('the same part changed on both: both kept, this '
        "phone's first, and what the pane never writes kept", (tester) async {
      final store = await demoStore(tester);
      final draft = await saved(tester, store);
      await type(tester, box(0), 'Afebrile overnight. Eating.');
      await tester.runAsync(
        () => store.update(
          with_(
            draft,
            ['Afebrile overnight. K 3.1, replaced.', '', ''],
          ).copyWith(description: FhirString('Ward round')),
        ),
      );
      await settle(tester);
      const both =
          'Afebrile overnight. Eating.\n'
          'Afebrile overnight. K 3.1, replaced.';
      final after = (await mine(tester, store)).single;
      expect(parts(after), [both, '', '']);
      expect(after.description?.valueString, 'Ward round');
      expect(textOf(tester, box(0)), both);
      // Saved once more, the words are not doubled again.
      await type(tester, box(0), '$both Up.');
      await settle(tester);
      expect(parts((await mine(tester, store)).single), ['$both Up.', '', '']);
    });

    // HIPAA item 17 (d): a sync put the other device's draft over words
    // already saved in this pane. Review, 2026-12-31.
    group('a sync clash waiting on the draft', () {
      Future<void> typeIn(WidgetTester tester, int i, String text) async {
        await tester.tap(
          find.descendant(
            of: find.byType(WritePane),
            matching: find.text(names[i]),
          ),
        );
        await settle(tester);
        await type(tester, part(names[i]), text);
      }

      /// The pane open on a draft both devices have, with [here] then
      /// saved in it.
      Future<({FhirStore store, _Clashes clashes, DocumentReference mine})>
      clashed(
        WidgetTester tester,
        Map<int, String> here, {
        FhirStore? from,
      }) async {
        final store = from ?? await demoStore(tester);
        final clashes = _Clashes();
        await open(tester, store, 1440, clashes: clashes);
        await type(tester, box(0), 'Afebrile overnight');
        await settle(tester);
        final shared = (await mine(tester, store)).single;
        for (final MapEntry(:key, :value) in here.entries) {
          await typeIn(tester, key, value);
          await settle(tester);
        }
        clashes.now = (id: 1, shared: shared);
        return (
          store: store,
          clashes: clashes,
          mine: (await mine(tester, store)).single,
        );
      }

      testWidgets('nothing unsaved here: the words saved here are put back '
          'beside theirs, and saved', (tester) async {
        final c = await clashed(tester, {2: 'Continue ceftriaxone'});
        await tester.runAsync(
          () => c.store.update(
            with_(c.mine, ['Afebrile overnight', 'Chest clear', '']),
          ),
        );
        await settle(tester);
        expect(parts((await mine(tester, c.store)).single), [
          'Afebrile overnight',
          'Chest clear',
          'Continue ceftriaxone',
        ]);
        expect(c.clashes.handledIds, [1]);
      });

      testWidgets('the other device changed none of the parts: the words '
          'saved here are still put back', (tester) async {
        final c = await clashed(tester, {2: 'Continue ceftriaxone'});
        await tester.runAsync(
          () => c.store.update(with_(c.mine, ['Afebrile overnight', '', ''])),
        );
        await settle(tester);
        expect(parts((await mine(tester, c.store)).single), [
          'Afebrile overnight',
          '',
          'Continue ceftriaxone',
        ]);
        expect(c.clashes.handledIds, [1]);
      });

      testWidgets('words typed since: a line added to is not repeated, one '
          'replaced does not come back, one not touched is kept', (
        tester,
      ) async {
        final c = await clashed(tester, {
          0: 'Afebrile overnight. Eating.',
          1: 'Chest clear',
          2: 'Continue ceftriaxone',
        });
        await typeIn(tester, 0, 'Afebrile overnight. Eating. Up.');
        await typeIn(tester, 2, 'Stop ceftriaxone');
        await tester.runAsync(
          () => c.store.update(
            with_(c.mine, ['Afebrile overnight. K 3.1.', '', 'Home tomorrow']),
          ),
        );
        await settle(tester);
        expect(parts((await mine(tester, c.store)).single), [
          'Afebrile overnight. Eating. Up.\nAfebrile overnight. K 3.1.',
          'Chest clear',
          'Stop ceftriaxone\nHome tomorrow',
        ]);
        expect(c.clashes.handledIds, [1]);
      });

      testWidgets('changed there again before the save: nothing twice', (
        tester,
      ) async {
        final device = await demoDevice(tester);
        final racing = _RacingStore(device: device);
        final c = await clashed(
          tester,
          {0: 'Afebrile overnight. Eating.'},
          from: racing,
        );
        final theirs = ['Afebrile overnight. K 3.1.', '', ''];
        racing.elsewhere = () => device.update(
          with_(c.mine, ['Afebrile overnight. K 3.1.', 'Chest clear', '']),
        );
        await tester.runAsync(() => device.update(with_(c.mine, theirs)));
        await settle(tester);
        expect(racing.refused, 1);
        expect(parts((await mine(tester, racing)).single), [
          'Afebrile overnight. Eating.\nAfebrile overnight. K 3.1.',
          'Chest clear',
          '',
        ]);
        expect(c.clashes.handledIds, [1]);
      });
    });

    testWidgets('the same words typed on both are kept once', (tester) async {
      final store = await demoStore(tester);
      final draft = await saved(tester, store);
      await type(tester, box(0), 'Afebrile overnight. Eating.');
      await tester.runAsync(
        () => store.update(
          with_(draft, ['Afebrile overnight. Eating.', '', '']),
        ),
      );
      await settle(tester);
      expect(parts((await mine(tester, store)).single), [
        'Afebrile overnight. Eating.',
        '',
        '',
      ]);
    });

    testWidgets('changed there between the read and the write of a save: '
        'the save is refused, then made with both', (tester) async {
      final device = await demoDevice(tester);
      final store = _RacingStore(device: device);
      final draft = await saved(tester, store);
      store.elsewhere = () => device.update(
        with_(draft, ['Afebrile overnight. K 3.1, replaced.', '', '']),
      );
      await type(tester, box(0), 'Afebrile overnight. Eating.');
      await settle(tester);
      expect(store.refused, 1);
      expect(parts((await mine(tester, store)).single), [
        'Afebrile overnight. Eating.\nAfebrile overnight. K 3.1, replaced.',
        '',
        '',
      ]);
      expect(find.text(l.noteNotSaved), findsNothing);
    });

    testWidgets('changed there as it is signed: not signed, both kept as '
        'a draft, the question taken back', (tester) async {
      final device = await demoDevice(tester);
      final store = _RacingStore(device: device);
      final draft = await saved(tester, store);
      await tester.tap(find.text(l.noteSign));
      await settle(tester);
      store.elsewhere = () => device.update(
        with_(draft, ['Afebrile overnight', '', 'Home tomorrow']),
      );
      await tester.tap(find.text(l.noteSignConfirm));
      await settle(tester);
      expect(store.refused, 1);
      final after = (await mine(tester, store)).single;
      expect(after.docStatus?.valueString, 'preliminary');
      expect(after.authenticator, isNull);
      expect(parts(after), ['Afebrile overnight', '', 'Home tomorrow']);
      expect(find.text(l.noteSign), findsOneWidget);
      expect(find.text(l.noteSignConfirm), findsNothing);
      // Asked again, it signs what is shown.
      await tester.tap(find.text(l.noteSign));
      await settle(tester);
      await tester.tap(find.text(l.noteSignConfirm));
      await settle(tester);
      final signed = (await mine(tester, store)).single;
      expect(signed.docStatus?.valueString, 'final');
      expect(parts(signed), ['Afebrile overnight', '', 'Home tomorrow']);
    });

    testWidgets('changed there while the question shows: the question is '
        'taken back and the new words shown', (tester) async {
      final store = await demoStore(tester);
      final draft = await saved(tester, store);
      await tester.tap(find.text(l.noteSign));
      await settle(tester);
      expect(find.text(l.noteSignConfirm), findsOneWidget);
      await tester.runAsync(
        () => store.update(with_(draft, ['Febrile at 4 am', '', ''])),
      );
      await settle(tester);
      expect(find.text(l.noteSignConfirm), findsNothing);
      expect(textOf(tester, box(0)), 'Febrile at 4 am');
      expect(
        (await mine(tester, store)).single.docStatus?.valueString,
        'preliminary',
      );
    });

    testWidgets('deleted there, nothing unsaved here: the pane empties', (
      tester,
    ) async {
      final store = await demoStore(tester);
      final draft = await saved(tester, store);
      await tester.runAsync(
        () => store.delete(
          resourceType: 'DocumentReference',
          id: draft.id!.valueString!,
        ),
      );
      await settle(tester);
      expect(textOf(tester, box(0)), '');
      expect(await mine(tester, store), isEmpty);
    });

    testWidgets('deleted there, words unsaved here: they become a new '
        'draft', (tester) async {
      final store = await demoStore(tester);
      final draft = await saved(tester, store);
      await type(tester, box(0), 'Afebrile overnight. Eating.');
      await tester.runAsync(
        () => store.delete(
          resourceType: 'DocumentReference',
          id: draft.id!.valueString!,
        ),
      );
      await settle(tester);
      final after = (await mine(tester, store)).single;
      expect(parts(after), ['Afebrile overnight. Eating.', '', '']);
      expect(after.docStatus?.valueString, 'preliminary');
      expect(find.text(l.noteNotSaved), findsNothing);
    });

    testWidgets('signed there, words unsaved here: the signed note is '
        'untouched and the words typed become a new draft', (tester) async {
      final store = await demoStore(tester);
      final draft = await saved(tester, store);
      await type(tester, box(0), 'Afebrile overnight. Eating.');
      await tester.runAsync(
        () => store.update(
          ProgressNote(
            id: draft.id!.valueString,
            patientId: id,
            author: me,
            names: names,
            parts: const ['Afebrile overnight', '', ''],
            language: 'en',
          ).record(DateTime(2026, 12, 8, 8), signed: true, held: draft),
        ),
      );
      await settle(tester);
      final notes = await mine(tester, store);
      final signed = notes.singleWhere(
        (n) => n.docStatus?.valueString == 'final',
      );
      final mineNow = notes.singleWhere(
        (n) => n.docStatus?.valueString == 'preliminary',
      );
      expect(signed.id, draft.id);
      expect(parts(signed), ['Afebrile overnight', '', '']);
      expect(mineNow.id, isNot(draft.id));
      expect(parts(mineNow), ['Afebrile overnight. Eating.', '', '']);
      expect(find.text(l.noteNotSaved), findsNothing);
    });

    testWidgets('signed there, nothing unsaved here: the pane empties', (
      tester,
    ) async {
      final store = await demoStore(tester);
      final draft = await saved(tester, store);
      await tester.runAsync(
        () => store.update(
          with_(draft, ['Afebrile overnight', '', '']).copyWith(
            docStatus: CompositionStatus.final_,
            authenticator: me.reference,
          ),
        ),
      );
      await settle(tester);
      expect(textOf(tester, box(0)), '');
      final only = (await mine(tester, store)).single;
      expect(only.docStatus?.valueString, 'final');
    });

    testWidgets('a draft that arrives while the pane is empty is shown', (
      tester,
    ) async {
      final store = await demoStore(tester);
      await open(tester, store, 1440);
      await tester.runAsync(
        () => store.create(
          ProgressNote(
            patientId: id,
            author: me,
            names: names,
            parts: const ['Written on the ward tablet', '', ''],
            language: 'en',
          ).record(DateTime(2026, 12, 8, 8)),
        ),
      );
      await settle(tester);
      expect(textOf(tester, box(0)), 'Written on the ward tablet');
      await type(tester, box(0), 'Written on the ward tablet. More.');
      await settle(tester);
      expect(
        parts((await mine(tester, store)).single),
        ['Written on the ward tablet. More.', '', ''],
      );
    });

    // Review of #119: each of these was a way for words to be written
    // over, or signed unseen, in the first build of this.
    group('while a save, a reload or a signature is under way', () {
      /// Lets the store's change reach the pane, whose read then waits.
      Future<void> reach(WidgetTester tester, _HeldStore store) async {
        for (var i = 0; i < 20 && store.waiting == 0; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 10));
        }
        expect(store.waiting, greaterThan(0));
      }

      testWidgets('Sign note tapped before typed words are saved, with a '
          'change waiting: the change comes in and the question is taken '
          'back', (tester) async {
        final store = await demoStore(tester);
        final draft = await saved(tester, store);
        await type(tester, box(0), 'Afebrile overnight. Eating.');
        await tester.runAsync(
          () => store.update(
            with_(draft, ['Afebrile overnight', '', 'Home tomorrow']),
          ),
        );
        await tester.tap(find.text(l.noteSign));
        await tester.pump();
        expect(find.text(l.noteSignConfirm), findsOneWidget);
        await settle(tester);
        expect(find.text(l.noteSignConfirm), findsNothing);
        expect(find.text(l.noteSign), findsOneWidget);
        final after = (await mine(tester, store)).single;
        expect(after.docStatus?.valueString, 'preliminary');
        expect(parts(after), [
          'Afebrile overnight. Eating.',
          '',
          'Home tomorrow',
        ]);
      });

      testWidgets('typed in and the chart closed while a reload reads the '
          'new draft: both kept', (tester) async {
        final device = await demoDevice(tester);
        final store = _HeldStore(device: device);
        final draft = await saved(tester, store);
        store.hold = Completer<void>();
        await tester.runAsync(
          () => device.update(
            with_(draft, ['Afebrile overnight', 'Chest clear', '']),
          ),
        );
        await reach(tester, store);
        await type(tester, box(0), 'Afebrile overnight. Eating.');
        await tester.pumpWidget(const SizedBox());
        store.hold!.complete();
        store.hold = null;
        await settle(tester);
        expect(parts((await mine(tester, store)).single), [
          'Afebrile overnight. Eating.',
          'Chest clear',
          '',
        ]);
      });

      testWidgets('a second save asked for while the first takes a change '
          'in does not write over it', (tester) async {
        final device = await demoDevice(tester);
        final store = _HeldStore(device: device);
        final draft = await saved(tester, store);
        await type(tester, box(0), 'Afebrile overnight. Eating.');
        await tester.runAsync(
          () => device.update(
            with_(draft, ['Afebrile overnight', 'Chest clear', '']),
          ),
        );
        store.hold = Completer<void>();
        // The pause ends: the first save asks for the stored draft.
        await tester.pump(const Duration(milliseconds: 900));
        await reach(tester, store);
        await type(tester, box(0), 'Afebrile overnight. Eating. Up.');
        await tester.pump(const Duration(milliseconds: 900));
        store.hold!.complete();
        store.hold = null;
        await settle(tester);
        expect(parts((await mine(tester, store)).single), [
          'Afebrile overnight. Eating. Up.',
          'Chest clear',
          '',
        ]);
      });

      testWidgets('Sign confirmed while a reload reads the new draft: not '
          'signed, the new words shown', (tester) async {
        final device = await demoDevice(tester);
        final store = _HeldStore(device: device);
        final draft = await saved(tester, store);
        await tester.tap(find.text(l.noteSign));
        await settle(tester);
        store.hold = Completer<void>();
        await tester.runAsync(
          () => device.update(with_(draft, ['Febrile at 4 am', '', ''])),
        );
        await reach(tester, store);
        await tester.tap(find.text(l.noteSignConfirm));
        await tester.pump();
        store.hold!.complete();
        store.hold = null;
        await settle(tester);
        final after = (await mine(tester, store)).single;
        expect(after.docStatus?.valueString, 'preliminary');
        expect(after.authenticator, isNull);
        expect(parts(after), ['Febrile at 4 am', '', '']);
        expect(textOf(tester, box(0)), 'Febrile at 4 am');
        expect(find.text(l.noteSign), findsOneWidget);
      });

      testWidgets('signed there, then Sign confirmed here with every part '
          'changed: no second signed note, the words here a new draft', (
        tester,
      ) async {
        final store = await demoStore(tester);
        final draft = await saved(tester, store);
        await type(tester, box(0), 'Afebrile overnight. Eating.');
        await tester.runAsync(
          () => store.update(
            with_(draft, ['Afebrile overnight', '', '']).copyWith(
              docStatus: CompositionStatus.final_,
              authenticator: me.reference,
            ),
          ),
        );
        await tester.tap(find.text(l.noteSign));
        await tester.pump();
        await tester.tap(find.text(l.noteSignConfirm));
        await settle(tester);
        final notes = await mine(tester, store);
        expect(notes, hasLength(2));
        final signed = notes.singleWhere(
          (n) => n.docStatus?.valueString == 'final',
        );
        expect(signed.id, draft.id);
        expect(parts(signed), ['Afebrile overnight', '', '']);
        final mineNow = notes.singleWhere(
          (n) => n.docStatus?.valueString == 'preliminary',
        );
        expect(parts(mineNow), ['Afebrile overnight. Eating.', '', '']);
        expect(find.text(l.noteSign), findsOneWidget);
      });

      testWidgets('emptied here as words are added there: the delete is '
          'refused and their words stay', (tester) async {
        final device = await demoDevice(tester);
        final store = _RacingStore(device: device);
        final draft = await saved(tester, store);
        store.elsewhere = () => device.update(
          with_(draft, ['Afebrile overnight', 'Chest clear', '']),
        );
        await type(tester, box(0), '');
        await settle(tester);
        expect(store.refused, 1);
        expect(parts((await mine(tester, store)).single), [
          '',
          'Chest clear',
          '',
        ]);
      });

      // Second review of #119.
      testWidgets('signed there, found by a save while the question shows: '
          'the question is taken back, and no second note is signed', (
        tester,
      ) async {
        final store = await demoStore(tester);
        final draft = await saved(tester, store);
        await type(tester, box(0), 'Afebrile overnight. Eating.');
        await tester.runAsync(
          () => store.update(
            with_(draft, ['Afebrile overnight', '', '']).copyWith(
              docStatus: CompositionStatus.final_,
              authenticator: me.reference,
            ),
          ),
        );
        await tester.tap(find.text(l.noteSign));
        await tester.pump();
        expect(find.text(l.noteSignConfirm), findsOneWidget);
        // The pause ends with the question up: the save finds the draft
        // signed.
        await settle(tester);
        expect(find.text(l.noteSignConfirm), findsNothing);
        expect(find.text(l.noteSign), findsOneWidget);
        final notes = await mine(tester, store);
        expect(
          [for (final n in notes) n.docStatus?.valueString]..sort(),
          ['final', 'preliminary'],
        );
      });

      testWidgets('a save that ends while a signature waits behind it '
          'leaves the pane closed to typing', (tester) async {
        final store = _SlowStore(device: await demoDevice(tester));
        await saved(tester, store);
        store.slow = true;
        await type(tester, box(0), 'Afebrile overnight. Eating.');
        await tester.tap(find.text(l.noteSign));
        // The pause ends: the save starts, and is slow.
        await tester.pump(const Duration(milliseconds: 900));
        for (var i = 0; i < 10; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 10));
        }
        await tester.tap(find.text(l.noteSignConfirm));
        await tester.pump();
        expect(find.text(l.noteSigning), findsOneWidget);
        // The save ends; the signature, as slow, is now being written.
        await tester.pump(_SlowStore.delay);
        for (var i = 0; i < 10; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 10));
        }
        // The save has ended (its words are stored, unsigned), and the
        // pane still says it is signing.
        final between = (await mine(tester, store)).single;
        expect(between.docStatus?.valueString, 'preliminary');
        expect(parts(between), ['Afebrile overnight. Eating.', '', '']);
        expect(find.text(l.noteSigning), findsOneWidget);
        expect(
          tester.widget<WritePane>(find.byType(WritePane)).draft.editable,
          isFalse,
        );
        await settle(tester);
        await settle(tester);
        final notes = await mine(tester, store);
        expect(notes.map((n) => n.docStatus?.valueString), ['final']);
        expect(parts(notes.single), ['Afebrile overnight. Eating.', '', '']);
      });

      testWidgets('Sign with no question showing signs nothing', (
        tester,
      ) async {
        final store = await demoStore(tester);
        await saved(tester, store);
        final draft = tester.widget<WritePane>(find.byType(WritePane)).draft;
        unawaited(draft.sign());
        await settle(tester);
        expect(
          (await mine(tester, store)).single.docStatus?.valueString,
          'preliminary',
        );
      });

      testWidgets('a save that failed is made again when the chart closes', (
        tester,
      ) async {
        final store = _FlakyStore(device: await demoDevice(tester));
        await saved(tester, store);
        store.failing = true;
        await type(tester, box(0), 'Afebrile overnight. Eating.');
        await settle(tester);
        expect(find.text(l.noteNotSaved), findsOneWidget);
        store.failing = false;
        await close(tester);
        expect(parts((await mine(tester, store)).single), [
          'Afebrile overnight. Eating.',
          '',
          '',
        ]);
      });

      testWidgets('a draft in a language the app has no words for is saved '
          'with the pane hidden, and not called unsaved', (tester) async {
        final store = await demoStore(tester);
        await tester.runAsync(
          () => store.create(
            ProgressNote(
              patientId: id,
              author: me,
              names: names,
              parts: const ['Kein Fieber', '', ''],
              language: 'de',
            ).record(DateTime(2026, 12, 8, 8)),
          ),
        );
        await open(tester, store, 1440);
        expect(textOf(tester, box(0)), 'Kein Fieber');
        await type(tester, box(0), 'Kein Fieber. Isst.');
        await tester.tap(find.byTooltip(l.closeNote));
        await settle(tester);
        expect(parts((await mine(tester, store)).single), [
          'Kein Fieber. Isst.',
          '',
          '',
        ]);
        await tester.tap(find.text(l.writeNote).last);
        await settle(tester);
        expect(find.text(l.noteNotSaved), findsNothing);
        expect(textOf(tester, box(0)), 'Kein Fieber. Isst.');
      });

      // Third review of #119.
      testWidgets('a save that failed, then Sign note and Cancel: the foot '
          'does not say saved, and closing the chart saves the words', (
        tester,
      ) async {
        final store = _FlakyStore(device: await demoDevice(tester));
        await saved(tester, store);
        store.failing = true;
        await type(tester, box(0), 'Afebrile overnight. Eating.');
        await settle(tester);
        expect(find.text(l.noteNotSaved), findsOneWidget);
        await tester.tap(find.text(l.noteSign));
        await tester.pump();
        await tester.tap(find.text(l.cancel));
        await settle(tester);
        expect(find.text(l.noteNotSaved), findsOneWidget);
        await tester.tap(find.text(l.noteSign));
        await tester.pump();
        await tester.tap(find.text(l.cancel));
        await tester.pump();
        store.failing = false;
        await close(tester);
        expect(parts((await mine(tester, store)).single), [
          'Afebrile overnight. Eating.',
          '',
          '',
        ]);
      });

      testWidgets('a save that failed, then the chart closed with the '
          'question showing: the words are saved', (tester) async {
        final store = _FlakyStore(device: await demoDevice(tester));
        await saved(tester, store);
        store.failing = true;
        await type(tester, box(0), 'Afebrile overnight. Eating.');
        await settle(tester);
        await tester.tap(find.text(l.noteSign));
        await tester.pump();
        expect(find.text(l.noteSignConfirm), findsOneWidget);
        store.failing = false;
        await close(tester);
        final after = (await mine(tester, store)).single;
        expect(after.docStatus?.valueString, 'preliminary');
        expect(parts(after), ['Afebrile overnight. Eating.', '', '']);
      });

      testWidgets('a signature that fails after the chart closed: the words '
          'typed since the last save are saved as a draft', (tester) async {
        final store = _FlakyStore(device: await demoDevice(tester));
        await saved(tester, store);
        await type(tester, box(0), 'Afebrile overnight. Eating.');
        await tester.tap(find.text(l.noteSign));
        await tester.pump();
        store.failNext = 1;
        final hold = store.hold = Completer<void>();
        await tester.tap(find.text(l.noteSignConfirm));
        await settle(tester);
        // The signature is at the store, not yet failed, as the chart
        // closes.
        expect(store.waiting, 1);
        expect(store.failNext, 1);
        await tester.pumpWidget(const SizedBox());
        store.hold = null;
        hold.complete();
        await settle(tester);
        expect(store.failNext, 0);
        final after = (await mine(tester, store)).single;
        expect(after.docStatus?.valueString, 'preliminary');
        expect(parts(after), ['Afebrile overnight. Eating.', '', '']);
      });

      testWidgets('signed there between the read and the write of a save: '
          'the refused save is made again as a new draft', (tester) async {
        final device = await demoDevice(tester);
        final refusals = <AccessRefused>[];
        final store = _RacingStore(device: device, onRefused: refusals.add);
        final draft = await saved(tester, store);
        store.elsewhere = () => device.update(
          with_(draft, ['Afebrile overnight', '', '']).copyWith(
            docStatus: CompositionStatus.final_,
            authenticator: me.reference,
          ),
        );
        await type(tester, box(0), 'Afebrile overnight. Eating.');
        await settle(tester);
        expect(refusals, hasLength(1));
        final notes = await mine(tester, store);
        final signed = notes.singleWhere(
          (n) => n.docStatus?.valueString == 'final',
        );
        expect(signed.id, draft.id);
        expect(parts(signed), ['Afebrile overnight', '', '']);
        final mineNow = notes.singleWhere(
          (n) => n.docStatus?.valueString == 'preliminary',
        );
        expect(parts(mineNow), ['Afebrile overnight. Eating.', '', '']);
        expect(find.text(l.noteNotSaved), findsNothing);
      });

      testWidgets('signed there between the read and the write of a '
          'signature: not signed again, the words here a new draft', (
        tester,
      ) async {
        final device = await demoDevice(tester);
        final refusals = <AccessRefused>[];
        final store = _RacingStore(device: device, onRefused: refusals.add);
        final draft = await saved(tester, store);
        await type(tester, box(0), 'Afebrile overnight. Eating.');
        await tester.tap(find.text(l.noteSign));
        await tester.pump();
        store.elsewhere = () => device.update(
          with_(draft, ['Afebrile overnight', '', '']).copyWith(
            docStatus: CompositionStatus.final_,
            authenticator: me.reference,
          ),
        );
        await tester.tap(find.text(l.noteSignConfirm));
        await settle(tester);
        expect(refusals, hasLength(1));
        final notes = await mine(tester, store);
        expect(
          [for (final n in notes) n.docStatus?.valueString]..sort(),
          ['final', 'preliminary'],
        );
        expect(
          parts(
            notes.singleWhere((n) => n.docStatus?.valueString == 'final'),
          ),
          ['Afebrile overnight', '', ''],
        );
        expect(find.text(l.noteSign), findsOneWidget);
        expect(find.text(l.noteNotSaved), findsNothing);
      });

      testWidgets('a refusal that is not a signature elsewhere is not tried '
          'again', (tester) async {
        final device = await demoDevice(tester);
        final refusals = <AccessRefused>[];
        final store = _RacingStore(device: device, onRefused: refusals.add);
        final draft = await saved(tester, store);
        // The draft is another writer's alone now: this person may not
        // change it (signed_note_rule.dart).
        store.elsewhere = () => device.update(
          draft.copyWith(
            author: [
              Reference(reference: FhirString('Practitioner/pr-achieng')),
            ],
          ),
        );
        await type(tester, box(0), 'Afebrile overnight. Eating.');
        await settle(tester);
        expect(refusals, hasLength(1));
        expect(find.text(l.noteNotSaved), findsOneWidget);
        expect(textOf(tester, box(0)), 'Afebrile overnight. Eating.');
        // Closing the chart tries once more, and is refused once more.
        await close(tester);
        expect(refusals, hasLength(2));
      });

      testWidgets('a merge that takes the question back leaves focus off '
          'Sign note and out of the words', (tester) async {
        final store = await demoStore(tester);
        final draft = await saved(tester, store);
        await tester.tap(find.text(l.noteSign));
        await settle(tester);
        await tester.runAsync(
          () => store.update(with_(draft, ['Febrile at 4 am', '', ''])),
        );
        await settle(tester);
        expect(find.text(l.noteSignConfirm), findsNothing);
        final focus = FocusManager.instance.primaryFocus;
        expect(
          focus,
          isNot(
            tester
                .widget<ButtonStyleButton>(
                  find.ancestor(
                    of: find.text(l.noteSign),
                    matching: find.byWidgetPredicate(
                      (w) => w is ButtonStyleButton,
                    ),
                  ),
                )
                .focusNode,
          ),
        );
        expect(
          focus?.context?.findAncestorWidgetOfExactType<QuillEditor>(),
          isNull,
        );
        // An Enter on its way to Sign neither asks again nor changes the
        // words.
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await settle(tester);
        expect(find.text(l.noteSignConfirm), findsNothing);
        expect(textOf(tester, box(0)), 'Febrile at 4 am');
      });

      testWidgets('a refusal that is not a signature elsewhere, met while '
          'signing, is not tried again', (tester) async {
        final device = await demoDevice(tester);
        final refusals = <AccessRefused>[];
        final store = _RacingStore(device: device, onRefused: refusals.add);
        final draft = await saved(tester, store);
        await tester.tap(find.text(l.noteSign));
        await settle(tester);
        store.elsewhere = () => device.update(
          draft.copyWith(
            author: [
              Reference(reference: FhirString('Practitioner/pr-achieng')),
            ],
          ),
        );
        await tester.tap(find.text(l.noteSignConfirm));
        await settle(tester);
        expect(refusals, hasLength(1));
        expect(find.text(l.noteNotSaved), findsOneWidget);
        final after =
            (await tester.runAsync(
                  () => device.read(
                    resourceType: 'DocumentReference',
                    id: draft.id!.valueString!,
                  ),
                ))!
                as DocumentReference;
        expect(after.docStatus?.valueString, 'preliminary');
        await close(tester);
      });

      testWidgets('a save asked for with nothing unsaved makes no new '
          'version', (tester) async {
        final store = await demoStore(tester);
        final draft = await saved(tester, store);
        final pane = tester.widget<WritePane>(find.byType(WritePane)).draft;
        unawaited(pane.save());
        await settle(tester);
        expect(
          (await mine(tester, store)).single.meta?.versionId,
          draft.meta?.versionId,
        );
      });
    });

    testWidgets('saved there with the app in French: its parts go into '
        'the same parts here', (tester) async {
      final store = await demoStore(tester);
      final draft = await saved(tester, store);
      final fr = lookupAppLocalizations(const Locale('fr'));
      await type(tester, box(0), 'Afebrile overnight. Eating.');
      await tester.runAsync(
        () => store.update(
          ProgressNote(
            id: draft.id!.valueString,
            patientId: id,
            author: me,
            names: [fr.tabIntervalHistory, fr.tabExam, fr.tabAssessmentPlan],
            parts: const ['Afebrile overnight', 'Thorax clair', ''],
            language: 'fr',
          ).record(DateTime(2026, 12, 8, 8), held: draft),
        ),
      );
      await settle(tester);
      expect(parts((await mine(tester, store)).single), [
        'Afebrile overnight. Eating.',
        'Thorax clair',
        '',
      ]);
    });

    testWidgets('only spaces typed here: a draft that arrives is still '
        'shown', (tester) async {
      final store = await demoStore(tester);
      await open(tester, store, 1440);
      await type(tester, box(0), '   ');
      await settle(tester);
      await tester.runAsync(
        () => store.create(
          ProgressNote(
            patientId: id,
            author: me,
            names: names,
            parts: const ['Written on the ward tablet', '', ''],
            language: 'en',
          ).record(DateTime(2026, 12, 8, 8)),
        ),
      );
      await settle(tester);
      expect(textOf(tester, box(0)), 'Written on the ward tablet');
    });
  });

  group('a draft changed elsewhere, then typed in again', () {
    const other = AuditPerson(
      practitionerId: 'pr-achieng',
      personId: 'urn:uuid:00000000-0000-4000-8000-0000000000a2',
      name: 'Achieng',
    );

    /// A draft saved in the pane, then given what the pane never writes.
    Future<DocumentReference> shared(
      WidgetTester tester,
      FhirStore store,
    ) async {
      await open(tester, store, 1440);
      await type(tester, box(0), 'Afebrile overnight');
      await settle(tester);
      await close(tester);
      final draft = (await mine(tester, store)).single;
      return (await tester.runAsync(
            () => store.update(
              draft.copyWith(
                description: FhirString('Ward round'),
                author: [...draft.author!, other.reference],
                securityLabel: [
                  CodeableConcept(
                    coding: [
                      Coding(
                        system: FhirUri(
                          'http://terminology.hl7.org/CodeSystem/'
                          'v3-Confidentiality',
                        ),
                        code: FhirCode('R'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ))!
          as DocumentReference;
    }

    testWidgets('a save keeps its description, its label and its other '
        'writer, who still finds it', (tester) async {
      final store = await demoStore(tester);
      final before = await shared(tester, store);
      await open(tester, store, 1440);
      await type(tester, box(0), 'Afebrile overnight. Eating.');
      await settle(tester);
      final after = (await mine(tester, store)).single;
      expect(words(after), contains('Afebrile overnight. Eating.'));
      expect(after.description?.valueString, 'Ward round');
      expect(
        [for (final c in after.securityLabel!) c.toJson()],
        [for (final c in before.securityLabel!) c.toJson()],
      );
      expect(after.securityLabel!.single.coding!.single.code?.valueString, 'R');
      expect(
        [for (final a in after.author!) a.reference?.valueString],
        ['Practitioner/pr-osei', 'Practitioner/pr-achieng'],
      );
      final theirs = await tester.runAsync(() => findDraft(store, id, other));
      expect(theirs?.id?.valueString, after.id?.valueString);
    });

    testWidgets('changed while the pane is open, the next save keeps the '
        'change', (tester) async {
      final store = await demoStore(tester);
      await open(tester, store, 1440);
      await type(tester, box(0), 'Afebrile overnight');
      await settle(tester);
      final draft = (await mine(tester, store)).single;
      // As a sync would, with the pane still open.
      await tester.runAsync(
        () => store.update(
          draft.copyWith(description: FhirString('Ward round')),
        ),
      );
      await type(tester, box(0), 'Afebrile overnight. Eating.');
      await settle(tester);
      final after = (await mine(tester, store)).single;
      expect(words(after), contains('Afebrile overnight. Eating.'));
      expect(after.description?.valueString, 'Ward round');
    });

    testWidgets('signed, it keeps them too', (tester) async {
      final store = await demoStore(tester);
      await shared(tester, store);
      await open(tester, store, 1440);
      await tester.tap(find.text(l.noteSign));
      await settle(tester);
      await tester.tap(find.text(l.noteSignConfirm));
      await settle(tester);
      final signed = (await mine(tester, store)).single;
      expect(signed.docStatus?.valueString, 'final');
      expect(
        signed.authenticator?.reference?.valueString,
        'Practitioner/pr-osei',
      );
      expect(signed.description?.valueString, 'Ward round');
      expect(signed.author, hasLength(2));
      expect(signed.securityLabel, hasLength(1));
    });

    testWidgets('signed with copied words, a draft changed while the pane '
        'was open keeps the change', (tester) async {
      final store = await openSignedNote(tester);
      final source = await sourceId(tester, store);
      await tester.tap(find.text(l.notesCopyInto));
      await settle(tester);
      final draft = (await mine(tester, store)).singleWhere(
        (d) => d.docStatus?.valueString == 'preliminary',
      );
      await tester.runAsync(
        () => store.update(
          draft.copyWith(
            description: FhirString('Ward round'),
            author: [...draft.author!, other.reference],
          ),
        ),
      );
      await signNow(tester);
      final signed = (await mine(tester, store)).singleWhere(
        (d) =>
            d.docStatus?.valueString == 'final' && d.id!.valueString != source,
      );
      expect(signed.id?.valueString, draft.id?.valueString);
      expect(signed.description?.valueString, 'Ward round');
      expect(signed.author, hasLength(2));
      expectCopiedFrom(
        (await provenances(tester, store)).single,
        signed: signed,
        sources: [source],
      );
    });
  });

  testWidgets('closing the pane before the pause still saves', (
    tester,
  ) async {
    final store = await demoStore(tester);
    await open(tester, store, 1440);
    await type(tester, box(0), 'Typed, then closed at once.');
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
    await type(tester, box(0), 'First words.');
    await settle(tester);
    // More words, signed before the pause ends, then the chart closes.
    await type(tester, box(0), 'First words. More.');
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
    await type(tester, box(0), 'First words.');
    await settle(tester);
    await tester.tap(find.text(l.noteSign));
    await settle(tester);
    await tester.tap(find.text(l.noteSignConfirm));
    await tester.pump();
    expect(find.text(l.noteSigning), findsOneWidget);
    expect(tester.widget<QuillEditor>(box(0)).controller.readOnly, isTrue);
    // Nothing to format either: the row's buttons do not heed read-only.
    expect(
      tester
          .widget<IconButton>(
            find.widgetWithIcon(IconButton, Icons.text_format),
          )
          .onPressed,
      isNull,
    );
    expect(find.byType(QuillSimpleToolbar), findsNothing);
    await settle(tester);
    expect(tester.widget<QuillEditor>(box(0)).controller.readOnly, isFalse);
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
    expect(textOf(tester, box(0)), 'A dormi.');
    await tester.tap(find.text(l.tabExam));
    await settle(tester);
    expect(
      textOf(tester, part(l.tabExam)),
      'Abdomen souple.',
    );
    await type(tester, part(l.tabExam), 'Abdomen souple. Pas de douleur.');
    await settle(tester);
    final note = (await mine(tester, store)).single;
    expect(note.content.map((c) => c.attachment.language?.valueString), [
      'fr',
      'fr',
    ]);
    expect(
      words(note),
      '${names[0]}\nA dormi.\n\n${names[1]}\nAbdomen souple. Pas de '
      'douleur.\n\n${names[2]}\nContinuer.',
    );
  });

  testWidgets('a save that fails says so', (tester) async {
    final store = _FailingStore(device: await demoDevice(tester));
    await open(tester, store, 1440);
    await type(tester, box(0), 'Words that will not save.');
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
    // Closing the chart tries the save again (it fails again): let it
    // end inside the test.
    await close(tester);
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
      await type(tester, box(0), 'Words.');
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
    await type(tester, box(0), 'Progress words.');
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
    await type(tester, box(0), 'Words.');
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
          ?.findAncestorWidgetOfExactType<QuillEditor>()
          ?.controller,
      same(tester.widget<QuillEditor>(box(0)).controller),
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

/// A store whose writes take [delay] once [slow] is set, as a busy phone
/// might.
class _SlowStore extends FhirStore {
  _SlowStore({required super.device})
    : super(
        personId: testPersonId,
        access: clinicianAccess,
        onRefused: (_) {},
      );

  bool slow = false;
  static const delay = Duration(seconds: 2);

  @override
  Future<Resource> create(Resource resource) async {
    if (slow) await Future<void>.delayed(delay);
    return super.create(resource);
  }

  @override
  Future<Resource> update(Resource resource, {String? ifVersion}) async {
    if (slow) await Future<void>.delayed(delay);
    return super.update(resource, ifVersion: ifVersion);
  }
}

/// One clash waiting ([now]) until it is dealt with.
class _Clashes implements DraftClashes {
  DraftClash? now;
  final List<Object> handledIds = [];

  @override
  Future<DraftClash?> waiting(String noteId) async => now;

  @override
  Future<void> handled(DraftClash clash) async {
    handledIds.add(clash.id);
    now = null;
  }
}

/// A store whose changes to a record fail while [failing] is set.
class _FlakyStore extends FhirStore {
  _FlakyStore({required super.device})
    : super(
        personId: testPersonId,
        access: clinicianAccess,
        onRefused: (_) {},
      );

  bool failing = false;

  /// How many of the next changes fail, then no more.
  int failNext = 0;

  /// While set, a change waits here before it fails or is made.
  Completer<void>? hold;
  int waiting = 0;

  @override
  Future<Resource> update(Resource resource, {String? ifVersion}) async {
    final held = hold;
    if (held != null) {
      waiting++;
      await held.future;
    }
    if (failing || failNext > 0) {
      if (failNext > 0) failNext--;
      throw StateError('disk full');
    }
    return super.update(resource, ifVersion: ifVersion);
  }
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
  Future<Resource> update(Resource resource, {String? ifVersion}) =>
      Future.error(StateError('disk full'));
}

/// A store in which the draft is changed by [elsewhere], once, between
/// the pane reading it and the pane writing it: the moment a sync's write
/// lands inside a save.
class _RacingStore extends FhirStore {
  _RacingStore({
    required super.device,
    void Function(AccessRefused)? onRefused,
  }) : super(
         personId: testPersonId,
         access: clinicianAccess,
         onRefused: onRefused ?? (_) {},
       );

  Future<void> Function()? elsewhere;
  int refused = 0;

  Future<void> _race() async {
    final change = elsewhere;
    elsewhere = null;
    await change?.call();
  }

  @override
  Future<Resource> update(Resource resource, {String? ifVersion}) async {
    await _race();
    try {
      return await super.update(resource, ifVersion: ifVersion);
    } on VersionConflict {
      refused++;
      rethrow;
    }
  }

  @override
  Future<bool> delete({
    required String resourceType,
    required String id,
    String? ifVersion,
  }) async {
    await _race();
    try {
      return await super.delete(
        resourceType: resourceType,
        id: id,
        ifVersion: ifVersion,
      );
    } on VersionConflict {
      refused++;
      rethrow;
    }
  }

  @override
  Future<bool> writeTogether({
    List<Resource> update = const [],
    List<Resource> create = const [],
    Map<String, String> ifVersions = const {},
  }) async {
    await _race();
    try {
      return await super.writeTogether(
        update: update,
        create: create,
        ifVersions: ifVersions,
      );
    } on VersionConflict {
      refused++;
      rethrow;
    }
  }
}

/// A store whose reads of a note wait while [hold] is set: the moment
/// between the pane asking for the stored draft and getting it.
class _HeldStore extends FhirStore {
  _HeldStore({required super.device})
    : super(
        personId: testPersonId,
        access: clinicianAccess,
        onRefused: (_) {},
      );

  Completer<void>? hold;
  int waiting = 0;

  @override
  Future<Resource?> read({
    required String resourceType,
    required String id,
  }) async {
    final held = hold;
    if (held != null && resourceType == 'DocumentReference') {
      waiting++;
      await held.future;
    }
    return super.read(resourceType: resourceType, id: id);
  }
}

Future<DeviceStore> _loadDemo() async {
  final d = await memoryDevice();
  await loadDemoPatient(d, File('assets/demo_patient.json').readAsStringSync());
  // The signed-in person's Practitioner, carrying their person id, as the
  // phone keeps it: whose own notes a copied-from record may target.
  await d.create(
    Practitioner(
      id: FhirId('pr-osei'),
      identifier: [
        Identifier(
          system: FhirUri(PersonId.system),
          value: FhirString(testPersonId),
        ),
      ],
    ),
  );
  return d;
}
