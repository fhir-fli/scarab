import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scarab/core/fhir/fhir_store.dart';

/// The device's FHIR store.
///
/// Opened once before the app starts (`main.dart`, `openDeviceStore`) and
/// given to the app by overriding this provider; tests override it with a
/// store in memory. Reading it without an override is a wiring fault.
final fhirStoreProvider = Provider<FhirStore>(
  (ref) => throw StateError('fhirStoreProvider was not overridden'),
);
