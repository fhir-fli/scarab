import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/shared/providers/store_provider.dart';

/// The groups of the Studies page (the-tinkering visit-v33, visit-v44), in
/// its order. A report of no known group is under [other]: never left out.
enum StudyKind { labs, micro, path, imaging, tracings, other }

/// The Studies page's records. Stored as bumblebee results.fsh, after US
/// Core 8.0.0, IPS 1.1.0 and the Epic and Oracle Health R4 interfaces: a
/// lab result is an Observation of category laboratory; a lab panel a
/// DiagnosticReport (v2-0074 LAB) pointing at them; an imaging, tracing or
/// pathology report a DiagnosticReport with the report in presentedForm.
///
/// Every result of the patient is here, not only this stay's: a result
/// from an earlier stay (last month's creatinine) is the baseline a
/// clinician reads today's against, and each column says its year.
typedef Studies = ({
  /// Lab results whose value stands, for the lab table.
  List<Observation> labs,

  /// The lab results in the table, by "Observation/id".
  Set<String> tabled,

  /// Reports read in a row of their own, with their group.
  List<({DiagnosticReport report, StudyKind kind})> reports,

  /// Results that reports point at, by "Observation/id": who or what read
  /// a finding.
  Map<String, Observation> findings,

  /// Tests ordered and not yet answered by a final report.
  List<ServiceOrder> pending,
});

final FutureProviderFamily<Studies, String> studiesProvider = FutureProvider
    .autoDispose
    .family<Studies, String>((ref, id) async {
      final store = ref.watch(fhirStoreProvider);
      final orders = ref.watch(ordersProvider(id).future);
      final subject = ['Patient/$id'];
      final observations = await _search<Observation>(store, 'Observation', {
        'subject': subject,
      });
      final reports = [
        for (final r in await _search<DiagnosticReport>(
          store,
          'DiagnosticReport',
          {'subject': subject},
        ))
          if (reportShown(r)) r,
      ];
      final byKey = {
        for (final o in observations) 'Observation/${o.id?.valueString}': o,
      };
      // A result of a microbiology or pathology report (a culture, its
      // isolates) is read in that report's row, not the lab table: the
      // page must not say "No results" under Microbiology while a culture
      // sits among the labs.
      final elsewhere = {
        for (final r in reports)
          if (const {StudyKind.micro, StudyKind.path}.contains(studyKind(r)))
            for (final x in r.result ?? <Reference>[])
              ?refKey(x.reference?.valueString),
      };
      final labs = [
        for (final o in observations)
          if (isLabResult(o) &&
              labStands(o) &&
              !elsewhere.contains('Observation/${o.id?.valueString}'))
            o,
      ];
      // A lab report whose results are all in the table, with no words of
      // its own, is read there. One with a conclusion or a document (a
      // film comment, a report sent only as a PDF), or with a result not
      // in the table, has its row too.
      final inTable = {
        for (final o in labs) 'Observation/${o.id?.valueString}',
      };
      final rows = <({DiagnosticReport report, StudyKind kind})>[];
      for (final r in reports) {
        final kind = studyKind(r);
        final results = [
          for (final x in r.result ?? <Reference>[])
            ?refKey(x.reference?.valueString),
        ];
        final words =
            (r.conclusion?.valueString?.isNotEmpty ?? false) ||
            (r.presentedForm ?? []).isNotEmpty;
        if (kind == StudyKind.labs &&
            !words &&
            results.isNotEmpty &&
            results.every(inTable.contains)) {
          continue;
        }
        rows.add((report: r, kind: kind));
      }
      // An order is answered once a report based on it is final (or
      // changed after it was), or a final result is (a lab sent without a
      // report); a preliminary one, a machine's ECG read, leaves it
      // pending. A result that names no order cannot answer one.
      const done = {'final', 'amended', 'corrected', 'appended'};
      final answered = {
        for (final r in reports)
          if (done.contains(r.status.valueString))
            for (final b in r.basedOn ?? <Reference>[])
              ?refKey(b.reference?.valueString),
        for (final o in observations)
          if (done.contains(o.status.valueString))
            for (final b in o.basedOn ?? <Reference>[])
              ?refKey(b.reference?.valueString),
      };
      final pending = [
        for (final o in (await orders).services)
          if (o.group == OrderGroup.tests &&
              o.request.status.valueString == 'active' &&
              !answered.contains('ServiceRequest/${o.request.id?.valueString}'))
            o,
      ];
      return (
        labs: labs,
        tabled: inTable,
        reports: rows,
        findings: byKey,
        pending: pending,
      );
    });

