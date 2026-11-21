import 'dart:convert';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:scarab/l10n/l10n.dart';

/// Haitian Creole has its own text for what Flutter draws itself
/// (lib/l10n/flutter_text/flutter_text_ht.dart). Every member Flutter's
/// English classes define is checked against ours, read from the very
/// package versions the app resolves, so a member Flutter adds, or a string
/// left in English, fails here.
void main() {
  final roots = {
    for (final p
        in (jsonDecode(
              File('.dart_tool/package_config.json').readAsStringSync(),
            ) as Map<String, dynamic>)['packages']
            as List<dynamic>)
      (p as Map<String, dynamic>)['name'] as String: Uri.parse(
        p['rootUri'] as String,
      ).toFilePath(),
  };
  final flutterFiles = {
    'Material':
        '${roots['material_ui']}/lib/src/l10n/generated_material_localizations.dart',
    'Cupertino':
        '${roots['cupertino_ui']}/lib/src/l10n/generated_cupertino_localizations.dart',
    'Widgets':
        '${roots['flutter_localizations']}/lib/src/l10n/generated_widgets_localizations.dart',
  };
  final ours = File(
    'lib/l10n/flutter_text/flutter_text_ht.dart',
  ).readAsStringSync();

  // Same in Kreyòl as in English: clock abbreviations, OK, the date
  // separator.
  const sameAsEnglish = {'AM', 'PM', 'OK', '/'};
  // Kept as Flutter's French: what the keyboard keys carry, and the date
  // order codes.
  // dateHelpText: jou/mwa/ane shorten to jj/mm/aaaa, as French does.
  bool keptFrench(String name) =>
      name.startsWith('keyboardKey') ||
      name == 'dateHelpText' ||
      name == 'datePickerDateOrderString' ||
      name == 'datePickerDateTimeOrderString';

  for (final MapEntry(key: kind, value: path) in flutterFiles.entries) {
    test('$kind: every member Flutter has is in Kreyòl', () {
      final flutter = File(path).readAsStringSync();
      final en = _members(_class(flutter, '${kind}LocalizationEn'));
      final fr = _members(_class(flutter, '${kind}LocalizationFr'));
      final ht = _members(_class(ours, '${kind}LocalizationHt'));
      expect(en, isNotEmpty);
      expect(ht.keys.toSet(), en.keys.toSet());
      for (final MapEntry(key: name, value: english) in en.entries) {
        final kreyol = ht[name]!;
        if (keptFrench(name)) {
          expect(kreyol, fr[name], reason: name);
        } else if (english == 'null' || !_isText(english)) {
          // A plural form English lacks, or an enum: nothing to word.
          continue;
        } else {
          expect(_isText(kreyol), isTrue, reason: '$name has no Kreyòl');
          if (sameAsEnglish.contains(_text(english))) continue;
          expect(kreyol, isNot(english), reason: '$name is in English');
          expect(kreyol, isNot(fr[name]), reason: '$name is in French');
        }
      }
    });
  }

  testWidgets("Flutter's own widgets speak Kreyòl, and French stays French", (
    tester,
  ) async {
    late BuildContext context;
    Future<void> show(Locale locale) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      );
    }

    await show(const Locale('ht'));
    expect(MaterialLocalizations.of(context).backButtonTooltip, 'Retounen');
    expect(CupertinoLocalizations.of(context).todayLabel, 'Jodi a');
    expect(WidgetsLocalizations.of(context).copyButtonLabel, 'Kopye');
    expect(Directionality.of(context), TextDirection.ltr);
    expect(
      DateFormat.yMMMMd('ht').format(DateTime(2026, 11, 21)),
      '21 novanm 2026',
    );
    expect(
      MaterialLocalizations.of(context).formatMonthYear(DateTime(2026, 11)),
      'novanm 2026',
    );
    expect(context.l10n.formatLocale, 'ht');

    await show(const Locale('fr'));
    expect(MaterialLocalizations.of(context).backButtonTooltip, 'Retour');
  });
}

String _class(String source, String name) {
  final start = source.indexOf('\nclass $name ');
  expect(start, isNot(-1), reason: 'class $name');
  return source.substring(start, source.indexOf('\n}\n', start));
}

/// Each overridden getter's name and the Dart expression it returns.
Map<String, String> _members(String body) => {
  for (final m in RegExp(
    r'@override\n\s+\S+ get (\w+) =>\s*(.*?);\n',
    dotAll: true,
  ).allMatches(body))
    m.group(1)!: m.group(2)!.trim(),
};

bool _isText(String expression) => RegExp('''^r?['"]''').hasMatch(expression);

String _text(String expression) => expression
    .replaceFirst(RegExp('^r?'), '')
    .substring(1)
    .replaceFirst(
      RegExp(r'''['"]$'''),
      '',
    );
