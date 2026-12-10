import 'package:fhir_r4/fhir_r4.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/l10n/l10n.dart';

/// Medicine orders in words, shared by Medicines and Orders.

/// A dosage's amount: its dose, a quantity or a range; null when none.
String? medicineDose(Dosage d) => switch (d.doseAndRate?.firstOrNull?.doseX) {
  final Quantity q => quantityText(q),
  final Range r => rangeText(r),
  _ => null,
};

/// A quantity as written: its value and unit.
String quantityText(Quantity? q) => [
  q?.value?.valueString,
  q?.unit?.valueString ?? q?.code?.valueString,
].nonNulls.join(' ');

String rangeText(Range r) {
  final unit = r.low?.unit ?? r.high?.unit ?? r.low?.code ?? r.high?.code;
  return [
    '${r.low?.value?.valueString ?? ''}–${r.high?.value?.valueString ?? ''}',
    ?unit?.valueString,
  ].join(' ');
}

/// How often, in words: the timing's own words (its code's text), else
/// its repeat rule, else its code ("every 8 hours", "3 times a day");
/// with "when required" for a medicine given as needed (Dosage.asNeeded,
/// either form).
String? medicineOften(AppLocalizations l, Dosage d) {
  final asNeeded =
      (d.asNeededBoolean?.valueBoolean ?? false) ||
      d.asNeededCodeableConcept != null;
  final code = d.timing?.code;
  final words =
      code?.text?.valueString ??
      _repeat(l, d.timing?.repeat) ??
      (code == null || code.display.isEmpty ? null : code.display);
  if (words == null || words.isEmpty) {
    return asNeeded ? l.medWhenRequired : null;
  }
  return asNeeded ? l.medAsNeeded(words) : words;
}

/// A Timing.repeat as words, for the forms orders take: once every
/// period, or several times a period of one.
String? _repeat(AppLocalizations l, TimingRepeat? r) {
  final times = int.tryParse(r?.frequency?.valueString ?? '1') ?? 1;
  final period = r?.period?.valueNum;
  final unit = r?.periodUnit?.valueString;
  if (period == null || unit == null) return null;
  final n = period.toInt();
  if (n != period) return null;
  if (times == 1) return l.medEvery(n, unit);
  return n == 1 ? l.medTimesPer(times, unit) : null;
}
