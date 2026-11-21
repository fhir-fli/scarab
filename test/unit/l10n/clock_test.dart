import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Patterns that print a 12-hour time: intl's `j`/`jm`/`jms` skeletons
/// (the locale's own clock, 12-hour in English) and any pattern with `h`
/// or `K` (12-hour hours) or `a` (a.m./p.m.).
final _twelveHour = RegExp(
  r'''\b(add_)?(j|jm|jms|jmv|jmz|jv|jz)\(|DateFormat\(\s*['"][^'"]*[hKa]''',
);

void main() {
  test('the instrument finds a 12-hour time and passes a 24-hour one', () {
    expect(_twelveHour.hasMatch('DateFormat.jm(locale)'), isTrue);
    expect(_twelveHour.hasMatch('DateFormat.yMd(l).add_jm()'), isTrue);
    expect(_twelveHour.hasMatch("DateFormat('h:mm a')"), isTrue);
    expect(_twelveHour.hasMatch('DateFormat.yMd(l).add_Hm()'), isFalse);
    expect(_twelveHour.hasMatch("DateFormat('HH:mm')"), isFalse);
  });

  test('no time in the app is formatted on the 12-hour clock', () {
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where((f) => !f.path.contains('/l10n/app_localizations'))
        .toList();
    // One known user of a time format is in the scan.
    expect(
      files.map((f) => f.path),
      contains(endsWith('recovery_screens.dart')),
    );
    final hits = [
      for (final f in files)
        for (final (i, line) in f.readAsLinesSync().indexed)
          if (_twelveHour.hasMatch(line)) '${f.path}:${i + 1}: $line',
    ];
    expect(hits, isEmpty);
  });
}
