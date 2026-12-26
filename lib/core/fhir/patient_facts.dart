import 'package:fhir_r4/fhir_r4.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/core/fhir/store_watch.dart' show foundLine;

/// bumblebee's birth-date-estimated extension: true when Patient.birthDate
/// is a guess from an estimated age. The guess is written to the month for
/// an age of 5 years or under (or one estimated in months) and to the year
/// above, as OpenMRS's FHIR module does (BirthDateTranslatorImpl, read
/// 2026-12-15); the base Patient.birthDate comment asks ("At least an
/// estimated year should be provided as a guess if the real DOB is
/// unknown", R4 StructureDefinition-Patient.json, read 2026-12-15). Written
/// that way, the age grows older by itself.
const birthDateEstimatedUrl =
    'http://fhir-fli.dev/bumblebee/StructureDefinition/birth-date-estimated';

/// Whether [p]'s birth date is marked as a guess from an estimated age.
bool isBirthDateEstimated(Patient p) =>
    p.birthDate != null &&
    (p.extension_ ?? <FhirExtension>[]).any(
      (e) =>
          e.url.valueString == birthDateEstimatedUrl &&
          e.valueX is FhirBoolean &&
          (e.valueX! as FhirBoolean).valueBoolean == true,
    );

/// The birth date to write for an age estimated as [count] [unit] on
/// [today]: the year it implies for more than 5 years; the year and month
/// otherwise, so a small child does not turn a year older on 1 January
/// whatever day the age was estimated. Counted from the first day of that
/// year or month, it gives back the same age on [today] (in months below
/// two years, as [PatientFacts.ageOn] shows any age), and grows from there.
FhirDate estimatedBirthDate(int count, AgeUnit unit, DateTime today) {
  if (unit == AgeUnit.years && count > 5) {
    return FhirDate.fromString('${today.year - count}'.padLeft(4, '0'));
  }
  final months = switch (unit) {
    AgeUnit.months => count,
    // The form asks in years or months only; a week or day count is
    // taken to its month.
    AgeUnit.weeks =>
      (count * AgeUnit.weeks.inDays / AgeUnit.months.inDays).floor(),
    AgeUnit.days => (count / AgeUnit.months.inDays).floor(),
    AgeUnit.years => count * 12,
  };
  final total = today.year * 12 + today.month - 1 - months;
  final y = '${total ~/ 12}'.padLeft(4, '0');
  final m = '${total % 12 + 1}'.padLeft(2, '0');
  return FhirDate.fromString('$y-$m');
}

/// bumblebee's deployment number (the record number said out loud).
const mrnSystem = 'http://fhir-fli.dev/bumblebee/mrn';

/// An estimated age matches a birth year this many years either side
/// (the-tinkering patients-v15, EST_SLACK).
const estimateSlackYears = 5;

/// bumblebee's alias identifier: the name of someone who cannot give one.
const aliasSystem = 'http://fhir-fli.dev/bumblebee/alias';

/// The units an age is shown in.
enum AgeUnit {
  years(365.25),
  months(30.4375),
  weeks(7),
  days(1);

  const AgeUnit(this.inDays);

  /// Days in one of this unit.
  final double inDays;
}

/// An age as the Patients screen shows it: whole years from two years
/// old, whole months below that (patients-v15 ageOf), an estimate too: an
/// estimate of 30 months shows as about 2 years, as a known birth date
/// 30 months back does.
class AgeShown {
  const AgeShown(this.count, this.unit, {this.estimated = false});

  final int count;
  final AgeUnit unit;

  /// Recorded as an estimate: shown as "about".
  final bool estimated;

  @override
  String toString() => '${estimated ? 'about ' : ''}$count ${unit.name}';
}

/// What the Patients screen shows of one patient, and what its search box
/// matches: the identity facts of patients-v15 (accepted 2026-12-13).
class PatientFacts {
  PatientFacts({
    required this.id,
    this.name,
    this.temporary = false,
    this.aka = const [],
    this.birthDate,
    this.birthDateEstimated = false,
    this.sex,
    this.lives,
    this.phone,
    this.number,
    this.caregivers = const [],
    this.twin = false,
    this.aliases = const [],
  }) : birthTime = birthDate?.valueDateTime;

