import 'package:fhir_r4/fhir_r4.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';

/// bumblebee's estimated-age extension: an age, when the date of birth is
/// not known.
const estimatedAgeUrl =
    'http://fhir-fli.dev/bumblebee/StructureDefinition/estimated-age';

/// bumblebee's deployment number (the record number said out loud).
const mrnSystem = 'http://fhir-fli.dev/bumblebee/mrn';

/// An estimated age matches a birth year this many years either side
/// (the-tinkering patients-v15, EST_SLACK).
const estimateSlackYears = 5;

/// An age as the Patients screen shows it: whole years from two years
/// old, whole months below that (patients-v15 ageOf).
class AgeShown {
  const AgeShown(this.count, {required this.months, this.estimated = false});

  final int count;

  /// In months rather than years.
  final bool months;

  /// Recorded as an estimate: shown as "about".
  final bool estimated;

  @override
  String toString() =>
      '${estimated ? 'about ' : ''}$count ${months ? 'months' : 'years'}';
}

/// What the Patients screen shows of one patient, and what its search box
/// matches: the identity facts of patients-v15 (accepted 2026-12-13).
class PatientFacts {
  const PatientFacts({
    required this.id,
    this.name,
    this.temporary = false,
    this.aka = const [],
    this.birthDate,
    this.estimatedAge,
    this.sex,
    this.lives,
    this.phone,
    this.number,
    this.caregivers = const [],
    this.twin = false,
  });

  /// The facts of [p]; [caregivers] are the people recorded as with
  /// them (bumblebee RelatedPerson).
  factory PatientFacts.of(
    Patient p, {
    Iterable<RelatedPerson> caregivers = const [],
  }) {
    final main = p.mainName;
    Age? estimate;
    for (final e in p.extension_ ?? <FhirExtension>[]) {
      if (e.url.valueString == estimatedAgeUrl && e.valueX is Age) {
        estimate = e.valueX! as Age;
      }
    }
    final number =
        p.identifier
            ?.where((i) => i.system?.valueString == mrnSystem)
            .firstOrNull
            ?.value
            ?.valueString ??
        p.mrn;
    return PatientFacts(
      id: p.id?.valueString ?? '',
      name: p.displayName,
      temporary: main?.use == NameUse.temp,
      aka: [
        for (final n in p.currentNames)
          if (n.use == NameUse.nickname) ?_nameText(n),
      ],
      birthDate: p.birthDate,
      estimatedAge: estimate,
      sex: p.gender?.valueString,
      lives: p.address
          ?.map(_addressText)
          .where((a) => a.isNotEmpty)
          .firstOrNull,
      phone: p.telecom
          ?.where((t) => t.system == ContactPointSystem.phone)
          .map((t) => t.value?.valueString)
          .nonNulls
          .firstOrNull,
      number: number,
      caregivers: [
        for (final c in caregivers)
          ?c.name?.map(_nameText).nonNulls.firstOrNull,
      ],
      twin: switch (p.multipleBirthX) {
        FhirBoolean(:final valueBoolean) => valueBoolean ?? false,
        FhirInteger(:final valueInt) => (valueInt ?? 0) > 1,
        _ => false,
      },
    );
  }

  final String id;

  /// The name in use (null when none is recorded).
  final String? name;

  /// [name] is a temporary one (HumanName use temp).
  final bool temporary;

  /// Also known as: the nicknames in use.
  final List<String> aka;
  final FhirDate? birthDate;

  /// The estimated age, when there is no date of birth.
  final Age? estimatedAge;

  /// The administrative gender code.
  final String? sex;
  final String? lives;
  final String? phone;
  final String? number;
  final List<String> caregivers;

  /// One of twins, triplets or more.
  final bool twin;

  /// The whole date of birth, or null when it is partial or missing.
  DateTime? get wholeBirthDate {
    final b = birthDate;
    return b?.valueString?.length == 10 ? b!.valueDateTime : null;
  }

  /// The age on [today]: from a whole date of birth, else the estimate as
  /// recorded; null when neither is known.
  AgeShown? ageOn(DateTime today) {
    final b = wholeBirthDate;
    if (b != null) {
      final had =
          today.month > b.month ||
          (today.month == b.month && today.day >= b.day);
      final years = today.year - b.year - (had ? 0 : 1);
      if (years >= 2) return AgeShown(years, months: false);
      final months =
          (today.year - b.year) * 12 +
          today.month -
          b.month -
          (today.day < b.day ? 1 : 0);
      return AgeShown(months, months: true);
    }
    final e = estimatedAge;
    final n = e?.value?.valueNum;
    if (e == null || n == null) return null;
    return AgeShown(
      n.round(),
      months: e.code?.valueString == 'mo',
      estimated: true,
    );
  }

  /// Age in years, as a fraction, for matching a birth year.
  double? _yearsOn(DateTime today) {
    final b = wholeBirthDate ?? birthDate?.valueDateTime;
    if (b != null) return today.difference(b).inDays / 365.25;
    final a = ageOn(today);
    if (a == null) return null;
    return a.months ? a.count / 12 : a.count.toDouble();
  }

  /// Whether every word of [query] matches something about this patient
  /// (patients-v15 runSearch): a name, also known as, a caregiver or where
  /// they live, by its start or by sound; a birth year; the number, from
  /// three characters; a phone number, from three digits. Null when it
  /// does not match; otherwise whether it matched only through an
  /// estimated age.
  SearchHit? match(String query, DateTime today) {
    var estimated = false;
    for (final w in queryWords(query)) {
      final r = _matchWord(w, today);
      if (r == null) return null;
      if (r) estimated = true;
    }
    return SearchHit(this, estimated: estimated);
  }

