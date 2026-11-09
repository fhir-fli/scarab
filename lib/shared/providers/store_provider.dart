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
