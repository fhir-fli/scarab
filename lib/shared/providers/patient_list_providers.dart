import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scarab/core/fhir/patient_list_service.dart';
import 'package:scarab/core/security/access.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/services/recent_patients_service.dart';
import 'package:scarab/shared/providers/store_provider.dart';

// --- Services ---

final patientListServiceProvider = Provider<PatientListService>((ref) {
  return PatientListService(store: ref.watch(fhirStoreProvider));
});

final recentPatientsServiceProvider = Provider<RecentPatientsService>((ref) {
  return RecentPatientsService();
});

// --- Patient Lists ---

/// All patient lists for the current user.
final patientListsProvider = FutureProvider<List<FhirList>>((ref) async {
  final service = ref.watch(patientListServiceProvider);
  return service.fetchLists(
    practitionerId: ref.watch(currentPractitionerIdProvider),
  );
});

/// Index of the currently selected list in the sidebar.
final selectedListIndexProvider =
    NotifierProvider<SelectedListIndexNotifier, int>(
      SelectedListIndexNotifier.new,
    );

class SelectedListIndexNotifier extends Notifier<int> {
  @override
  int build() => 0;

  // Riverpod 3.x makes the state setter @protected, so mutation is exposed
  // as a named method. Documented in CLAUDE.md as this project's shape; a
  // setter here would read as assignment to the notifier itself.
  // ignore: use_setters_to_change_properties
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
// The inferred type is FutureProviderFamily, which riverpod does not export:
// naming it would mean importing from its lib/src, which is worse than the
// missing annotation.
// ignore: specify_nonobvious_property_types
final patientByIdProvider = FutureProvider.family<Patient, String>((
  ref,
  patientId,
) async {
  final store = ref.watch(fhirStoreProvider);
  final resource = await store.read(resourceType: 'Patient', id: patientId);
  if (resource is! Patient) {
    throw StateError('No patient with id $patientId');
  }
  return resource;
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
  /// Empty again whenever the person signed in changes or the app locks,
  /// so one person's search is never shown to, or run as, the next.
  @override
  String build() {
    ref.watch(
      sessionProvider.select(
        (s) => s is SessionUnlocked ? s.account.id : null,
      ),
    );
    return '';
  }

  // ignore: use_setters_to_change_properties
  void update(String query) => state = query;
}

/// Search results based on the current query.
/// Only searches when query has 2+ characters. Each search that runs is
/// logged by what was searched for (ACCESS-ROLES.md, "Searches too").
final patientSearchResultsProvider = FutureProvider<List<Patient>>((ref) async {
  final query = ref.watch(patientSearchQueryProvider);
  if (query.length < 2) return [];

  final parameters = {
    'name': [query],
  };
  final store = ref.watch(fhirStoreProvider);
  // Logged as it is sent: a newer keystroke can replace this search
  // before it returns, and it was still searched for. A search the
  // person's roles refuse is logged by the store as refused instead.
  if (store.allows(Interaction.search, 'Patient')) {
    ref.read(chartLogProvider).searched('Patient', parameters);
  }
  final found = await store.search(
    resourceType: 'Patient',
    parameters: parameters,
    count: 50,
  );
  return found.whereType<Patient>().toList();
});

/// Captures navigation calls for testing. Not used in production.
class NavigationLog {
  final List<String> pushedPatientIds = [];
}
