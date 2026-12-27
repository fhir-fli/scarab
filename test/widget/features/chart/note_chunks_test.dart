// A note drawn in pieces (noteChunks) must look the same as the whole:
// same height, same list numbers.
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/note_xhtml.dart';

/// 120 lines mixing every line format the writer keeps.
List<Map<String, dynamic>> mixed() => [
  for (var i = 0; i < 120; i++) ...[
    {
      'insert': 'Heparin',
      'attributes': {'bold': true},
    },
    {'insert': ' 5000 units twice daily, line $i'},
    {
      'insert': '\n',
      'attributes': ?switch (i % 12) {
        0 => {'header': 2},
        1 || 2 || 3 => {'list': 'ordered'},
        4 => {'list': 'ordered', 'indent': 1},
        5 => {'list': 'ordered'},
        6 || 7 => {'list': 'bullet'},
        8 => {'indent': 1},
        9 => {'align': 'center'},
        _ => null,
      },
    },
  ],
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

Future<double> height(WidgetTester tester, Widget child) async {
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
  return tester.getSize(find.byKey(const Key('note'))).height;
}

List<String> numbers(WidgetTester tester) => [
  for (final t in tester.widgetList<Text>(find.byType(Text)))
    if (RegExp(r'^[0-9a-z]+\.$').hasMatch(t.data ?? '')) t.data!,
];

void main() {
  testWidgets('pieces drawn one under another match the whole', (
    tester,
  ) async {
    final ops = mixed();
    final whole = await height(tester, editor(ops));
    final wholeNumbers = numbers(tester);
    final chunks = noteChunks(ops);
    expect(chunks.length, greaterThan(1));
    final pieces = await height(
      tester,
      Column(children: [for (final c in chunks) editor(c)]),
    );
    expect(pieces, whole);
    expect(numbers(tester), wholeNumbers);
    expect(wholeNumbers, isNotEmpty);
  });
}
