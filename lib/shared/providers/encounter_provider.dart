import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The current encounter context (if one is active).
final Provider<Encounter?> currentEncounterProvider = Provider<Encounter?>(
  (ref) => null,
);