  /// Null: no match. True: matched only by an estimated age.
  bool? _matchWord(String w, DateTime today) {
    final fw = fold(w);
    if (fw.isEmpty) return false;
    // Four digits are a birth year, and may also be part of a phone number
    // or the number: the prototype took them only as a year, so "4410"
    // did not find 3712 4410.
    if (RegExp(r'^\d{4}$').hasMatch(w)) {
      final year = int.parse(w);
      final b = birthDate?.valueDateTime;
      if (b != null && b.year == year) return false;
      if (b == null) {
        final yrs = _yearsOn(today);
        if (yrs != null &&
            (today.year - yrs - year).abs() <= estimateSlackYears) {
          return true;
        }
      }
    }
    final words = fold(
      [name ?? '', ...aka, ...caregivers, lives ?? ''].join(' '),
    ).split(' ');
    if (fw
        .split(' ')
        .every((x) => words.any((h) => h.startsWith(x) || _tokSim(h, x)))) {
      return false;
    }
    final qid = w.toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
    final n = number;
    if (n != null &&
        qid.length >= 3 &&
        RegExp(r'\d').hasMatch(qid) &&
        n.toUpperCase().replaceAll('-', '').contains(qid)) {
      return false;
    }
    final d = _digits(w);
    final ph = phone;
    if (ph != null &&
        d.length >= 3 &&
        d == w.replaceAll(RegExp(r'\s'), '') &&
        _digits(ph).contains(d)) {
      return false;
    }
    return null;
  }
}

/// A patient the search found.
class SearchHit {
  const SearchHit(this.patient, {this.estimated = false});

  final PatientFacts patient;

  /// Found only through an estimated age.
  final bool estimated;
}

/// The words of a search, with digit runs typed with spaces or dashes kept
/// together ("3712 4410" is one phone number).
List<String> queryWords(String query) => query
    .trim()
    .replaceAllMapped(RegExp(r'(\d)[\s-]+(?=\d)'), (m) => m[1]!)
    .split(RegExp(r'\s+'))
    .where((w) => w.isNotEmpty)
    .toList();

/// Everyone in [pool] matching [query], in name order.
List<SearchHit> searchPatients(
  Iterable<PatientFacts> pool,
  String query,
  DateTime today,
) {
  return [
    for (final p in pool) ?p.match(query, today),
  ]..sort(
    (a, b) => fold(a.patient.name ?? '').compareTo(fold(b.patient.name ?? '')),
  );
}

/// For each patient in [hits], the names of the others in [hits] whose
/// names are similar ([similarNames]).
Map<String, List<String>> similarAmong(List<PatientFacts> hits) {
  final out = <String, List<String>>{};
  for (final a in hits) {
    for (final b in hits) {
      if (identical(a, b) || a.name == null || b.name == null) continue;
      if (similarNames(a.name!, b.name!)) {
        (out[a.id] ??= []).add(b.name!);
      }
    }
  }
  return out;
}

/// Whether two names sound alike: every word of each is the same as, or
/// has the same consonants as, a word of the other (patients-v15's
/// stand-in similarity, as register-v1).
bool similarNames(String a, String b) {
  final ta = fold(a).split(' ').where((w) => w.isNotEmpty).toList();
  final tb = fold(b).split(' ').where((w) => w.isNotEmpty).toList();
  if (ta.isEmpty || tb.isEmpty) return false;
  return ta.every((x) => tb.any((y) => _tokSim(x, y))) &&
      tb.every((y) => ta.any((x) => _tokSim(x, y)));
}

bool _tokSim(String a, String b) => a == b || _skel(a) == _skel(b);

String _skel(String w) =>
    w.isEmpty ? w : w[0] + w.substring(1).replaceAll(RegExp('[aeiouyh]'), '');

String _digits(String s) => s.replaceAll(RegExp(r'\D'), '');

const _plain = {
  'a': 'àáâãäåā',
  'c': 'çć',
  'e': 'èéêëē',
  'i': 'ìíîïī',
  'n': 'ñ',
  'o': 'òóôõöøō',
  'u': 'ùúûüū',
  'y': 'ýÿ',
};
final Map<String, String> _unaccent = {
  for (final MapEntry(:key, :value) in _plain.entries)
    for (final c in value.split('')) c: key,
};

/// Lower case, accents off, punctuation as spaces, doubled letters single
/// (patients-v15 fold).
String fold(String s) {
  final lower = s.toLowerCase().split('').map((c) => _unaccent[c] ?? c).join();
  return lower
      .replaceAll(RegExp('[^a-z0-9 ]'), ' ')
      .replaceAllMapped(RegExp(r'(.)\1+'), (m) => m[1]!)
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

String? _nameText(HumanName n) {
  final parts = [
    ...?n.given?.map((g) => g.valueString),
    n.family?.valueString,
  ].nonNulls.where((p) => p.isNotEmpty);
  if (parts.isNotEmpty) return parts.join(' ');
  final t = n.text?.valueString;
  return t == null || t.isEmpty ? null : t;
}

String _addressText(Address a) {
  final t = a.text?.valueString;
  if (t != null && t.isNotEmpty) return t;
  return [
    a.district?.valueString,
    a.city?.valueString,
  ].nonNulls.where((p) => p.isNotEmpty).join(', ');
}
