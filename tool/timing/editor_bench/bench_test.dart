// Opens each editor on a note of LINES lines, then types 50 characters at
// the end and 20 at the top (inside the first line's bold words); writes
// wall time and frame times (build + raster) to results.tsv line by line.
// Editors: flutter_quill, fleather, super_editor.
import 'dart:io';

import 'package:fleather/fleather.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_quill/flutter_quill.dart' as q;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:super_editor/super_editor.dart' as se;

// On a phone the host folder does not exist: rows also go to the log as
// "ROW\t..." lines, which run-pixel.sh saves from flutter drive's output.
const _outDir = String.fromEnvironment('OUT');
final File? out = Platform.isAndroid
    ? null
    : (File('$_outDir/results.tsv')..writeAsStringSync(
        'editor\tlines\tstep\twall_ms\tframes\tworst_frame_ms\tmedian_frame_ms\n',
      ));
void row(List<Object> f) {
  // ignore: avoid_print
  print('ROW\t${f.join('\t')}');
  out?.writeAsStringSync('${f.join('\t')}\n', mode: FileMode.append, flush: true);
}

List<Map<String, dynamic>> quillOps(int lines) => [
  for (var i = 0; i < lines; i++) ...[
    {
      'insert': 'Line $i: ',
      'attributes': {'bold': true},
    },
    {
      'insert': 'left rib fractures 7–9, ',
      'attributes': {'color': '#d32f2f'},
    },
    {
      'insert': 'small pneumothorax, chest tube to suction',
      'attributes': {'italic': true},
    },
    {
      'insert': '\n',
      if (i.isOdd) 'attributes': {'list': 'bullet'},
    },
  ],
];
List<Map<String, dynamic>> fleatherOps(int lines) => [
  for (var i = 0; i < lines; i++) ...[
    {
      'insert': 'Line $i: ',
      'attributes': {'b': true},
    },
    {
      'insert': 'left rib fractures 7–9, ',
      'attributes': {'fg': 0xFFD32F2F},
    },
    {
      'insert': 'small pneumothorax, chest tube to suction',
      'attributes': {'i': true},
    },
    {
      'insert': '\n',
      if (i.isOdd) 'attributes': {'block': 'ul'},
    },
  ],
];

final timings = <FrameTiming>[];
void collect(List<FrameTiming> t) => timings.addAll(t);
double ms(Duration d) => d.inMicroseconds / 1000;

Future<void> measure(
  WidgetTester tester,
  String editor,
  int lines,
  String step,
  Future<void> Function() act,
) async {
  await tester.pump(const Duration(milliseconds: 200));
  timings.clear();
  final sw = Stopwatch()..start();
  await act();
  sw.stop();
  await tester.pump(const Duration(milliseconds: 300));
  final f = [
    for (final t in timings) ms(t.buildDuration) + ms(t.rasterDuration),
  ]..sort();
  row([
    editor,
    lines,
    step,
    sw.elapsedMicroseconds / 1000,
    f.length,
    f.isEmpty ? '' : f.last.toStringAsFixed(1),
    f.isEmpty ? '' : f[f.length ~/ 2].toStringAsFixed(1),
  ]);
}

Widget app(Widget editor) => MaterialApp(
  localizationsDelegates: const [
    q.FlutterQuillLocalizations.delegate,
    FleatherLocalizations.delegate,
  ],
  home: Scaffold(body: SafeArea(child: editor)),
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  SchedulerBinding.instance.addTimingsCallback(collect);
  // Warm-up: both editors once, not recorded, so neither pays first-run cost.
  testWidgets('warm-up', (tester) async {
    final qc = q.QuillController(
      document: q.Document.fromJson(quillOps(20)),
      selection: const TextSelection.collapsed(offset: 0),
    );
    await tester.pumpWidget(app(q.QuillEditor.basic(controller: qc)));
    await tester.pump();
    final fc = FleatherController(
      document: ParchmentDocument.fromJson(fleatherOps(20)),
    );
    await tester.pumpWidget(app(FleatherEditor(controller: fc)));
    await tester.pump();
    final se0 = se.createDefaultDocumentEditor(
      document: se.MutableDocument(nodes: superNodes(20)),
      composer: se.MutableDocumentComposer(),
    );
    await tester.pumpWidget(app(se.SuperEditor(editor: se0)));
    await tester.pump();
    await tester.pumpWidget(app(const SizedBox()));
  });
  for (final lines in const [int.fromEnvironment("LINES", defaultValue: 20)]) {
    if (fleatherFirst) fleatherTest(lines);
    testWidgets('quill $lines', (tester) async {
      await tester.pumpWidget(app(const SizedBox()));
      final c = q.QuillController(
        document: q.Document.fromJson(quillOps(lines)),
        selection: const TextSelection.collapsed(offset: 0),
      );
      await measure(tester, 'flutter_quill', lines, 'open', () async {
        await tester.pumpWidget(app(q.QuillEditor.basic(controller: c)));
        await tester.pump();
      });
      await measure(tester, 'flutter_quill', lines, 'type 50', () async {
        for (var i = 0; i < 50; i++) {
          final at = c.document.length - 1;
          c.replaceText(at, 0, 'a', TextSelection.collapsed(offset: at + 1));
          await tester.pump();
        }
      });
      await measure(tester, 'flutter_quill', lines, 'type 20 top', () async {
        for (var i = 0; i < 20; i++) {
          c.replaceText(3 + i, 0, 'y', TextSelection.collapsed(offset: 4 + i));
          await tester.pump();
        }
      });
    });
    superTest(lines);
    if (!fleatherFirst) fleatherTest(lines);
  }
}

