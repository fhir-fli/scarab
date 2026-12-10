import 'package:fhir_r4/fhir_r4.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/l10n/l10n.dart';

/// Record values shown in the reader's language.
extension L10nFhir on AppLocalizations {
  /// The patient's name, or "unknown" when none is recorded.
  String patientName(Patient p) => p.displayName ?? unknownName;

  /// The patient's administrative gender, or null when none is recorded.
  String? genderOf(Patient p) {
    final code = p.gender?.valueString;
    return code == null ? null : gender(code);
  }
}

const _genderIdentity =
    'http://hl7.org/fhir/StructureDefinition/individual-genderIdentity';
const _usCoreGenderIdentity =
    'http://hl7.org/fhir/us/core/StructureDefinition/us-core-genderIdentity';

/// The gender identity the patient gave, as written, or null when none is
/// recorded: the core extension (its value in a `value` part) or US
/// Core's (its value on the extension, as US Core 6.1.0's
/// Patient-example.json writes it).
String? genderIdentity(Patient p) {
  String? words(DataType? v) => v is CodeableConcept
      ? v.text?.valueString ?? v.coding?.firstOrNull?.display?.valueString
      : null;
  for (final e in p.extension_ ?? <FhirExtension>[]) {
    if (e.url.valueString == _usCoreGenderIdentity) {
      if (words(e.valueX) case final w?) return w;
    }
    if (e.url.valueString != _genderIdentity) continue;
    final parts = e.extension_ ?? <FhirExtension>[];
    // One whose period is over is not their gender identity now.
    final when = parts
        .where((x) => x.url.valueString == 'period')
        .map((x) => x.valueX)
        .whereType<Period>()
        .firstOrNull;
    if (!inPeriod(when)) continue;
    for (final part in parts) {
      if (part.url.valueString == 'value') {
        if (words(part.valueX) case final w?) return w;
      }
    }
  }
  return null;
}

/// The Condition clinical-status code, or null when none is recorded.
String? clinicalStatusCode(Condition c) =>
    c.clinicalStatus?.coding?.firstOrNull?.code?.valueString;

/// Whether [c] is active. In CodeSystem condition-clinical (R4B core,
/// `CodeSystem-condition-clinical.json`, read 2026-11-20) `recurrence` and
/// `relapse` are children of `active`; a Condition with no clinical status
/// is shown with the active ones.
bool isActiveCondition(Condition c) => switch (clinicalStatusCode(c)) {
  null || 'active' || 'recurrence' || 'relapse' => true,
  _ => false,
};