Future<List<T>> _search<T extends Resource>(
  FhirStore store,
  String type,
  Map<String, List<String>> parameters,
) async => (await store.search(
  resourceType: type,
  parameters: parameters,
)).whereType<T>().toList();

const _observationCategory =
    'http://terminology.hl7.org/CodeSystem/observation-category';
const _v20074 = 'http://terminology.hl7.org/CodeSystem/v2-0074';
const _loinc = 'http://loinc.org';

/// A lab result: category laboratory (observation-category; US Core
/// us-core-observation-lab, IPS Observation-results-laboratory).
bool isLabResult(Observation o) => (o.category ?? []).any(
  (c) => (c.coding ?? []).any(
    (x) =>
        x.system?.valueString == _observationCategory &&
        x.code?.valueString == 'laboratory',
  ),
);

/// A lab value that stands (observation-status): preliminary, final,
/// changed since, or of a status its source did not know; not registered,
/// cancelled or entered in error. Any but final says its status.
bool labStands(Observation o) => const {
  'preliminary',
  'final',
  'amended',
  'corrected',
  'unknown',
}.contains(o.status.valueString);

/// A report to show (diagnostic-report-status): every status but
/// cancelled and entered in error. One registered or partial says so.
bool reportShown(DiagnosticReport r) =>
    !const {'cancelled', 'entered-in-error'}.contains(r.status.valueString);

/// The group of a report by its category: US Core 8.0.0's LOINC report
/// categories (LP29684-5 Radiology, LP29708-2 Cardiology, LP7839-6
/// Pathology), or HL7 v2 table 0074 (CodeSystem-v2-0074.json 4.0.1, read
/// 2026-12-12). A tracing is an ECG (EC) or another electrical recording
/// (EN: EEG, EMG); cardiology reports are tracings here. Any other is
/// [StudyKind.other], shown under its own heading.
StudyKind studyKind(DiagnosticReport r) {
  final kinds = <StudyKind>{};
  for (final c in r.category ?? <CodeableConcept>[]) {
    for (final x in c.coding ?? <Coding>[]) {
      final code = x.code?.valueString;
      final kind = switch (x.system?.valueString) {
        _loinc => switch (code) {
          'LP29684-5' => StudyKind.imaging,
          'LP29708-2' => StudyKind.tracings,
          'LP7839-6' => StudyKind.path,
          _ => null,
        },
        _v20074 => switch (code) {
          'IMG' ||
          'RAD' ||
          'RX' ||
          'CT' ||
          'NMR' ||
          'NMS' ||
          'RUS' ||
          'VUS' ||
          'OUS' ||
          'CUS' ||
          'XRC' => StudyKind.imaging,
          'EC' || 'EN' => StudyKind.tracings,
          'PAT' || 'SP' || 'CP' => StudyKind.path,
          'MB' || 'MCB' || 'MYC' || 'PAR' || 'VR' => StudyKind.micro,
          'LAB' ||
          'CH' ||
          'HM' ||
          'BG' ||
          'BLB' ||
          'IMM' ||
          'SR' ||
          'TX' ||
          'URN' ||
          'OSL' ||
          'CG' ||
          'GE' => StudyKind.labs,
          _ => null,
        },
        _ => null,
      };
      if (kind != null) kinds.add(kind);
    }
  }
  // Microbiology is also lab: the narrower group wins.
  for (final k in [
    StudyKind.micro,
    StudyKind.path,
    StudyKind.imaging,
    StudyKind.tracings,
    StudyKind.labs,
  ]) {
    if (kinds.contains(k)) return k;
  }
  return StudyKind.other;
}
