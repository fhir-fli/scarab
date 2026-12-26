import 'dart:async';

import 'package:scarab/core/fhir/patient_facts.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';

/// Every widget test makes the Patients screen's list in place, not on
/// another isolate: a widget test's clock is fake, and an isolate's reply,
/// arriving in real time while nothing moved the fake clock on, left the
/// test hung (2026-12-25). What is made is the same ([buildPatientList]);
/// plain tests and the device test run it on another isolate.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  patientListBuilder = (text) async => buildPatientList(text);
  await testMain();
}
