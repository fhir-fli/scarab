import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter/foundation.dart' show compute, visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/fhir/patient_facts.dart';
import 'package:scarab/core/fhir/patient_list_service.dart';
import 'package:scarab/core/fhir/store_watch.dart';
import 'package:scarab/core/security/access.dart';
import 'package:scarab/core/security/chart_audit.dart';
import 'package:scarab/core/security/roles.dart';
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
final StoreWatchProvider<List<FhirList>> patientListsProvider =
    watchStore<List<FhirList>>((reading) async {
      final service = reading.get(patientListServiceProvider);
      return service.fetchLists(
        practitionerId: reading.get(currentPractitionerIdProvider),
      );
    });

// --- Recent Patients ---

/// Recent patients, most recent first.
final recentPatientsProvider = Provider<List<RecentPatientEntry>>((ref) {
  return ref.watch(recentPatientsServiceProvider).getRecent();
});

// --- Patient Resolution ---

/// A Patient by ID, following the store. Used to resolve references in
/// lists and recent patients.
final StoreWatchFamily<Patient, String> patientByIdProvider =
    watchStoreFamily<Patient, String>((reading, patientId) async {
      final store = reading.store;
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

  /// A search that ran is logged as it is typed: a newer keystroke may
  /// replace it at once, and it was still searched for.
  void update(String query) {
    // A search the person's roles refuse is logged by the store as
    // refused instead (ACCESS-ROLES step 2).
    if (query.trim() != state.trim() &&
        ref.read(fhirStoreProvider).allows(Interaction.search, 'Patient')) {
      logPatientSearch(ref.read(chartLogProvider), query);
    }
    state = query;
  }
}

/// Everyone on this phone, with what the Patients screen shows and
/// searches (patients-v15: "everyone listed at once", narrowing as you
/// type), in name order. Read once and searched in memory, so a search
/// matches a caregiver or a sound-alike name, which the store's name search
/// cannot. Read as stored text and made into the list on another isolate
/// ([buildPatientList]): the main thread only waits.
final StoreWatchProvider<List<PatientFacts>> allPatientsProvider =
    watchStore<List<PatientFacts>>((reading) async {
      _listsBeingMade++;
      try {
        return await _makeList(reading.store);
      } finally {
        _listsBeingMade--;
      }
    });

Future<List<PatientFacts>> _makeList(FhirStore store) async {
  final patients = await store.searchText('Patient');
  // Caregivers only for a person whose roles may read them; for anyone
  // else the caregiver is not shown or searched, rather than the screen
  // being refused. Every role that may search patients may read
  // caregivers today (registration since Grey 2026-12-14).
  final carers = store.allows(Interaction.search, 'RelatedPerson')
      ? await store.searchText('RelatedPerson')
      : const <String>[];
  final list = await patientListBuilder((patients: patients, carers: carers));
  noteFoundLines('Patient', list.patientLines);
  noteFoundLines('RelatedPerson', list.carerLines);
  return list.facts;
}

/// How [allPatientsProvider] has [buildPatientList] run: on another
/// isolate, so the main thread only waits.
///
/// Widget tests run it in place (test/widget/flutter_test_config.dart).
/// Their clock is fake, and an isolate's reply, arriving in real time
/// while nothing moved the fake clock on, left them hung (2026-12-25).
/// The isolate itself is tested by plain tests (store_watch_test,
/// patient_list_providers_test) and on a device
/// (integration_test/patient_list_scale_test.dart).
@visibleForTesting
Future<PatientList> Function(PatientListText) patientListBuilder =
    _onAnotherIsolate;

Future<PatientList> _onAnotherIsolate(PatientListText text) =>
    compute(buildPatientList, text, debugLabel: 'patient list');

/// How many patient lists are being made now. A test waits for none: the
/// list is made on another isolate, in real time, and while the store is
/// read again for a change the screen keeps showing the last list, so the
/// provider does not say it is loading.
@visibleForTesting
int get patientListsBeingMade => _listsBeingMade;
int _listsBeingMade = 0;

/// The patients matching the search box, in name order; everyone when it
/// is empty.
final patientHitsProvider = FutureProvider<List<SearchHit>>((ref) async {
  final query = ref.watch(patientSearchQueryProvider);
  final all = await ref.watch(allPatientsProvider.future);
  return searchPatients(all, query, ref.read(clockProvider)());
});

/// Logs a search by what was searched for (ACCESS-ROLES.md, "Searches
/// too"; E2147 §3.1.18.1), as `Patient?_content=…`: R4 `_content`
/// "Search on the entire content of the resource" (search.html 3.1.1.4.1),
/// the nearest standard parameter to one box that matches names, places,
/// numbers and phones. Everyone listed with no search is a list of names,
/// which is not logged.
void logPatientSearch(ChartLog log, String query) {
  final q = query.trim();
  if (q.isEmpty) return;
  log.searched('Patient', {
    '_content': [q],
  });
}

/// Captures navigation calls for testing. Not used in production.
class NavigationLog {
  final List<String> pushedPatientIds = [];
}

/// Whether the person signed in opens charts: clinicians (ACCESS-ROLES
/// "Roles": registration finds and lists patients, "not their care"; being
/// able to add people "does not open charts"). For them a patient on a list
/// opens the chart; for others it opens in place (patients-v15).
final opensChartsProvider = Provider<bool>((ref) {
  final s = ref.watch(sessionProvider);
  return s is SessionUnlocked && s.account.roles.contains(ScarabRole.clinician);
});

/// The name of the person signed in, for the account button.
final signedInNameProvider = Provider<String?>((ref) {
  final s = ref.watch(sessionProvider);
  return s is SessionUnlocked ? s.account.name : null;
});
