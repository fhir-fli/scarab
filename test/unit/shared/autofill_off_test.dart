import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// No box in Scarab is offered to the phone's autofill service
/// (hipaa-program REQUEST-scarab item 18; Grey 2026-12-28). Measured
/// 2026-12-28 with a test service that asks to save
/// (tool/device_tests/run_autofill_probe.sh): a name typed in Scarab was
/// handed to it when the person left and tapped Android's "Save".
///
/// Flutter turns autofill on for a text box unless its `autofillHints`
/// is null (Flutter 3.50 editable_text.dart: `autofillHints != null ?
/// AutofillConfiguration(...) : AutofillConfiguration.disabled`; the
/// default is an empty list). These widgets take the setting.
const _boxes = [
  'TextField',
  'TextFormField',
  'CupertinoTextField',
  'CupertinoTextField.borderless',
  'CupertinoSearchTextField',
  'EditableText',
];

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

void main() {
  test('every text box in the app turns autofill off', () {
    final on = <String>[];
    var found = 0;
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    for (final file in files) {
      final source = file.readAsStringSync();
      for (final box in _boxes) {
        final pattern = RegExp(
          '(?<![A-Za-z0-9_.])${RegExp.escape(box)}(<[^>]*>)?\\(',
        );
        for (final m in pattern.allMatches(source)) {
          found++;
          if (!RegExp(
            r'autofillHints:\s*null\b',
          ).hasMatch(_call(source, m.end - 1))) {
            final line = '\n'.allMatches(source.substring(0, m.start)).length;
            on.add('${file.path} line ${line + 1}: $box');
          }
        }
      }
    }
    expect(on, isEmpty);
    // 10 text boxes on 2026-12-28; fewer means the search broke.
    expect(found, greaterThanOrEqualTo(10));
  });

  test('nothing in the app names an autofill hint or groups boxes for '
      'autofill', () {
    final named = <String>[];
    for (final file
        in Directory('lib')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))) {
      if (RegExp(
        r'\bAutofillHints\.|\bAutofillGroup\b',
      ).hasMatch(file.readAsStringSync())) {
        named.add(file.path);
      }
    }
    expect(named, isEmpty);
  });

  test("the Android view hands the phone's autofill service no boxes: a "
      'search bar, and any box that comes with a package, has no setting '
      'of its own', () {
    final view = File(
      'android/app/src/main/kotlin/dev/fhirfli/scarab/ScarabFlutterView.kt',
    ).readAsStringSync();
    expect(
      view,
      contains(
        'importantForAutofill = '
        'View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS',
      ),
    );
    expect(
      RegExp(
        r'override fun onProvideAutofillVirtualStructure\('
        r'structure: ViewStructure, flags: Int\) \{\}',
      ).hasMatch(view),
      isTrue,
    );
    expect(
      RegExp(
        r'override fun autofill\(values: SparseArray<AutofillValue>\) \{\}',
      ).hasMatch(view),
      isTrue,
    );
  });
}
