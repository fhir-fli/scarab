// ScarabFlutterFragment repeats, for Scarab's own view, what Flutter's
// start-up code (FlutterActivityAndFragmentDelegate) does for the view
// Flutter makes. A Flutter upgrade can add a step there that Scarab's view
// then misses, with nothing failing on a laptop: the keyboard's Copy, Cut
// and Paste are only tested on a phone
// (tool/device_tests/run_keyboard_clipboard.sh).
//
// So the Flutter version and every line of that file naming its view, its
// first-frame listener or its first-frame flag are kept in
// tool/flutter_upgrade/start_up_code.txt, and this fails when the Flutter
// in use differs from them. After a Flutter upgrade: read what changed
// against ScarabFlutterFragment.kt's list, then run
// tool/flutter_upgrade/record_start_up_code.sh, which runs the phone test
// and, only when it passes, writes the file again (hipaa-program
// REQUEST-scarab item 15 c).

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _kept = 'tool/flutter_upgrade/start_up_code.txt';

const _delegate =
    'engine/src/flutter/shell/platform/android/io/flutter/embedding/android/'
    'FlutterActivityAndFragmentDelegate.java';

// The names ScarabFlutterFragment.kt's comment gives, in any case, so
// `FlutterView` the type and `getFlutterView` count too.
final _names = RegExp(
  'flutterView|flutterUiDisplayListener|isFirstFrameRendered',
  caseSensitive: false,
);

/// The Flutter in use and its start-up code's lines, as kept.
String _now() {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) fail('FLUTTER_ROOT is not set: run with flutter test');
  final version =
      (jsonDecode(
                File('$root/bin/cache/flutter.version.json').readAsStringSync(),
              )
              as Map<String, dynamic>)['frameworkVersion']
          as String;
  final lines = [
    for (final line in File('$root/$_delegate').readAsLinesSync())
      if (_names.hasMatch(line)) line.trim(),
  ];
  return ['flutter $version', ...lines, ''].join('\n');
}

void main() {
  test("Flutter's start-up code is the one Scarab's view was checked "
      'against on a phone', () {
    final now = _now();
    // The three names are there at all: a renamed file or field would
    // otherwise pass with nothing compared.
    for (final name in [
      'flutterView = new FlutterView(',
      'flutterUiDisplayListener',
      'isFirstFrameRendered',
    ]) {
      expect(now, contains(name));
    }
    // Written only by record_start_up_code.sh, after the phone test.
    if (Platform.environment['SCARAB_RECORD_START_UP_CODE'] == 'yes') {
      File(_kept).writeAsStringSync(now, flush: true);
    }
    final kept = File(_kept).readAsStringSync();
    final was = kept.split('\n').toSet();
    final added = [
      for (final l in now.split('\n'))
        if (!was.contains(l)) l,
    ];
    final gone = [
      for (final l in kept.split('\n'))
        if (!now.split('\n').contains(l)) l,
    ];
    expect(
      now,
      kept,
      reason:
          'Flutter or its start-up code changed since Scarab\'s view was '
          'last checked on a phone.\n'
          'New: ${added.isEmpty ? 'none' : '\n  ${added.join('\n  ')}'}\n'
          'Gone: ${gone.isEmpty ? 'none' : '\n  ${gone.join('\n  ')}'}\n'
          'Check each against the list in ScarabFlutterFragment.kt, then '
          'run tool/flutter_upgrade/record_start_up_code.sh.',
    );
  });
}
