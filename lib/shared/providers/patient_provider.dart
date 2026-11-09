import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scarab/shared/providers/store_provider.dart';

/// The currently selected patient, set when navigating into a patient chart.
final currentPatientProvider =
    AsyncNotifierProvider<CurrentPatientNotifier, Patient?>(
      CurrentPatientNotifier.new,
    );

class CurrentPatientNotifier extends AsyncNotifier<Patient?> {
  @override
  Future<Patient?> build() async => null;

  /// Load a patient by ID from the device's store.
  Future<void> select(String patientId) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final resource = await ref
          .read(fhirStoreProvider)
          .read(resourceType: 'Patient', id: patientId);
      if (resource is! Patient) {
        throw StateError('No patient with id $patientId');
      }
      return resource;
    });
  }

  void clear() {
    state = const AsyncData(null);
  }
}
