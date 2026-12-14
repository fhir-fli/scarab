import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/security/session.dart';

/// The device's FHIR store, open only while someone is signed in.
///
/// Every provider that reads records watches this one, so when the session
/// locks they are all thrown away with it. Reading it while locked is a
/// wiring fault: no screen that shows records exists then. Tests override
/// it with a store in memory.
final fhirStoreProvider = Provider<FhirStore>((ref) {
  final session = ref.watch(sessionProvider);
  if (session is SessionUnlocked) return session.store;
  throw StateError('The store is closed: nobody is signed in');
});

/// The signed-in person's Practitioner id. Owns their patient lists.
final currentPractitionerIdProvider = Provider<String>((ref) {
  final session = ref.watch(sessionProvider);
  if (session is SessionUnlocked) return session.account.practitionerId;
  throw StateError('Nobody is signed in');
});

/// When a provider that failed is tried again: never after a refusal.
///
/// Riverpod tries a failed provider again, up to 10 times
/// (`ProviderContainer.defaultRetry`, riverpod 3.5.0). A refusal is the
/// same each time, and each try would write another refusal to the log,
/// so a refusal is final; anything else is tried again as before.
Duration? retryUnlessRefused(int retryCount, Object error) =>
    error is AccessRefused
    ? null
    : ProviderContainer.defaultRetry(retryCount, error);
