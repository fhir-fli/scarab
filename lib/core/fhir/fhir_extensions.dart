import 'package:fhir_r4/fhir_r4.dart';

/// Convenience extensions on FHIR resources used throughout the app.
extension PatientDisplay on Patient {
  /// Returns the best available display name.
  String get displayName {
    final official =
        name?.where((n) => n.use == NameUse.official).firstOrNull;
    final hn = official ?? name?.firstOrNull;
    if (hn == null) return 'Unknown';
    final parts = <String>[
      ...?hn.prefix?.map((p) => p.valueString ?? ''),
      ...?hn.given?.map((g) => g.valueString ?? ''),
      if (hn.family?.valueString != null) hn.family!.valueString!,
      ...?hn.suffix?.map((s) => s.valueString ?? ''),
    ];
    if (parts.isEmpty) return hn.text?.valueString ?? 'Unknown';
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

  /// Returns gender display string.
  String get genderDisplay {
    return switch (gender?.valueString) {
      'male' => 'Male',
      'female' => 'Female',
      'other' => 'Other',
      'unknown' => 'Unknown',
      _ => '',
    };
  }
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
