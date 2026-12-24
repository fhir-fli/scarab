import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// ACCESS-ROLES.md, "Enforced": "The database inside FhirStore becomes
// private, so no screen can go around the check. A test fails if any file
// outside it reaches the database."
//
// Three walls, each read from every Dart file under lib/:
// - only the store's own file imports the database package;
// - the unchecked store (DeviceStore) is named only by the store, the
//   session, the store's opener and the demo loader, which write what the
//   app itself writes (the log, the people, the demo patient);
// - its test-only getter (`deviceStore`) is named only where it is
//   declared.

/// Every Dart file under lib/, as a path from the package root.
List<String> _libFiles() => [
  for (final f in Directory('lib').listSync(recursive: true))
    if (f is File && f.path.endsWith('.dart')) f.path,
]..sort();

List<String> _filesMatching(RegExp pattern) => [
  for (final path in _libFiles())
    if (pattern.hasMatch(File(path).readAsStringSync())) path,
];

void main() {
  test('the walk sees the whole of lib/', () {
    final files = _libFiles();
    // Counted independently: `find lib -name '*.dart' | wc -l` gave the
    // same number when this was written; a moved lib/ would drop it.
    expect(files.length, greaterThan(50));
    expect(files, contains('lib/core/fhir/fhir_store.dart'));
    expect(files, contains('lib/features/chart/chart_data.dart'));
  });

  test('only the store imports the database', () {
    expect(_filesMatching(RegExp(r'''import\s+['"]package:fhirant_db/''')), [
      'lib/core/fhir/fhir_store.dart',
    ]);
    // Nor any other way to reach SQLite or drift around it: the store's
    // own file alone, for its change stream (DeviceStore.changes).
    expect(
      _filesMatching(RegExp(r'''import\s+['"]package:(drift|sqlite3)''')),
      ['lib/core/fhir/fhir_store.dart'],
    );
  });

  test('only the store, the session, the opener and the demo loader name '
      'the unchecked store', () {
    expect(_filesMatching(RegExp(r'\bDeviceStore\b')), [
      'lib/core/fhir/demo_patient.dart',
      'lib/core/fhir/fhir_store.dart',
      'lib/core/security/file_store_opener.dart',
      'lib/core/security/session.dart',
    ]);
  });

  test('only the session makes a checked store, so only it sets whose '
      'access a store has', () {
    expect(_filesMatching(RegExp(r'\bFhirStore\(')), [
      'lib/core/fhir/fhir_store.dart',
      'lib/core/security/session.dart',
    ]);
  });

  test('no file in the app uses the test-only getter', () {
    expect(_filesMatching(RegExp(r'\bdeviceStore\b')), [
      'lib/core/security/session.dart',
    ]);
    expect(_filesMatching(RegExp(r'\bget deviceStore\b')), [
      'lib/core/security/session.dart',
    ]);
  });
}
