import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'ui_literals.dart';

void main() {
  group('the instrument', () {
    test('finds text in each shown position, in any script', () {
      expect(uiLiterals("Text('Hello')"), hasLength(1));
      expect(uiLiterals("const Text('No vitals recorded.')"), hasLength(1));
      expect(uiLiterals("tooltip: 'Add problem',"), hasLength(1));
      expect(uiLiterals('labelText: "Your name",'), hasLength(1));
      expect(uiLiterals("title: 'مرحبا'"), hasLength(1));
      expect(uiLiterals("Tab(text: 'Recent')"), hasLength(1));
      expect(uiLiterals(r"Text('Error: $e')"), hasLength(1));
    });

    test('ignores keys, codes, and interpolation without words', () {
      expect(uiLiterals("ValueKey('pin-key-OK')"), isEmpty);
      expect(uiLiterals("resourceType: 'Patient'"), isEmpty);
      expect(uiLiterals(r"Text('${a.name}')"), isEmpty);
      expect(uiLiterals("Text('?')"), isEmpty);
      expect(uiLiterals('Text(context.l10n.noVitals)'), isEmpty);
    });
  });

  test('no screen has text written into its code', () {
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        // Generated: the ARB files' own output, and the router.
        .where((f) => !f.path.contains('/l10n/app_localizations'))
        .where((f) => !f.path.endsWith('.gr.dart'))
        .toList();
    // The scan covers the screens: proven by one known file being in it.
    expect(
      files.map((f) => f.path),
      contains(endsWith('patient_list_hub_screen.dart')),
    );
    final found = [
      for (final f in files)
        for (final hit in uiLiterals(f.readAsStringSync())) '${f.path}:$hit',
    ];
    expect(found, isEmpty, reason: found.join('\n'));
  });
}
