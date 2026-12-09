import 'dart:convert';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/security/session.dart';

/// A demo build (`--dart-define=SCARAB_DEMO=true`) puts the fake patient of
/// the-tinkering prototype visit-v44 in the store. Fake data only.
const scarabDemo = bool.fromEnvironment('SCARAB_DEMO');

/// Opens the store, then adds the fake patient if it is not there yet.
class DemoStoreOpener implements StoreOpener {
  DemoStoreOpener(this.inner, this.bundleJson);

  final StoreOpener inner;

  /// `assets/demo_patient.json`, made by `tool/demo_patient.py`.
  final String bundleJson;

  @override
  Future<FhirStore> open(String passphrase) async {
    final store = await inner.open(passphrase);
    await loadDemoPatient(store, bundleJson);
    return store;
  }

  @override
  Future<void> destroy() => inner.destroy();
}

/// Stores every record of [bundleJson] under its own id, once: when the
/// bundle's first record (the patient) is already stored, nothing is added.
Future<void> loadDemoPatient(FhirStore store, String bundleJson) async {
  final bundle = Bundle.fromJson(
    jsonDecode(bundleJson) as Map<String, dynamic>,
  );
  final records = [
    for (final e in bundle.entry ?? <BundleEntry>[]) e.resource!,
  ];
  final first = records.first;
  final stored = await store.read(
    resourceType: first.resourceType.toString(),
    id: first.id!.valueString!,
  );
  if (stored != null) return;
  for (final r in records) {
    await store.create(r);
  }
}
