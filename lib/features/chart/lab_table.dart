import 'package:fhir_r4/fhir_r4.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';

/// The groups of the lab table, in the one fixed order every clinician
/// sees (the-tinkering PRINCIPLES P19: panels as taught, intact, each test
/// once; visit-v44 builds BMP, Mg / Phos, CBC, Inflammatory and the venous
/// blood gas). A test of no known group is under [other], at the end, by
/// name: never left out.
enum LabGroup { bmp, mgPhos, cbc, inflammatory, venousGas, other }

/// The tests the table knows, by LOINC code, in row order: their group,
/// and whether they sit behind their panel's button (P14: the red cell
/// indices). Codes and their meanings checked on tx.fhir.org 2026-12-12.
const Map<String, (LabGroup, bool)> labTests = {
  '2951-2': (LabGroup.bmp, false), // Sodium, serum or plasma
  '2823-3': (LabGroup.bmp, false), // Potassium, serum or plasma
  '2075-0': (LabGroup.bmp, false), // Chloride, serum or plasma
  '2028-9': (LabGroup.bmp, false), // Carbon dioxide, total, serum or plasma
  '3094-0': (LabGroup.bmp, false), // Urea nitrogen, serum or plasma
  '2160-0': (LabGroup.bmp, false), // Creatinine, serum or plasma
  '2345-7': (LabGroup.bmp, false), // Glucose, serum or plasma
  '17861-6': (LabGroup.bmp, false), // Calcium, serum or plasma
  '19123-9': (LabGroup.mgPhos, false), // Magnesium, serum or plasma
  '2777-1': (LabGroup.mgPhos, false), // Phosphate, serum or plasma
  '6690-2': (LabGroup.cbc, false), // Leukocytes, blood
  '718-7': (LabGroup.cbc, false), // Hemoglobin, blood
  '4544-3': (LabGroup.cbc, false), // Hematocrit, blood
  '777-3': (LabGroup.cbc, false), // Platelets, blood
  '787-2': (LabGroup.cbc, true), // MCV
  '785-6': (LabGroup.cbc, true), // MCH
  '786-4': (LabGroup.cbc, true), // MCHC
  '788-0': (LabGroup.cbc, true), // Erythrocyte distribution width (RDW)
  '2524-7': (LabGroup.inflammatory, false), // Lactate, serum or plasma
  '32693-4': (LabGroup.inflammatory, false), // Lactate, blood
  '2746-6': (LabGroup.venousGas, false), // pH, venous blood
  '2021-4': (LabGroup.venousGas, false), // pCO2, venous blood
  '14627-4': (LabGroup.venousGas, false), // Bicarbonate, venous blood
};

const _loinc = 'http://loinc.org';

/// One row: a test, its cells by column, and where it sits.
typedef LabRow = ({
  String key,
  String name,
  LabGroup group,
  bool hidden,
  Map<DateTime, List<Observation>> cells,
});

/// The table: its columns oldest first (the newest is furthest right,
/// P18), how each column's time was written, and the rows in order.
typedef LabTable = ({
  List<DateTime> times,
  Map<DateTime, FhirDateTimeBase> written,
  List<LabRow> rows,
});

/// When the sample was taken.
FhirDateTimeBase? labTaken(Observation o) =>
    o.effectiveDateTime ?? o.effectiveInstant ?? o.effectivePeriod?.start;

String? _loincOf(CodeableConcept c) => (c.coding ?? [])
    .where((x) => x.system?.valueString == _loinc)
    .map((x) => x.code?.valueString)
    .nonNulls
    .firstOrNull;

/// The column of results with no time taken recorded (no effective[x],
/// or a timing the table cannot place): the leftmost, said so in its
/// head; never left out.
final DateTime untimedColumn = DateTime.utc(0);