  /// The facts of [p]; [caregivers] are the people recorded as with
  /// them (bumblebee RelatedPerson).
  factory PatientFacts.of(
    Patient p, {
    Iterable<RelatedPerson> caregivers = const [],
  }) {
    // The name they go by: the official one, else the first in use that
    // is not a nickname (a nickname is shown as also known as).
    final current = p.currentNames;
    final main =
        current.where((n) => n.use == NameUse.official).firstOrNull ??
        current.where((n) => n.use != NameUse.nickname).firstOrNull ??
        p.mainName;
    final number =
        p.identifier
            ?.where((i) => i.system?.valueString == mrnSystem)
            .firstOrNull
            ?.value
            ?.valueString ??
        p.mrn;
    return PatientFacts(
      id: p.id?.valueString ?? '',
      name: main == null ? null : _fullName(main),
      temporary: main?.use == NameUse.temp,
      aka: [
        for (final n in p.currentNames)
          if (n.use == NameUse.nickname) ?_nameText(n),
      ],
      birthDate: p.birthDate,
      birthDateEstimated: isBirthDateEstimated(p),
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
      aliases: [
        for (final i in p.identifier ?? <Identifier>[])
          if (i.system?.valueString == aliasSystem) ?i.value?.valueString,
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

  /// [birthDate] is a guess from an estimated age: shown as "about" and an
  /// age, never as a date of birth.
  final bool birthDateEstimated;

  /// The administrative gender code.
  final String? sex;
  final String? lives;
  final String? phone;
  final String? number;
  final List<String> caregivers;

  /// One of twins, triplets or more.
  final bool twin;

  /// Temporary names ever given (bumblebee alias identifiers), kept after
  /// the real name is known: never given again.
  final List<String> aliases;

  /// [birthDate] as a time, worked out once as the facts are made:
  /// `FhirDate.valueDateTime` reads the date's text again on every call
  /// (28 µs each; 20,000 patients' ages and dates of birth took 1.1 s of one
  /// frame of the Patients table, laptop, profile build, 2026-12-25).
  final DateTime? birthTime;

  /// The whole date of birth, or null when it is partial or missing.
  DateTime? get wholeBirthDate =>
      birthDate?.valueString?.length == 10 ? birthTime : null;

  /// The age on [today]: from a whole date of birth, or from an estimated
  /// one counted from its first day; null when neither is known (a
  /// partial date nobody marked as an estimate leaves the age a year
  /// uncertain, so none is shown).
  AgeShown? ageOn(DateTime today) {
    if (birthDateEstimated) return _estimatedAgeOn(today);
    final b = wholeBirthDate;
    if (b != null) {
      final had =
          today.month > b.month ||
          (today.month == b.month && today.day >= b.day);
      final years = today.year - b.year - (had ? 0 : 1);
      if (years >= 2) return AgeShown(years, AgeUnit.years);
      final months =
          (today.year - b.year) * 12 +
          today.month -
          b.month -
          (today.day < b.day ? 1 : 0);
      return AgeShown(months, AgeUnit.months);
    }
    return null;
  }

  /// An estimated birth date's age on [today], counted from the first day
  /// of the year (or month) written: the same count the estimate was made
  /// with, on the day it was made. Never below zero.
  AgeShown? _estimatedAgeOn(DateTime today) {
    final b = birthDate;
    final year = b?.year;
    if (b == null || year == null) return null;
    final month = b.month;
    if (month == null) {
      final years = today.year - year;
      return AgeShown(years < 0 ? 0 : years, AgeUnit.years, estimated: true);
    }
    final day = b.day ?? 1;
    var months = (today.year - year) * 12 + today.month - month;
    if (today.day < day) months -= 1;
    if (months < 0) months = 0;
    return months >= 24
        ? AgeShown(months ~/ 12, AgeUnit.years, estimated: true)
        : AgeShown(months, AgeUnit.months, estimated: true);
  }

  /// Whether every word of [query] matches something about this patient
  /// (patients-v15 runSearch): a name, also known as, a caregiver or where
  /// they live, by its start or by sound; a birth year; the number, from
  /// three characters; a phone number, from three digits. Null when it
  /// does not match; otherwise whether it matched only through an
  /// estimated age.
  SearchHit? match(String query, DateTime today) =>
      matchPrepared(SearchQuery(query), today);

  /// [match] for a search prepared once: the query's words folded once,
  /// not once for every patient.
  SearchHit? matchPrepared(SearchQuery query, DateTime today) {
    var estimated = false;
    for (final w in query._words) {
      final r = _matchWord(w, today);
      if (r == null) return null;
      if (r) estimated = true;
    }
    return SearchHit(this, estimated: estimated);
  }

  /// Null: no match. True: matched only by an estimated age.
  bool? _matchWord(_QueryWord w, DateTime today) {
    if (w.folded.isEmpty) return false;
    // Four digits are a birth year, and may also be part of a phone number
    // or the number: the prototype took them only as a year, so "4410"
    // did not find 3712 4410.
    if (w.year case final year?) {
      final born = birthDate?.year;
      if (born != null) {
        if (!birthDateEstimated && born == year) return false;
        if (birthDateEstimated && (born - year).abs() <= estimateSlackYears) {
          return true;
        }
      }
    }
    final ix = _searchIndex;
    var all = true;
    for (var i = 0; i < w.parts.length && all; i++) {
      final x = w.parts[i];
      final sx = w.partSkels[i];
      var any = false;
      for (var j = 0; j < ix.words.length && !any; j++) {
        final h = ix.words[j];
        any = h.startsWith(x) || h == x || ix.skels[j] == sx;
      }
      all = any;
    }
    if (all) return false;
    final n = ix.number;
    if (n != null && w.numberLike && n.contains(w.qid)) return false;
    final ph = ix.phoneDigits;
    if (ph != null && w.phoneLike && ph.contains(w.digits)) return false;
    return null;
  }

  /// What the search compares, worked out once for this patient and kept
  /// (folding a name takes five passes over it; a search of 20,000
  /// patients, sorted by name, folded each name about thirty times). A
  /// field, not kept beside the facts, so the facts made on another
  /// isolate ([buildPatientList]) arrive with it worked out.
  late final _SearchIndex _searchIndex = _SearchIndex(this);

  /// The name as the list sorts it: folded.
  String get sortKey => _searchIndex.sortKey;

  /// The set of the name's word skeletons ([_soundKey]); empty for no
  /// name. Two patients' names are [similarNames] exactly when these are
  /// equal and not empty.
  String get soundKey => _searchIndex.soundKey;

  /// Whether this patient's name and [other]'s are [similarNames].
  bool similarTo(PatientFacts other) =>
      soundKey.isNotEmpty && soundKey == other.soundKey;
}

class _SearchIndex {
  factory _SearchIndex(PatientFacts p) {
    final words = fold(
      [p.name ?? '', ...p.aka, ...p.caregivers, p.lives ?? ''].join(' '),
    ).split(' ');
    return _SearchIndex._(
      words: words,
      skels: [for (final w in words) _skel(w)],
      number: p.number?.toUpperCase().replaceAll('-', ''),
      phoneDigits: p.phone == null ? null : _digits(p.phone!),
      sortKey: fold(p.name ?? ''),
      soundKey: p.name == null ? '' : _soundKey(p.name!),
    );
  }

  const _SearchIndex._({
    required this.words,
    required this.skels,
    required this.number,
    required this.phoneDigits,
    required this.sortKey,
    required this.soundKey,
  });

  final List<String> words;
  final List<String> skels;
  final String? number;
  final String? phoneDigits;
  final String sortKey;
  final String soundKey;
}

/// A search's words, each folded and taken apart once ([queryWords]).
class SearchQuery {
  SearchQuery(String query)
    : _words = [for (final w in queryWords(query)) _QueryWord(w)];

  final List<_QueryWord> _words;
}

class _QueryWord {
  factory _QueryWord(String w) {
    final folded = fold(w);
    final parts = folded.split(' ');
    final qid = w.toUpperCase().replaceAll(_spaceOrDash, '');
    final digits = _digits(w);
    return _QueryWord._(
      folded: folded,
      parts: parts,
      partSkels: [for (final x in parts) _skel(x)],
      year: _fourDigits.hasMatch(w) ? int.parse(w) : null,
      qid: qid,
      numberLike: qid.length >= 3 && _aDigit.hasMatch(qid),
      digits: digits,
      phoneLike: digits.length >= 3 && digits == w.replaceAll(_whitespace, ''),
    );
  }

  const _QueryWord._({
    required this.folded,
    required this.parts,
    required this.partSkels,
    required this.year,
    required this.qid,
    required this.numberLike,
    required this.digits,
    required this.phoneLike,
  });

  final String folded;
  final List<String> parts;
  final List<String> partSkels;

  /// Four digits: a birth year.
  final int? year;

  /// Upper case, spaces and dashes out: as a record number is compared.
  final String qid;

  /// Three characters or more with a digit: looked for in the number.
  final bool numberLike;
  final String digits;

  /// Three digits or more and nothing else but spaces: looked for in the
  /// phone number.
  final bool phoneLike;
}

final _fourDigits = RegExp(r'^\d{4}$');
final _spaceOrDash = RegExp(r'[\s-]');
final _aDigit = RegExp(r'\d');
final _whitespace = RegExp(r'\s');

/// A patient the search found.
class SearchHit {
  const SearchHit(this.patient, {this.estimated = false});

  final PatientFacts patient;

  /// Found only through an estimated age.
  final bool estimated;
}

/// The words of a search, with digit runs typed with spaces or dashes kept
/// together ("3712 4410" is one phone number), and a lone letter after
/// seven or more digits kept with them: a record number's check
/// character, as in "00 773 5052 B".
List<String> queryWords(String query) =>
    asciiDigits(query)
        .trim()
        .replaceAllMapped(RegExp(r'(\d)[\s-]+(?=\d)'), (m) => m[1]!)
        .replaceAllMapped(
          RegExp(r'(?<!\S)(\d{7,})[\s-]+([A-Za-z])(?!\S)'),
          (m) => '${m[1]}${m[2]}',
        )
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();

/// Everyone in [pool] matching [query], in name order.
List<SearchHit> searchPatients(
  Iterable<PatientFacts> pool,
  String query,
  DateTime today,
) {
  final q = SearchQuery(query);
  return [
    for (final p in pool) ?p.matchPrepared(q, today),
  ]..sort((a, b) => a.patient.sortKey.compareTo(b.patient.sortKey));
}

/// Everyone on the phone as the Patients screen lists them, made by
/// [buildPatientList].
typedef PatientList = ({
  /// In name order ([PatientFacts.sortKey]), each one's search index
  /// worked out.
  List<PatientFacts> facts,

  /// The [foundLine] of each patient read, for a watched read.
  List<String> patientLines,

  /// The [foundLine] of each caregiver read.
  List<String> carerLines,
});

/// The stored text [buildPatientList] makes the list from.
typedef PatientListText = ({List<String> patients, List<String> carers});

/// The Patients screen's list from the stored text of every patient and
/// of every caregiver ([FhirStore.searchText]): decoded, made into facts,
/// indexed for the search and put in name order. Run on another isolate
/// (`compute`), so none of it holds the main thread: with 20,000 patients
/// that work held it 2.7 s as the list opened (laptop, profile build,
/// 2026-12-25). It returns only what the list draws and searches.
PatientList buildPatientList(PatientListText text) {
  final carerList = _newest<RelatedPerson>(text.carers);
  final carers = <String, List<RelatedPerson>>{};
  for (final c in carerList) {
    final to = c.patient.reference?.valueString;
    if (to != null) (carers[to] ??= []).add(c);
  }
  final patients = _newest<Patient>(text.patients);
  // Sorting works out every search index (sortKey is part of it).
  final facts = [
    for (final p in patients)
      PatientFacts.of(p, caregivers: carers['Patient/${p.id}'] ?? const []),
  ]..sort((a, b) => a.sortKey.compareTo(b.sortKey));
  return (
    facts: facts,
    patientLines: [for (final p in patients) foundLine(p)],
    carerLines: [for (final c in carerList) foundLine(c)],
  );
}

/// The [R] records in [texts], one for each id: the newest. The store
/// reads a whole type in pages, each its own query (fhirant_db
/// `exportJson`), so a record saved again while the pages are read moves
/// to a later page and is read twice, at its old version and its new one
/// (Scarab security's review of scarab #85). The higher version number is
/// kept; with either number missing, the one read later, which was saved
/// later.
List<R> _newest<R extends Resource>(List<String> texts) {
  final byId = <String, R>{};
  for (final t in texts) {
    final r = Resource.fromJsonString(t);
    if (r is! R) continue;
    final id = r.id?.valueString ?? '';
    final held = byId[id];
    if (held != null && _version(held) > _version(r)) continue;
    byId[id] = r;
  }
  return byId.values.toList();
}

/// A record's version number, or -1 when it has none: the store numbers
/// each version 1, 2, 3, … (fhirant_db).
int _version(Resource r) =>
    int.tryParse(r.meta?.versionId?.valueString ?? '') ?? -1;

/// For each patient in [hits], the names of the others in [hits] whose
/// names are similar ([similarNames]), in [hits] order.
///
/// Two names are similar exactly when they have the same set of word
/// skeletons ([_soundKey]), so the patients are grouped by that set once
/// rather than every name compared with every other: comparing each pair
/// took 290 ms of the 340 ms the patient list took to redraw with 205
/// patients (profile build, emulator, measured 2026-12-24).
Map<String, List<String>> similarAmong(List<PatientFacts> hits) {
  final alike = <String, List<PatientFacts>>{};
  final keys = <PatientFacts, String>{};
  for (final p in hits) {
    if (p.name == null) continue;
    final key = p.soundKey;
    if (key.isEmpty) continue;
    keys[p] = key;
    (alike[key] ??= []).add(p);
  }
  final out = <String, List<String>>{};
  for (final a in hits) {
    final key = keys[a];
    if (key == null) continue;
    for (final b in alike[key]!) {
      if (identical(a, b)) continue;
      (out[a.id] ??= []).add(b.name!);
    }
  }
  return out;
}

/// The set of a name's word skeletons, sorted and joined: two names are
/// [similarNames] exactly when these are equal. A word of one is
/// [_tokSim] to a word of the other when their skeletons are equal (equal
/// words have equal skeletons), so "every word of each has a like word in
/// the other" is "the two sets of skeletons are the same". Empty for a
/// name with no words, which is like no name.
String _soundKey(String name) {
  final skels = {
    for (final w in fold(name).split(' '))
      if (w.isNotEmpty) _skel(w),
  }.toList()..sort();
  return skels.join(' ');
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
    w.isEmpty ? w : w[0] + w.substring(1).replaceAll(_vowelOrH, '');

final _vowelOrH = RegExp('[aeiouyh]');

String _digits(String s) => s.replaceAll(_notDigit, '');

final _notDigit = RegExp(r'\D');

/// Letters with marks, and the letter without them: Latin-1 and Latin
/// Extended-A, and the Romanian and Vietnamese letters. Dart has no
/// Unicode decomposition (the prototype's NFD); marks typed as separate
/// characters are dropped in [fold] instead.
const _plain = {
  'a': 'àáâãäåāăąạảấầẩẫậắằẳẵặ',
  'c': 'çćĉċč',
  'd': 'ďđ',
  'e': 'èéêëēĕėęěẹẻẽếềểễệ',
  'g': 'ĝğġģ',
  'h': 'ĥħ',
  'i': 'ìíîïĩīĭįıỉị',
  'j': 'ĵ',
  'k': 'ķ',
  'l': 'ĺļľŀł',
  'n': 'ñńņňŉ',
  'o': 'òóôõöøōŏőơọỏốồổỗộớờởỡợ',
  'r': 'ŕŗř',
  's': 'śŝşšș',
  't': 'ţťŧț',
  'u': 'ùúûüũūŭůűųưụủứừửữự',
  'w': 'ŵ',
  'y': 'ýÿŷỳỵỷỹ',
  'z': 'źżž',
};
final Map<String, String> _unaccent = {
  for (final MapEntry(:key, :value) in _plain.entries)
    for (final c in value.split('')) c: key,
};

/// Arabic-Indic and Eastern Arabic-Indic digits as 0 to 9, so a number
/// typed on an Arabic keyboard finds a phone or record number.
String asciiDigits(String s) => s.replaceAllMapped(
  RegExp('[\u0660-\u0669\u06F0-\u06F9]'),
  (m) => '${m[0]!.codeUnitAt(0) & 0xF}',
);

/// Lower case, marks off, anything not a letter or digit as a space,
/// doubled letters single (patients-v15 fold). Letters of every script
/// are kept: a name in Arabic is searched as one.
String fold(String s) {
  final lower = asciiDigits(
    s.toLowerCase(),
  ).split('').map((c) => _unaccent[c] ?? c).join();
  return lower
      .replaceAll(_mark, '')
      .replaceAll(_notLetterOrDigit, ' ')
      .replaceAllMapped(_doubled, (m) => m[1]!)
      .replaceAll(_spaces, ' ')
      .trim();
}

final _mark = RegExp(r'\p{M}', unicode: true);
final _notLetterOrDigit = RegExp(r'[^\p{L}\p{N} ]', unicode: true);
final _doubled = RegExp(r'(\p{L})\1+', unicode: true);
final _spaces = RegExp(r'\s+');

/// A name in full: prefixes, given names, family name, suffixes; its text
/// when it has no parts.
String? _fullName(HumanName n) {
  final parts = [
    ...?n.prefix?.map((x) => x.valueString),
    ...?n.given?.map((x) => x.valueString),
    n.family?.valueString,
    ...?n.suffix?.map((x) => x.valueString),
  ].nonNulls.where((x) => x.isNotEmpty);
  if (parts.isNotEmpty) return parts.join(' ');
  final t = n.text?.valueString;
  return t == null || t.isEmpty ? null : t;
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
