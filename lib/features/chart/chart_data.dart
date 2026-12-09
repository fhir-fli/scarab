import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/shared/l10n_fhir.dart';
import 'package:scarab/shared/providers/store_provider.dart';

/// The records the chart frame and the Overview page show, read from the
/// store for one patient id. Each provider takes the store before its first
/// wait: a provider may be disposed while a search runs, and its ref is
/// then unusable.
final FutureProviderFamily<Patient, String> chartPatientProvider =
    FutureProvider.autoDispose.family<Patient, String>((ref, id) async {
      final r = await ref
          .watch(fhirStoreProvider)
          .read(resourceType: 'Patient', id: id);
      return r is Patient ? r : throw StateError('No patient $id');
    });

/// The "no known allergy" statements of US Core 3.1.0's allergy substance
/// value set (`ValueSet-us-core-allergy-substance.json`): a record that
/// there is no allergy, not an allergy.
const Set<String> noKnownAllergy = {
  '716186003',
  '409137002',
  '429625007',
  '428607008',
  '716184000',
};

/// The allergies for the banner: every one recorded except those inactive
/// or resolved (allergyintolerance-clinical) and those refuted or entered
/// in error. One with no status is shown: a safety warning is not hidden
/// for a missing field.
final FutureProviderFamily<List<AllergyIntolerance>, String> allergiesProvider =
    FutureProvider.autoDispose.family<List<AllergyIntolerance>, String>((
      ref,
      id,
    ) async {
      final store = ref.watch(fhirStoreProvider);
      return [
        for (final a in await _search<AllergyIntolerance>(
          store,
          'AllergyIntolerance',
          {
            'patient': ['Patient/$id'],
          },
        ))
          if (!_ruledOut(a.verificationStatus) &&
              !const {'inactive', 'resolved'}.contains(
                a.clinicalStatus?.coding?.firstOrNull?.code?.valueString,
              ))
            a,
      ];
    });

/// Whether [a] says the patient has no known allergy.
bool isNoKnownAllergy(AllergyIntolerance a) => (a.code?.coding ?? []).any(
  (c) => noKnownAllergy.contains(c.code?.valueString),
);

/// The Overview's problems. Acute: this stay's diagnoses (category
/// `encounter-diagnosis`). Chronic: every other active problem, and those
/// in remission, which stay in Chronic (the-tinkering visit-v35). Newest
/// onset first until clinicians can reorder them.
typedef Problems = ({List<Condition> acute, List<Condition> chronic});

final FutureProviderFamily<Problems, String> problemsProvider = FutureProvider
    .autoDispose
    .family<Problems, String>((ref, id) async {
      final store = ref.watch(fhirStoreProvider);
      // Searched for all, not `clinical-status=active`: recurrence and
      // relapse are active too (isActiveCondition).
      final all = [
        for (final c in await _search<Condition>(store, 'Condition', {
          'subject': ['Patient/$id'],
        }))
          if (!_ruledOut(c.verificationStatus) &&
              (isActiveCondition(c) || clinicalStatusCode(c) == 'remission'))
            c,
      ]..sort((a, b) => _onset(b).compareTo(_onset(a)));
      bool isAcute(Condition c) =>
          clinicalStatusCode(c) != 'remission' &&
          (c.category ?? []).any(
            (k) => (k.coding ?? []).any(
              (x) => x.code?.valueString == 'encounter-diagnosis',
            ),
          );
      return (
        acute: all.where(isAcute).toList(),
        chronic: all.where((c) => !isAcute(c)).toList(),
      );
    });

/// Refuted or entered in error: the codes shared by
/// condition-ver-status and allergyintolerance-verification.
bool _ruledOut(CodeableConcept? status) => (status?.coding ?? []).any(
  (c) => const {
    'refuted',
    'entered-in-error',
  }.contains(c.code?.valueString),
);

DateTime _onset(Condition c) =>
    c.onsetDateTime?.valueDateTime ??
    c.onsetPeriod?.start?.valueDateTime ??
    DateTime.utc(0);

/// The rows of the vitals table, top to bottom.
enum Vital { bp, hr, rr, spo2, temp, pain }

/// LOINC codes of each row: the R4B vital-signs profiles' codes
/// (`StructureDefinition-bp.json` etc.), and US Core 3.1.0's pulse oximetry
/// code beside the base oxygensat's.
const Map<String, Vital> _codes = {
  '85354-9': Vital.bp,
  '8867-4': Vital.hr,
  '9279-1': Vital.rr,
  '2708-6': Vital.spo2,
  '59408-5': Vital.spo2,
  '8310-5': Vital.temp,
  '72514-3': Vital.pain,
};

/// One vitals table: the times of the sets, oldest first, and each cell.
typedef VitalsTable = ({
  List<DateTime> times,
  Map<(Vital, DateTime), Observation> cells,
});

final FutureProviderFamily<VitalsTable, String> vitalsProvider = FutureProvider
    .autoDispose
    .family<VitalsTable, String>((ref, id) async {
      final store = ref.watch(fhirStoreProvider);
      final subject = ['Patient/$id'];
      final found = {
        for (final o in [
          ...await _search<Observation>(store, 'Observation', {
            'subject': subject,
            'category': ['vital-signs'],
          }),
          // A pain score is not a vital sign in FHIR's category, but it is
          // a row of the table.
          ...await _search<Observation>(store, 'Observation', {
            'subject': subject,
            'code': ['http://loinc.org|72514-3'],
          }),
        ])
          o.id?.valueString: o,
      }.values;
      final cells = <(Vital, DateTime), Observation>{};
      for (final o in found) {
        // Only values that stand (observation-status): not those
        // registered, cancelled or entered in error.
        if (!const {
          'preliminary',
          'final',
          'amended',
          'corrected',
        }.contains(o.status.valueString)) {
          continue;
        }
        final row = vitalOf(o);
        final at = o.effectiveDateTime?.valueDateTime;
        if (row != null && at != null) cells[(row, at)] = o;
      }
      final times = {for (final k in cells.keys) k.$2}.toList()..sort();
      return (times: times, cells: cells);
    });

Vital? vitalOf(Observation o) {
  for (final c in o.code.coding ?? <Coding>[]) {
    final v = _codes[c.code?.valueString];
    if (v != null) return v;
  }
  return null;
}

Future<List<T>> _search<T extends Resource>(
  FhirStore store,
  String type,
  Map<String, List<String>> parameters,
) async => (await store.search(
  resourceType: type,
  parameters: parameters,
)).whereType<T>().toList();