LabTable labTable(List<Observation> labs) {
  final rows = <String, LabRow>{};
  final written = <DateTime, FhirDateTimeBase>{};
  DateTime column(Observation o) => labTaken(o)?.valueDateTime ?? untimedColumn;
  // Newest last, so the row's name is the newest result's.
  final byTime = [...labs]..sort((a, b) => column(a).compareTo(column(b)));
  for (final o in byTime) {
    final taken = labTaken(o);
    final at = column(o);
    if (taken != null && at != untimedColumn) written[at] = taken;
    final code = _loincOf(o.code);
    final name = o.code.display;
    final key = code ?? 'text:${name.toLowerCase()}';
    final (group, hidden) = labTests[code] ?? (LabGroup.other, false);
    final row = rows[key];
    final cells = row?.cells ?? <DateTime, List<Observation>>{};
    (cells[at] ??= []).add(o);
    rows[key] = (
      key: key,
      name: name.isEmpty ? (code ?? '') : name,
      group: group,
      hidden: hidden,
      cells: cells,
    );
  }
  final order = labTests.keys.toList();
  int place(LabRow r) {
    final i = order.indexOf(r.key);
    return i < 0 ? order.length : i;
  }

  final sorted = rows.values.toList()
    ..sort((a, b) {
      final g = a.group.index.compareTo(b.group.index);
      if (g != 0) return g;
      final p = place(a).compareTo(place(b));
      return p != 0 ? p : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  final times = {
    for (final r in rows.values) ...r.cells.keys,
  }.toList()..sort();
  return (times: times, written: written, rows: sorted);
}

/// How far a value is from expected: none, out of range (tinted), or
/// critical (red, P21: only on the lab's own critical flag, never a
/// cutoff of ours).
enum LabFlag { none, out, critical }

/// HL7 v3 ObservationInterpretation (CodeSystem-v3-ObservationInterpretation
/// .json 4.0.1, read 2026-12-12): AA critical abnormal, HH critical high,
/// LL critical low.
const Set<String> _critical = {'AA', 'HH', 'LL'};

/// The rest of its abnormal family (A abnormal, H, HU high, L, LU low),
/// off scale (<, >) and outside a threshold (EX, HX, LX).
const Set<String> _abnormal = {
  'A',
  'H',
  'HU',
  'L',
  'LU',
  '<',
  '>',
  'EX',
  'HX',
  'LX',
};

const _interpretation =
    'http://terminology.hl7.org/CodeSystem/v3-ObservationInterpretation';

/// A result's flag: the lab's own, or out of range when its value lies
/// outside the range written with it, whatever the flag says.
LabFlag labFlag(Observation o) {
  final codes = {
    for (final c in o.interpretation ?? <CodeableConcept>[])
      for (final x in c.coding ?? <Coding>[])
        if (x.system?.valueString == _interpretation) x.code?.valueString,
  };
  if (codes.intersection(_critical).isNotEmpty) return LabFlag.critical;
  if (codes.intersection(_abnormal).isNotEmpty) return LabFlag.out;
  return outsideRange(o) ? LabFlag.out : LabFlag.none;
}

/// The range a result is read against: its first that is not for another
/// kind of person (appliesTo, age): the normal range.
ObservationReferenceRange? labRange(Observation o) =>
    (o.referenceRange ?? [])
        .where((r) => r.appliesTo == null && r.age == null)
        .firstOrNull ??
    o.referenceRange?.firstOrNull;

/// The value is a number outside its range, in the same unit. A value
/// with a comparator (<0.01) is not judged here.
bool outsideRange(Observation o) {
  final q = o.valueQuantity;
  final r = labRange(o);
  final x = q?.value?.valueNum;
  if (q == null || r == null || x == null || q.comparator != null) {
    return false;
  }
  // A range written with no unit is read in the value's.
  bool same(Quantity? b) =>
      b == null || unitKey(b) == null || unitKey(b) == unitKey(q);
  final low = r.low?.value?.valueNum;
  final high = r.high?.value?.valueNum;
  return (low != null && same(r.low) && x < low) ||
      (high != null && same(r.high) && x > high);
}

String? unitKey(Quantity q) => q.code?.valueString ?? q.unit?.valueString;

/// A unit as the lab wrote it; its UCUM code when it wrote none, except a
/// code that is no unit (1, [pH]).
String unitText(Quantity? q) {
  if (q == null) return '';
  final unit = q.unit?.valueString;
  if (unit != null && unit.isNotEmpty) return unit;
  final code = q.code?.valueString;
  return code == null || code == '1' || code == '[pH]' ? '' : code;
}

/// A number as written (4.0 stays 4.0), with its comparator.
String quantityNumber(Quantity q) =>
    '${q.comparator?.valueString ?? ''}${q.value?.valueString ?? ''}';

/// The range in words: low–high with the unit; ≥ low or ≤ high when only
/// one is given; else the lab's own words ("Not Detected").
String rangeText(ObservationReferenceRange? r) {
  if (r == null) return '';
  final low = r.low;
  final high = r.high;
  final unit = unitText(high ?? low);
  final numbers = switch ((low?.value, high?.value)) {
    (final _?, final _?) => '${quantityNumber(low!)}–${quantityNumber(high!)}',
    (final _?, null) => '≥ ${quantityNumber(low!)}',
    (null, final _?) => '≤ ${quantityNumber(high!)}',
    _ => null,
  };
  if (numbers == null) return r.text?.valueString ?? '';
  return unit.isEmpty ? numbers : '$numbers $unit';
}

/// The unit a row is read in: its range's, else its newest value's.
String rowUnit(LabRow row) {
  final newest = row.cells.entries.toList()
    ..sort((a, b) => b.key.compareTo(a.key));
  for (final e in newest) {
    for (final o in e.value.reversed) {
      final r = labRange(o);
      final u = unitText(r?.high ?? r?.low);
      if (u.isNotEmpty) return u;
    }
  }
  for (final e in newest) {
    for (final o in e.value.reversed) {
      final u = unitText(o.valueQuantity);
      if (u.isNotEmpty) return u;
    }
  }
  return '';
}

/// The range a row shows: its newest result's.
String rowRange(LabRow row) {
  final newest = row.cells.entries.toList()
    ..sort((a, b) => b.key.compareTo(a.key));
  for (final e in newest) {
    for (final o in e.value.reversed) {
      final t = rangeText(labRange(o));
      if (t.isNotEmpty) return t;
    }
  }
  return '';
}
