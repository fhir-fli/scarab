// How fast the note pane and the Notes reader are on a phone with rich
// text (Grey 2026-12-26: hard limits 100 ms per tap or key, no frame over
// 700 ms; 16 ms frames a bounded best effort). Run on a device, profile
// build, under its own app id so the phone's own Scarab and its account
// are left alone (tool/timing/run_note_pane_pixel.sh does both):
//
//   flutter drive --profile -d SERIAL \
//     --driver=test_driver/integration_test.dart \
//     --target=integration_test/note_pane_timing_test.dart
//
// For a draft of 20, 350 (the longest of Grey's real notes) and 2,000
// lines, each line a bold drug, plain words and a struck word, every
// other line a bullet, in an encrypted store on the phone holding the fake
// patient:
// - open: Write note tapped, to the frame that shows the draft back;
// - key at end: 20 letters typed at the end, one at a time, as the
//   keyboard sends them (the whole text each time);
// - key in bold: 20 letters typed inside a bold word (the format check
//   runs on each);
// - bold: a word made bold from the formatting row;
// - save: the save's own work, outside the screen (both copies made and
//   the record written);
// - read: the note opened in Notes, to the frame that shows it;
// - copy into: in Notes, a signed note of the same length by someone else,
//   Copy into my note tapped with the note pane closed, to the frame that
//   shows its words in the draft (the pane opens, the draft comes back,
//   the words go in); copy into again: the same with the pane open;
// - sign with copies: Sign note, then Sign, to the frame that shows the
//   pane empty: the signed note and the record of the note copied from
//   saved together (FhirStore.writeTogether).
// Each step is written as it ends (device_steps.dart): wall time, the
// longest the main thread was held, frames, worst and 90th-centile build,
// raster and total times; per key, the slowest key's wall time.
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' show FrameTiming;

import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart'
    show
        DocumentReference,
        FhirId,
        FhirString,
        FhirUri,
        Identifier,
        Practitioner,
        Provenance;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_quill_test/flutter_quill_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:scarab/core/fhir/demo_patient.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/fhir/note_xhtml.dart';
import 'package:scarab/core/routing/router.dart';
import 'package:scarab/core/security/access.dart';
import 'package:scarab/core/security/person_id.dart';
import 'package:scarab/core/security/roles.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/security/sign_in_audit.dart';
import 'package:scarab/features/chart/chart_data.dart' show noteXhtml;
import 'package:scarab/features/chart/note_writer.dart';
import 'package:scarab/features/chart/screens/notes_screen.dart';
import 'package:scarab/features/chart/widgets/write_pane.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/providers/store_provider.dart';

import '../test/helpers/chart_log_helpers.dart';
import 'device_steps.dart';

/// The fake patient (assets/demo_patient.json).
const _patient = 'a8f59b39-fd98-51c1-98cc-09c3315fbad8';

const _me = AuditPerson(
  practitionerId: 'pr-timing',
  personId: 'person-timing',
  name: 'Timing Clinician',
);

/// Someone else, whose signed note is copied from.
const _other = AuditPerson(
  practitionerId: 'pr-other',
  personId: 'person-other',
  name: 'Other Clinician',
);

/// A draft's first part: [lines] lines, each a bold [drug], plain words
/// and a struck word; every other line a bullet.
List<Map<String, dynamic>> _ops(int lines, {String drug = 'Heparin'}) => [
  for (var i = 0; i < lines; i++) ...[
    {
      'insert': drug,
      'attributes': {'bold': true},
    },
    {'insert': ' 5000 units twice daily, line $i, '},
    {
      'insert': 'held',
      'attributes': {'strike': true},
    },
    {
      'insert': '\n',
      if (i.isEven) 'attributes': {'list': 'bullet'},
    },
  ],
];

