import 'dart:convert';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter/foundation.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/security/session.dart';

/// A demo build (`--dart-define=SCARAB_DEMO=true`) puts the fake patient of
/// the-tinkering prototype visit-v44 in the store. Never in a release build,
/// so fake records cannot reach a store that holds real ones.
const bool scarabDemo = bool.fromEnvironment('SCARAB_DEMO') && !kReleaseMode;

/// Opens the store, then adds the fake patient if it is not there yet.
class DemoStoreOpener implements StoreOpener {
  DemoStoreOpener(this.inner, this.bundleJson);

  final StoreOpener inner;

  /// `assets/demo_patient.json`, made by `tool/demo_patient.py`.
  final String bundleJson;

  @override
  Future<FhirStore> open(String passphrase) async {
    final store = await inner.open(passphrase);
    try {
      await loadDemoPatient(store, bundleJson);
    } catch (_) {
      await store.db.close();
      rethrow;
    }
    return store;
  }

  @override
  Future<void> destroy() => inner.destroy();
}

/// Stores the records of [bundleJson] under their own ids, all in one
/// transaction, unless the store already holds any of them.
Future<void> loadDemoPatient(FhirStore store, String bundleJson) async {
  final bundle = Bundle.fromJson(
    jsonDecode(bundleJson) as Map<String, dynamic>,
  );
  final records = [
    for (final e in bundle.entry ?? <BundleEntry>[])
      if (e.resource != null) e.resource!,
  ];
  if (records.isEmpty || (await store.db.heldKeys(records)).isNotEmpty) {
    return;
  }
  await store.db.saveResourceList(records);
}
