import 'dart:convert';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter/foundation.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/security/session.dart';

/// A demo build (`--dart-define=SCARAB_DEMO=true`) puts fake patients in the
/// store: the chart's, of the-tinkering prototype visit-v44, and the ten of
/// the Patients screen, of patients-v15. Never in a release build,
/// so fake records cannot reach a store that holds real ones.
const bool scarabDemo = bool.fromEnvironment('SCARAB_DEMO') && !kReleaseMode;

/// Opens the store, then adds each bundle of fake records not there yet.
class DemoStoreOpener implements StoreOpener {
  DemoStoreOpener(this.inner, this.bundles);

  final StoreOpener inner;

  /// `assets/demo_patient.json`, made by `tool/demo_patient.py`, and
  /// `assets/demo_patients.json`, made by `tool/demo_patients.py`.
  final List<String> bundles;

  @override
  Future<DeviceStore> open(String passphrase) async {
    final store = await inner.open(passphrase);
    try {
      for (final b in bundles) {
        await loadDemoPatient(store, b);
      }
    } catch (_) {
      await store.close();
      rethrow;
    }
    return store;
  }

  @override
  Future<void> destroy() => inner.destroy();
}

/// Stores the records of [bundleJson] under their own ids, all in one
/// transaction, unless the store already holds any of them.
Future<void> loadDemoPatient(DeviceStore store, String bundleJson) async {
  final bundle = Bundle.fromJson(
    jsonDecode(bundleJson) as Map<String, dynamic>,
  );
  final records = [
    for (final e in bundle.entry ?? <BundleEntry>[])
      if (e.resource != null) e.resource!,
  ];
  if (records.isEmpty) return;
  await store.addAllUnlessHeld(records);
}