/// Wall milliseconds of [action] and the longest the main thread was
/// held meanwhile (a timer that should tick every 2 ms).
Future<(int, double)> _held(Future<void> Function() action) async {
  var held = 0;
  var last = DateTime.now().microsecondsSinceEpoch;
  final ticker = Timer.periodic(const Duration(milliseconds: 2), (_) {
    final now = DateTime.now().microsecondsSinceEpoch;
    held = max(held, now - last);
    last = now;
  });
  final wall = Stopwatch()..start();
  await action();
  final ms = wall.elapsedMilliseconds;
  await Future<void>.delayed(const Duration(milliseconds: 20));
  ticker.cancel();
  return (ms, held / 1000);
}

/// The frames the engine reports while [action] runs, as a step result.
Future<String> _frames(Future<void> Function() action) async {
  final timings = <FrameTiming>[];
  void take(List<FrameTiming> t) => timings.addAll(t);
  SchedulerBinding.instance.addTimingsCallback(take);
  final (ms, held) = await _held(action);
  // The engine hands timings over in batches; let the last batch come.
  await Future<void>.delayed(const Duration(milliseconds: 1200));
  SchedulerBinding.instance.removeTimingsCallback(take);
  double at(List<double> xs, double q) {
    if (xs.isEmpty) return 0;
    final s = [...xs]..sort();
    return s[min(s.length - 1, (q * s.length).floor())];
  }

  List<double> of(Duration Function(FrameTiming) d) => [
    for (final t in timings) d(t).inMicroseconds / 1000,
  ];
  final build = of((t) => t.buildDuration);
  final raster = of((t) => t.rasterDuration);
  final total = of((t) => t.totalSpan);
  String f(double v) => v.toStringAsFixed(1);
  return '${ms}ms\theld max ${f(held)}\tframes ${timings.length}\t'
      'build max ${f(at(build, 1))} p90 ${f(at(build, 0.9))}\t'
      'raster max ${f(at(raster, 1))} p90 ${f(at(raster, 0.9))}\t'
      'total max ${f(at(total, 1))} p90 ${f(at(total, 0.9))}';
}

