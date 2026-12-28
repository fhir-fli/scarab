import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Widgets that draw selectable or typeable text, each with a text menu
/// (Flutter 3.50: every widget that builds an EditableText or a
/// SelectableRegion, and flutter_quill's editor). DropdownMenu is left
/// out: on a phone its field is a button, with no selection and no menu
/// (dropdown_menu.dart isButton, enableInteractiveSelection: !isButton),
/// unless requestFocusOnTap is set, which [_dropdownTypeable] refuses.
const _textWidgets = {
  'TextField': 'contextMenuBuilder',
  'TextFormField': 'contextMenuBuilder',
  'CupertinoTextField': 'contextMenuBuilder',
  'CupertinoSearchTextField': 'contextMenuBuilder',
  'SelectableText': 'contextMenuBuilder',
  'SelectableText.rich': 'contextMenuBuilder',
  'SelectionArea': 'contextMenuBuilder',
  'SelectableRegion': 'contextMenuBuilder',
  'EditableText': 'contextMenuBuilder',
  'SearchBar': 'contextMenuBuilder',
  'SearchAnchor.bar': 'contextMenuBuilder',
  'QuillEditorConfig': 'contextMenuBuilder',
};

/// The text of the call that starts at [open] (an opening bracket).
String _call(String source, int open) {
  var depth = 0;
  for (var i = open; i < source.length; i++) {
    final c = source[i];
    if (c == '(') depth++;
    if (c == ')' && --depth == 0) return source.substring(open, i + 1);
  }
  return source.substring(open);
}

Iterable<File> get _dartFiles =>
    Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));

void main() {
  test("every text widget in the app has Scarab's text menu", () {
    final missing = <String>[];
    var found = 0;
    for (final file in _dartFiles) {
      final source = file.readAsStringSync();
      for (final MapEntry(key: widget, value: builder)
          in _textWidgets.entries) {
        final pattern = RegExp(
          '(?<![A-Za-z0-9_.])${RegExp.escape(widget)}(<[^>]*>)?\\(',
        );
        for (final m in pattern.allMatches(source)) {
          found++;
          final call = _call(source, m.end - 1);
          if (!RegExp(
            '$builder:\\s*(scarabTextMenu|scarabNoteMenu|'
            r'recoveryCodeMenu)\b',
          ).hasMatch(call)) {
            final line = '\n'.allMatches(source.substring(0, m.start)).length;
            missing.add('${file.path} line ${line + 1}: $widget');
          }
        }
      }
    }
    expect(missing, isEmpty);
    // 10 text fields, 4 selectable texts, 1 search bar and 2 note editors
    // on 2026-12-28; fewer means the search broke.
    expect(found, greaterThanOrEqualTo(17));
  });

  test('the app starts with the clipboard in front of the phone', () {
    // Tests run under a test binding, so only this shows main() makes
    // ScarabBinding and installs the note editor's gate.
    expect(
      _mainStartsTheGate.hasMatch(File('lib/main.dart').readAsStringSync()),
      isTrue,
    );
  });

  test("the app's binding listens for the keyboard's Copy, Cut and Paste", () {
    // No test can make ScarabBinding (a test has its own binding), so
    // only this shows it sets the handler ScarabFlutterView.kt calls.
    expect(
      RegExp(
        r'ScarabBinding\(\) \{\s*'
        r'ScarabClipboard\.channel\.setMethodCallHandler\(keyboardAsked\);',
      ).hasMatch(
        File('lib/core/security/scarab_clipboard.dart').readAsStringSync(),
      ),
      isTrue,
    );
  });

  test('no drop-down is made typeable', () {
    final typeable = [
      for (final file in _dartFiles)
        if (_dropdownTypeable.hasMatch(file.readAsStringSync())) file.path,
    ];
    expect(typeable, isEmpty);
  });

  test('the search finds a text widget it is not told about by name', () {
    // A TextField written with a type argument, or on a new line, still
    // counts.
    const source = 'final a = TextField(\n  key: k,\n);';
    final pattern = RegExp(r'(?<![A-Za-z0-9_.])TextField(<[^>]*>)?\(');
    expect(pattern.allMatches(source), hasLength(1));
    expect(_call(source, pattern.firstMatch(source)!.end - 1), contains('key'));
  });
}

final _mainStartsTheGate = RegExp(
  r'Future<void> main\(\) \{\s*ScarabBinding\(\);\s*'
  r'QuillClipboardGate\.install\(\);\s*return runScarab\(\);',
);

final _dropdownTypeable = RegExp(r'requestFocusOnTap:\s*true');
