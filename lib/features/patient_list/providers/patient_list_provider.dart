import 'package:fhir_r4/fhir_r4.dart';
import 'package:fhir_r4_at_rest/fhir_r4_at_rest.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/shared/providers/auth_provider.dart';

/// The current search query for the patient list.
/// Stored as a Notifier so it can be updated from the UI.
final patientSearchQueryProvider =
    NotifierProvider<PatientSearchQuery, String>(PatientSearchQuery.new);

class PatientSearchQuery extends Notifier<String> {
  @override
  String build() => '';

  // ignore: use_setters_to_change_properties
  void update(String query) => state = query;
}

/// Fetches patients from fhirant, optionally filtered by search query.
final FutureProvider<List<Patient>> patientListProvider =
    FutureProvider<List<Patient>>((ref) async {
  final client = ref.watch(fhirClientProvider);
  final query = ref.watch(patientSearchQueryProvider);

  SearchResource? search;
  if (query.isNotEmpty) {
    search = SearchPatient().name(FhirString(query));
  }

  final bundle = await client.search(
    resourceType: 'Patient',
    search: search,
    parameters: RestfulParameters().addCount(50),
  );

  return bundle.resources<Patient>();
});
