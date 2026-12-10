import 'package:fhir_r4/fhir_r4.dart';

/// Convenience extensions on FHIR resources used throughout the app.
extension PatientDisplay on Patient {
  /// The names in use now: not a former one (use old, or its period
  /// over).
  Iterable<HumanName> get currentNames => (name ?? []).where(
    (n) =>
        n.use != NameUse.old &&
        !(n.period?.end?.valueDateTime?.isBefore(DateTime.now()) ?? false),
  );

  /// The patient's name: the official one in use, else the first in use.
  HumanName? get mainName =>
      currentNames.where((n) => n.use == NameUse.official).firstOrNull ??
      currentNames.firstOrNull;

  /// The best available name, or null when none is recorded; the screen
  /// says "unknown" in the reader's language.
  String? get displayName {
    final hn = mainName;
    if (hn == null) return null;
    final parts = <String>[
      ...?hn.prefix?.map((p) => p.valueString ?? ''),
      ...?hn.given?.map((g) => g.valueString ?? ''),
      if (hn.family?.valueString != null) hn.family!.valueString!,
      ...?hn.suffix?.map((s) => s.valueString ?? ''),
    ];
    if (parts.isEmpty) return hn.text?.valueString;
    return parts.where((p) => p.isNotEmpty).join(' ');
  }

  /// Returns the MRN (first identifier with type MR) or null.
  String? get mrn {
    return identifier
        ?.where(
          (id) =>
              id.type?.coding?.any(
                (c) => c.code?.valueString == 'MR',
              ) ??
              false,
        )
        .firstOrNull
        ?.value
        ?.valueString;
  }

  /// Returns formatted birth date string or null.
  String? get birthDateDisplay => birthDate?.valueString;
}

extension CodeableConceptDisplay on CodeableConcept {
  /// Returns the best human-readable display for a CodeableConcept.
  String get display {
    if (text?.valueString != null) return text!.valueString!;
    final coding = this.coding?.firstOrNull;
    if (coding?.display?.valueString != null) {
      return coding!.display!.valueString!;
    }
    if (coding?.code?.valueString != null) {
      return coding!.code!.valueString!;
    }
    return '';
  }
}

extension BundleEntries on Bundle {
  /// Extract typed resources from a search Bundle.
  List<T> resources<T extends Resource>() {
    return entry
            ?.map((e) => e.resource)
            .whereType<T>()
            .toList(growable: false) ??
        const [];
  }
}
