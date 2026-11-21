import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/language/language_choice.dart';
import 'package:scarab/features/language/language_screen.dart';
import 'package:scarab/l10n/l10n.dart';

/// The languages offered are the translation files present, each named in
/// its own language (an endonym), with nothing listed in code. Adding a
/// file adds a language: `tool/l10n/add_language_check.sh` proves it by
/// adding one to a copy of the app and running this test there.
void main() {
  final files = Directory('lib/l10n')
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.arb'))
      .toList();
  final endonyms = {
    for (final f in files)
      (jsonDecode(f.readAsStringSync()) as Map<String, dynamic>)['@@locale']
              as String:
          (jsonDecode(f.readAsStringSync())
                  as Map<String, dynamic>)['languageName']
              as String,
  };

  test('the app supports exactly the languages it has files for', () {
    expect(
      AppLocalizations.supportedLocales.map((l) => l.toLanguageTag()).toSet(),
      endonyms.keys.toSet(),
    );
  });

  testWidgets('each language is listed in its own name, and choosing one '
      'keeps it', (tester) async {
    final store = MemoryLanguageStore();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [languageStoreProvider.overrideWithValue(store)],
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const LanguageScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final MapEntry(key: tag, value: name) in endonyms.entries) {
      final tile = find.byKey(ValueKey('language-$tag'));
      await tester.ensureVisible(tile);
      expect(
        tester.widget<ListTile>(tile).title,
        isA<Text>().having((t) => t.data, 'text', name),
        reason: tag,
      );
    }
    final last = endonyms.keys.last;
    await tester.tap(find.byKey(ValueKey('language-$last')));
    await tester.pumpAndSettle();
    expect(store.read(), last);
  });
}
