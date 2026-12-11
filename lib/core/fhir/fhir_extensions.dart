import 'package:fhir_r4/fhir_r4.dart';

/// Whether [at] (now when left out) falls in [p]; no period is always.
/// An end written without a time includes the whole day, month or year
/// written (R4 Period.end: "2012-02-03T10:00:00 is in a period that has
/// an end value of 2012-02-03", verbatim, R4B
/// StructureDefinition-Period.json, read 2026-12-10).
bool inPeriod(Period? p, [DateTime? at]) {
  final now = at ?? DateTime.now();
  if (p?.start?.valueDateTime case final s? when s.isAfter(now)) {
    return false;
  }
  final end = p?.end;
  final e = end?.valueDateTime;
  if (e == null) return true;
  // The first moment after the end: the next year, month or day for a
  // partial date; for a time, the end itself is still in.
  final after = switch (end!.valueString?.length ?? 0) {
    4 => DateTime(e.year + 1),
    7 => DateTime(e.year, e.month + 1),
    10 => DateTime(e.year, e.month, e.day + 1),
    _ => null,
  };
  return after == null ? !now.isAfter(e) : now.isBefore(after);
}

/// Convenience extensions on FHIR resources used throughout the app.
extension PatientDisplay on Patient {
  /// The names in use now: not a former one (use old or maiden, a child
  /// of old in CodeSystem name-use), and within its period.
  Iterable<HumanName> get currentNames => (name ?? []).where(
    (n) =>
        n.use != NameUse.old && n.use != NameUse.maiden && inPeriod(n.period),
  );

  /// The patient's name: the official one in use, else the first in use;
  /// with none in use, the first recorded, rather than none.
  HumanName? get mainName =>
      currentNames.where((n) => n.use == NameUse.official).firstOrNull ??
      currentNames.firstOrNull ??
      name?.firstOrNull;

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