/// Pumps until [found] holds, at most [limit].
Future<void> _until(
  WidgetTester tester,
  bool Function() found, {
  Duration limit = const Duration(seconds: 30),
}) async {
  final end = DateTime.now().add(limit);
  while (!found()) {
    if (DateTime.now().isAfter(end)) throw TimeoutException('not found');
    await tester.pump(const Duration(milliseconds: 8));
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final l = lookupAppLocalizations(const Locale('en'));
  final names = [l.tabIntervalHistory, l.tabExam, l.tabAssessmentPlan];

  testWidgets('the note pane and Notes with 20 to 2,000 line notes', (
    tester,
  ) async {
    await startSteps('note_pane_steps.tsv');
    tester.testTextInput.register();
    final dir = await getApplicationSupportDirectory();
    final demo = await rootBundle.loadString('assets/demo_patient.json');

    for (final lines in const [20, 350, 2000]) {
      final file = File('${dir.path}/note-timing-$lines.db');
      if (file.existsSync()) file.deleteSync();
      final key = Uint8List.fromList(
        List<int>.generate(32, (_) => Random.secure().nextInt(256)),
      );
      late FhirStore store;
      final ops = _ops(lines);
      await tester.runAsync(() async {
        final device = await DeviceStore.openFile(file, key);
        await loadDemoPatient(device, demo);
        // The signer's Practitioner, carrying their person id, as the
        // phone keeps it: the copied-from rule reads it.
        await device.create(
          Practitioner(
            id: FhirId(_me.practitionerId),
            identifier: [
              Identifier(
                system: FhirUri(PersonId.system),
                value: FhirString(_me.personId),
              ),
            ],
          ),
        );
        store = FhirStore(
          device: device,
          personId: _me.personId,
          access: Access.of({ScarabRole.clinician}),
          onRefused: (_) {},
        );
        await store.create(
          ProgressNote(
            patientId: _patient,
            author: _me,
            names: names,
            parts: [notePlainText(ops), '', ''],
            formatted: [ops, const [], const []],
            language: 'en',
          ).record(DateTime.now()),
        );
        // A signed note by someone else, an hour before, to copy from.
        final theirs = _ops(lines, drug: 'Enoxaparin');
        await store.create(
          ProgressNote(
            patientId: _patient,
            author: _other,
            names: names,
            parts: [notePlainText(theirs), '', ''],
            formatted: [theirs, const [], const []],
            language: 'en',
          ).record(
            DateTime.now().subtract(const Duration(hours: 1)),
            signed: true,
          ),
        );
      });

      // The save's work alone: both copies made, the record written.
      await tester.runAsync(() async {
        final (ms, held) = await _held(() async {
          final note = ProgressNote(
            patientId: _patient,
            author: _me,
            names: names,
            parts: [notePlainText(ops), '', ''],
            formatted: [ops, const [], const []],
            language: 'en',
          );
          await store.create(note.record(DateTime.now()));
        });
        step('$lines save', '${ms}ms\theld max ${held.toStringAsFixed(1)}');
      });

      Future<void> app(String page) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              fhirStoreProvider.overrideWithValue(store),
              chartLogProvider.overrideWithValue(RecordingChartLog()),
              noteAuthorProvider.overrideWithValue(_me),
            ],
            child: MaterialApp.router(
              locale: const Locale('en'),
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              routerConfig: AppRouter().config(
                deepLinkBuilder: (_) =>
                    DeepLink.path('/patient/$_patient/$page'),
              ),
            ),
          ),
        );
        await _until(
          tester,
          () => find.text(l.writeNote).evaluate().isNotEmpty,
        );
        await tester.pump(const Duration(milliseconds: 500));
      }

      // Opening's parts away from the screen: the draft found in the
      // store, its XHTML read back into the editor's form.
      await tester.runAsync(() async {
        DocumentReference? draft;
        final (findMs, findHeld) = await _held(() async {
          draft = await findDraft(store, _patient, _me);
        });
        final (readMs, readHeld) = await _held(() async {
          noteXhtml(draft!);
        });
        step(
          '$lines open parts',
          'find ${findMs}ms held ${findHeld.toStringAsFixed(1)}\t'
              'xhtml read ${readMs}ms held ${readHeld.toStringAsFixed(1)}',
        );
      });

      // Open: Write note, to the pane in sight, then to the draft shown.
      await app('overview');
      QuillController part() => tester
          .widget<QuillEditor>(
            find
                .descendant(
                  of: find.byType(WritePane),
                  matching: find.byType(QuillEditor),
                )
                .first,
          )
          .controller;
      step(
        '$lines open',
        await _frames(() async {
          final wall = Stopwatch()..start();
          await tester.tap(find.text(l.writeNote).last);
          await _until(
            tester,
            () => find.byType(WritePane).evaluate().isNotEmpty,
          );
          step('$lines open pane shown', '${wall.elapsedMilliseconds}ms');
          await _until(
            tester,
            () =>
                find
                    .descendant(
                      of: find.byType(WritePane),
                      matching: find.byType(QuillEditor),
                    )
                    .evaluate()
                    .isNotEmpty &&
                part().document.length > lines,
          );
        }),
      );
      final editor = find
          .descendant(
            of: find.byType(WritePane),
            matching: find.byType(QuillEditor),
          )
          .first;
      await tester.quillGiveFocus(editor);
      await tester.pump(const Duration(milliseconds: 300));

      // Keys at the end, as the keyboard sends them: the whole text.
      var slowest = 0;
      step(
        '$lines key at end',
        await _frames(() async {
          for (var k = 0; k < 20; k++) {
            final text = part().document.toPlainText();
            final words = text.substring(0, text.length - 1);
            final wall = Stopwatch()..start();
            await tester.quillUpdateEditingValueWithSelection(
              editor,
              '${words}x\n',
              TextSelection.collapsed(offset: words.length + 1),
            );
            // To the frame that shows the letter.
            await tester.pump();
            slowest = max(slowest, wall.elapsedMilliseconds);
          }
        }),
      );
      step('$lines key at end slowest', '${slowest}ms');

      // Keys inside a bold word (the first line's drug).
      slowest = 0;
      step(
        '$lines key in bold',
        await _frames(() async {
          for (var k = 0; k < 20; k++) {
            final wall = Stopwatch()..start();
            part().replaceText(
              3 + k,
              0,
              'y',
              TextSelection.collapsed(offset: 4 + k),
            );
            await tester.pump();
            slowest = max(slowest, wall.elapsedMilliseconds);
          }
        }),
      );
      step('$lines key in bold slowest', '${slowest}ms');

      // Bold from the formatting row: open it, select a word, tap Bold.
      await tester.tap(find.byTooltip(l.textFormatting));
      await tester.pump(const Duration(milliseconds: 500));
      final at = part().document.toPlainText().indexOf('units');
      part().updateSelection(
        TextSelection(baseOffset: at, extentOffset: at + 5),
        ChangeSource.local,
      );
      await tester.pump(const Duration(milliseconds: 300));
      step(
        '$lines bold',
        await _frames(() async {
          await tester.tap(
            find.descendant(
              of: find.byType(QuillSimpleToolbar),
              matching: find.byIcon(Icons.format_bold),
            ),
          );
          await tester.pump();
        }),
      );
      // Let the pending save run before the next screen.
      await tester.pump(const Duration(seconds: 2));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 1)),
      );

      // Read: the note opened in Notes.
      await app('notes');
      final row = find.textContaining('Heparin 5000');
      try {
        await _until(tester, () => row.evaluate().isNotEmpty);
      } on TimeoutException {
        // Reported below with what Notes shows.
      }
      if (row.evaluate().isEmpty) {
        final texts = [
          for (final e in find.byType(Text).evaluate()) (e.widget as Text).data,
        ].take(40).join(' | ');
        step('$lines read', 'no row; texts: $texts');
      } else {
        step(
          '$lines read',
          await _frames(() async {
            await tester.tap(row.first);
            await _until(
              tester,
              () => find
                  .descendant(
                    of: find.byType(NotesScreen),
                    matching: find.byType(QuillEditor),
                  )
                  .evaluate()
                  .isNotEmpty,
            );
          }),
        );
      }

      // Copy into my note, from the signed note, the pane closed first.
      await app('notes');
      final theirs = find.textContaining('Enoxaparin 5000');
      await _until(tester, () => theirs.evaluate().isNotEmpty);
      await tester.tap(theirs.first);
      await _until(
        tester,
        () => find.text(l.notesCopyInto).evaluate().isNotEmpty,
      );
      await tester.pump(const Duration(milliseconds: 500));
      int copied() => find.byType(WritePane).evaluate().isEmpty
          ? 0
          : RegExp('Enoxaparin')
                .allMatches(part().document.toPlainText())
                .length;
      for (final (name, want) in [
        ('copy into', lines),
        ('copy into again', 2 * lines),
      ]) {
        step(
          '$lines $name',
          await _frames(() async {
            final wall = Stopwatch()..start();
            await tester.tap(find.text(l.notesCopyInto));
            await _until(tester, () => copied() >= want);
            step('$lines $name words shown', '${wall.elapsedMilliseconds}ms');
          }),
        );
        await tester.pump(const Duration(seconds: 3));
      }
      // Sign it: the note and the record of what was copied, together.
      await tester.tap(find.text(l.noteSign));
      await _until(
        tester,
        () => find.text(l.noteSignConfirm).evaluate().isNotEmpty,
      );
      step(
        '$lines sign with copies',
        await _frames(() async {
          final wall = Stopwatch()..start();
          await tester.tap(find.text(l.noteSignConfirm));
          await _until(
            tester,
            () => part().document.toPlainText().trim().isEmpty,
          );
          step(
            '$lines sign with copies pane empty',
            '${wall.elapsedMilliseconds}ms',
          );
        }),
      );
      final records = (await tester.runAsync(
        () => store.search(resourceType: 'Provenance', parameters: {}),
      ))!.whereType<Provenance>().toList();
      step(
        '$lines sign with copies records',
        '${records.length} with '
            '${records.isEmpty ? 0 : records.single.entity?.length ?? 0} '
            'source(s)',
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 1)),
      );
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)),
      );
    }
  });
}
