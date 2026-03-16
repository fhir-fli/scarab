import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scarab/shared/providers/auth_provider.dart';

/// The currently selected patient, set when navigating into a patient chart.
final currentPatientProvider =
    AsyncNotifierProvider<CurrentPatientNotifier, Patient?>(
      CurrentPatientNotifier.new,
    );

class CurrentPatientNotifier extends AsyncNotifier<Patient?> {
  @override
  Future<Patient?> build() async => null;

  /// Load a patient by ID from the server.
  Future<void> select(String patientId) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final client = ref.read(fhirClientProvider);
      final resource = await client.read(
        resourceType: 'Patient',
        id: patientId,
      );
      return resource as Patient;
    });
  }

  void clear() {
    state = const AsyncData(null);
  }
}
