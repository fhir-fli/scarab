import 'package:fhir_r4/fhir_r4.dart';
import 'package:fhir_r4_at_rest/fhir_r4_at_rest.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/core/fhir/patient_list_service.dart';
import 'package:scarab/core/services/recent_patients_service.dart';
import 'package:scarab/shared/providers/auth_provider.dart';

// --- Services ---

final patientListServiceProvider = Provider<PatientListService>((ref) {
  return PatientListService(client: ref.watch(fhirClientProvider));
});

final recentPatientsServiceProvider = Provider<RecentPatientsService>((ref) {
  return RecentPatientsService();
});

// --- Patient Lists ---

/// All patient lists for the current user.
final patientListsProvider = FutureProvider<List<FhirList>>((ref) async {
  final service = ref.watch(patientListServiceProvider);
  // TODO(grey): use actual practitioner ID from auth
  return service.fetchLists(practitionerId: 'current');
});

/// Index of the currently selected list in the sidebar.
final selectedListIndexProvider =
    NotifierProvider<SelectedListIndexNotifier, int>(
      SelectedListIndexNotifier.new,
    );

class SelectedListIndexNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void update(int index) => state = index;
}

// --- Recent Patients ---

/// Recent patients, most recent first.
final recentPatientsProvider = Provider<List<RecentPatientEntry>>((ref) {
  return ref.watch(recentPatientsServiceProvider).getRecent();
});

// --- Patient Resolution ---

/// Fetches and caches a Patient by ID. Used to resolve references in lists
/// and recent patients.
final patientByIdProvider = FutureProvider.family<Patient, String>((
  ref,
  patientId,
) async {
  final client = ref.watch(fhirClientProvider);
  final resource = await client.read(resourceType: 'Patient', id: patientId);
  return resource as Patient;
});

// --- Navigation ---

/// Optional navigation log for testing. In production, navigation uses
/// AutoRoute directly. In tests, this captures navigation calls.
final navigationLogProvider = Provider<NavigationLog?>((ref) => null);

// --- Search ---

/// Current search query text.
final patientSearchQueryProvider =
    NotifierProvider<PatientSearchQueryNotifier, String>(
      PatientSearchQueryNotifier.new,
    );

class PatientSearchQueryNotifier extends Notifier<String> {
  @override
  String build() => '';

  void update(String query) => state = query;
}

/// Search results based on the current query.
/// Only searches when query has 2+ characters.
final patientSearchResultsProvider = FutureProvider<List<Patient>>((ref) async {
  final query = ref.watch(patientSearchQueryProvider);
  if (query.length < 2) return [];

  final client = ref.watch(fhirClientProvider);
  final params = RestfulParameters()
    ..add('name', query)
    ..add('_count', '50');

  final bundle = await client.search(
    resourceType: 'Patient',
    parameters: params,
  );

  return bundle.resources<Patient>();
});

/// Captures navigation calls for testing. Not used in production.
class NavigationLog {
  final List<String> pushedPatientIds = [];
}