const fleatherFirst = bool.fromEnvironment('FLEATHER_FIRST');
void fleatherTest(int lines) {
  testWidgets('fleather $lines', (tester) async {
    await tester.pumpWidget(app(const SizedBox()));
    final c = FleatherController(
      document: ParchmentDocument.fromJson(fleatherOps(lines)),
    );
    await measure(tester, 'fleather', lines, 'open', () async {
      await tester.pumpWidget(app(FleatherEditor(controller: c)));
      await tester.pump();
    });
    await measure(tester, 'fleather', lines, 'type 50', () async {
      for (var i = 0; i < 50; i++) {
        final at = c.document.length - 1;
        c.replaceText(
          at,
          0,
          'a',
          selection: TextSelection.collapsed(offset: at + 1),
        );
        await tester.pump();
      }
    });
    await measure(tester, 'fleather', lines, 'type 20 top', () async {
      for (var i = 0; i < 20; i++) {
        c.replaceText(
          3 + i,
          0,
          'y',
          selection: TextSelection.collapsed(offset: 4 + i),
        );
        await tester.pump();
      }
    });
  });
}

/// The same note as super_editor nodes: a paragraph or bullet per line,
/// "Line i: " bold, the rest red then italic.
List<se.DocumentNode> superNodes(int lines) => [
  for (var i = 0; i < lines; i++)
    () {
      const a = 'left rib fractures 7–9, ';
      const b = 'small pneumothorax, chest tube to suction';
      final head = 'Line $i: ';
      final text = se.AttributedText('$head$a$b')
        ..addAttribution(se.boldAttribution, se.SpanRange(0, head.length - 1))
        ..addAttribution(
          se.ColorAttribution(const Color(0xFFD32F2F)),
          se.SpanRange(head.length, head.length + a.length - 1),
        )
        ..addAttribution(
          se.italicsAttribution,
          se.SpanRange(head.length + a.length, head.length + a.length + b.length - 1),
        );
      return i.isOdd
          ? se.ListItemNode.unordered(id: 'n$i', text: text)
          : se.ParagraphNode(id: 'n$i', text: text);
    }(),
];

void superTest(int lines) {
  testWidgets('super_editor $lines', (tester) async {
    await tester.pumpWidget(app(const SizedBox()));
    final doc = se.MutableDocument(nodes: superNodes(lines));
    final composer = se.MutableDocumentComposer();
    final editor = se.createDefaultDocumentEditor(document: doc, composer: composer);
    await measure(tester, 'super_editor', lines, 'open', () async {
      await tester.pumpWidget(app(se.SuperEditor(editor: editor)));
      await tester.pump();
    });
    void insert(String nodeId, int offset, String t) => editor.execute([
      se.InsertTextRequest(
        documentPosition: se.DocumentPosition(
          nodeId: nodeId,
          nodePosition: se.TextNodePosition(offset: offset),
        ),
        textToInsert: t,
        attributions: const {},
      ),
    ]);
    final last = 'n${lines - 1}';
    await measure(tester, 'super_editor', lines, 'type 50', () async {
      for (var i = 0; i < 50; i++) {
        final n = doc.getNodeById(last)! as se.TextNode;
        insert(last, n.text.length, 'a');
        await tester.pump();
      }
    });
    await measure(tester, 'super_editor', lines, 'type 20 top', () async {
      for (var i = 0; i < 20; i++) {
        insert('n0', 3 + i, 'y');
        await tester.pump();
      }
    });
  });
}
