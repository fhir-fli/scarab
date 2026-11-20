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

  /// A Condition's clinical status, or null when none is recorded.
  String? conditionStatusOf(Condition c) {
    final code = clinicalStatusCode(c);
    return code == null ? null : conditionStatus(code);
  }

  /// A MedicationRequest's status. ICU select keys take no hyphen, so
  /// `on-hold` is passed as `on_hold`.
  String medicationStatusOf(MedicationRequest m) {
    final code = m.status.valueString;
    return code == null ? '' : medicationStatus(code.replaceAll('-', '_'));
  }

  /// An AllergyIntolerance's criticality, or null when none is recorded.
  String? criticalityOf(AllergyIntolerance a) {
    final code = a.criticality?.valueString;
    return code == null ? null : allergyCriticality(code.replaceAll('-', '_'));
  }

  /// A medication's name, or "medication" when none is recorded.
  String medicationName(MedicationRequest m) {
    final medX = m.medicationX;
    if (medX is CodeableConcept && medX.display.isNotEmpty) {
      return medX.display;
    }
    if (medX is Reference) {
      return medX.display?.valueString ?? medication;
    }
    return medication;
  }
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
