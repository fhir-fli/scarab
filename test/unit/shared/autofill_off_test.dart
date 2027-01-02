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
/// default is an empty list). These are the widgets that take the
/// setting, by the name they are built with. A box built another way (an
/// import with a prefix, a class that extends one of these) is not seen
/// here; the device run is what shows the phone is handed nothing.
const _boxes = [
  'TextField',
  'TextFormField',
  'CupertinoTextField',
  'CupertinoTextField.borderless',
  'CupertinoTextFormFieldRow',
  'EditableText',
];

/// Widgets that build a text box with no such setting, which stays on in
/// Dart: Android is covered by ScarabFlutterView (last test, and
/// run_autofill_probe.sh in its view mode); an iPhone is not (item 18,
/// open). Each is counted, so one more is a decision and not an accident.
/// The list is every file of material_ui 1.11.1 and cupertino_ui 1.1.7
/// that builds a text box without passing `autofillHints` on, and the
/// note editor's toolbar.
///
/// - SearchBar and SearchAnchor (search_anchor.dart), showSearch
///   (search.dart), CupertinoSearchTextField (search_field.dart).
/// - DropdownMenu (dropdown_menu.dart). The two here are not typeable on
///   a phone (text_menu_everywhere_test.dart keeps them so), so they
///   open no keyboard and reach no autofill there.
/// - Autocomplete (autocomplete.dart) when it builds its own box. The two
///   here (the specialty, the allergy form's reactions) pass
///   `fieldViewBuilder`, a TextField the first test sees; the third test
///   keeps them so.
/// - The date and time pickers' typed entry (date_picker.dart,
///   input_date_picker_form_field.dart, time_picker.dart).
/// - The note editor's toolbar, flutter_quill 11.6.0: the link dialog's
///   two boxes (link_dialog.dart, hints name and url) and the colour
///   dialog's hex box, behind the text and background colour buttons
///   (color_dialog.dart); its search dialog's box (search_dialog.dart),
///   which the toolbar here leaves out (`showSearchButton: false`). The
///   editor itself sends no autofill setting.
const _noSetting = {
  'SearchBar': 1,
  'SearchAnchor': 0,
  'SearchAnchor.bar': 0,
  'showSearch': 0,
  'CupertinoSearchTextField': 0,
  'DropdownMenu': 2,
  'Autocomplete': 2,
  'RawAutocomplete': 0,
  'showDatePicker': 0,
  'showDateRangePicker': 0,
  'DatePickerDialog': 0,
  'DateRangePickerDialog': 0,
  'InputDatePickerFormField': 0,
  'showTimePicker': 0,
  'TimePickerDialog': 0,
  'QuillSimpleToolbar': 1,
  'QuillToolbarSearchButton': 0,
  'QuillToolbarLinkStyleButton': 0,
  'QuillToolbarLinkStyleButton2': 0,
  'QuillToolbarColorButton': 0,
};

/// Every place [name] is built in [source].
Iterable<RegExpMatch> _built(String name, String source) => RegExp(
  '(?<![A-Za-z0-9_.])${RegExp.escape(name)}(<[^>]*>)?\\(',
).allMatches(source);

Iterable<File> get _dartFiles =>
    Directory(
          'lib',
        )
        .listSync(recursive: true)
        .whereType<File>()
        .where(
          (f) => f.path.endsWith('.dart'),
        );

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
  test('every text box that can turn autofill off does', () {
    final on = <String>[];
    var found = 0;
    for (final file in _dartFiles) {
      final source = file.readAsStringSync();
      for (final box in _boxes) {
        for (final m in _built(box, source)) {
          found++;
          if (!RegExp(
            r'autofillHints:\s*null\s*,',
          ).hasMatch(_call(source, m.end - 1))) {
            final line = '\n'.allMatches(source.substring(0, m.start)).length;
            on.add('${file.path} line ${line + 1}: $box');
          }
        }
      }
    }
    expect(on, isEmpty);
    // 10 on 2026-12-28. None at all means the search broke.
    expect(found, greaterThan(0));
  });

  test('the boxes with no setting of their own are the ones counted', () {
    final found = {for (final name in _noSetting.keys) name: 0};
    for (final file in _dartFiles) {
      final source = file.readAsStringSync();
      for (final name in _noSetting.keys) {
        found[name] = found[name]! + _built(name, source).length;
      }
    }
    expect(found, _noSetting);
  });

  test('each Autocomplete builds its box here, and the note toolbar '
      'has no search box', () {
    for (final file in _dartFiles) {
      final source = file.readAsStringSync();
      for (final m in _built('Autocomplete', source)) {
        expect(
          _call(source, m.end - 1),
          contains('fieldViewBuilder:'),
          reason: file.path,
        );
      }
      for (final m in _built('QuillSimpleToolbar', source)) {
        expect(
          RegExp(
            r'showSearchButton:\s*false\s*,',
          ).hasMatch(_call(source, m.end - 1)),
          isTrue,
          reason: file.path,
        );
      }
    }
  });

  test('nothing in the app names an autofill hint or groups boxes for '
      'autofill', () {
    final named = <String>[];
    for (final file in _dartFiles) {
      if (RegExp(
        r'\bAutofillHints\.|\bAutofillGroup\b',
      ).hasMatch(file.readAsStringSync())) {
        named.add(file.path);
      }
    }
    expect(named, isEmpty);
  });

  test("the Android view hands the phone's autofill service no boxes", () {
    // Text only: that the phone is handed nothing is shown on a device,
    // by tool/device_tests/run_autofill_probe.sh.
    final view = File(
      'android/app/src/main/kotlin/dev/fhirfli/scarab/ScarabFlutterView.kt',
    ).readAsStringSync();
    final marks = RegExp(
      r'importantForAutofill\s*=\s*View\.(\w+)',
    ).allMatches(view).map((m) => m.group(1)).toList();
    expect(marks, ['IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS']);
    expect(
      RegExp(
        r'override fun onProvideAutofillVirtualStructure\('
        r'\s*structure: ViewStructure,\s*flags: Int,?\s*\)\s*\{\s*\}',
      ).hasMatch(view),
      isTrue,
    );
    expect(
      RegExp(
        r'override fun autofill\(\s*values: SparseArray<AutofillValue>,?'
        r'\s*\)\s*\{\s*\}',
      ).hasMatch(view),
      isTrue,
    );
    final fragment = File(
      'android/app/src/main/kotlin/dev/fhirfli/scarab/'
      'ScarabFlutterFragment.kt',
    ).readAsStringSync();
    expect(fragment, contains('ScarabFlutterView('));
  });
}
