// A note drawn in pieces (noteChunks, NotePiece) must look the same as the
// whole: same height, same list numbers, every line at the same place.
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/note_xhtml.dart';
import 'package:scarab/features/chart/widgets/note_piece.dart';

List<Map<String, dynamic>> line(String text, Map<String, dynamic>? a) => [
  {
    'insert': 'Heparin',
    'attributes': {'bold': true},
  },
  {'insert': ' $text'},
  {'insert': '\n', 'attributes': ?a},
];

/// Every line format the writer keeps: short mixed runs, then long runs of
/// one kind each, long enough to be cut inside.
List<Map<String, dynamic>> mixed() => [
  for (var i = 0; i < 60; i++)
    ...line('mixed $i', switch (i % 12) {
      0 => {'header': 2},
      1 || 2 || 3 => {'list': 'ordered'},
      4 => {'list': 'ordered', 'indent': 1},
      5 => {'list': 'ordered'},
      6 || 7 => {'list': 'bullet'},
      8 => {'indent': 1},
      9 => {'align': 'center'},
      _ => null,
    }),
  for (var i = 0; i < 45; i++)
    ...line('bullet $i', {
      'list': 'bullet',
      if (i % 5 == 4) 'indent': 1,
    }),
  ...line('between', null),
  for (var i = 0; i < 45; i++) ...line('indented $i', {'indent': 1}),
  ...line('between', null),
  for (var i = 0; i < 45; i++) ...line('centred $i', {'align': 'center'}),
  ...line('between', null),
  for (var i = 0; i < 45; i++) ...line('rtl $i', {'direction': 'rtl'}),
  ...line('between', null),
  for (var i = 0; i < 30; i++) ...line('numbered $i', {'list': 'ordered'}),
];

Widget editor(List<Map<String, dynamic>> ops) => QuillEditor(
  controller: QuillController(
    document: Document.fromJson(ops),
    selection: const TextSelection.collapsed(offset: 0),
    readOnly: true,
  ),
  focusNode: FocusNode(),
  scrollController: ScrollController(),
  config: const QuillEditorConfig(scrollable: false),
);

Future<void> show(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [FlutterQuillLocalizations.delegate],
      home: Scaffold(
        body: SingleChildScrollView(
          child: Column(key: const Key('note'), children: [child]),
        ),
      ),
    ),
  );
  await tester.pump();
}

double height(WidgetTester tester) =>
    tester.getSize(find.byKey(const Key('note'))).height;

List<String> numbers(WidgetTester tester) => [
  for (final t in tester.widgetList<Text>(find.byType(Text)))
    if (RegExp(r'^[0-9a-z]+\.$').hasMatch(t.data ?? '')) t.data!,
];

/// Where each line's words start on screen, top to bottom.
List<Offset> places(WidgetTester tester) => [
  for (final e in find.textContaining('Heparin', findRichText: true).evaluate())
    tester.getTopLeft(find.byWidget(e.widget)),
]..sort((a, b) => a.dy.compareTo(b.dy));

void main() {
  testWidgets('pieces drawn one under another match the whole', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 20000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ops = mixed();
    await show(tester, editor(ops));
    final whole = height(tester);
    final wholeNumbers = numbers(tester);
    final wholePlaces = places(tester);
    final chunks = noteChunks(ops);
    expect(chunks.length, greaterThan(5));
    await show(
      tester,
      Column(
        children: [
          for (final c in chunks)
            NotePiece(ops: c, direction: TextDirection.ltr),
        ],
      ),
    );
    expect(height(tester), whole);
    expect(numbers(tester), wholeNumbers);
    expect(wholeNumbers, isNotEmpty);
    expect(places(tester), wholePlaces);
    // Every line's first word is found (lines of one block share a
    // RichText, so fewer places than lines).
    expect(wholePlaces.length, greaterThan(250));
  });
}
