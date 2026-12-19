import 'package:scarab/core/security/chart_audit.dart';

/// A stand-in for the session's log, for tests of a screen with no one
/// signed in: it keeps what it was told, in order.
class RecordingChartLog implements ChartLog {
  /// `shown <patient id> <page>`, `closed`, `searched <query>`,
  /// `sync <patient ids>`.
  final List<String> calls = [];

  /// The patients named on each page shown.
  final List<ChartPatient> patients = [];

  @override
  void pageShown(ChartPatient patient, String page) {
    patients.add(patient);
    calls.add('shown ${patient.id} $page');
  }

  @override
  void chartClosed(String patientId) => calls.add('closed $patientId');

  @override
  void searched(String resourceType, Map<String, List<String>> parameters) =>
      calls.add('searched ${ChartAudit.queryText(resourceType, parameters)}');

  @override
  void syncShown(List<ChartPatient> patients) =>
      calls.add('sync ${[for (final p in patients) p.id].join(',')}');
}
