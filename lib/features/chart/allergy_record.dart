import 'dart:convert';

import 'package:cryptography/dart.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/fhir/store_watch.dart';
import 'package:scarab/core/security/sign_in_audit.dart';
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/features/chart/note_writer.dart';

/// A patient's allergy record: the allergies, and the one list that says
/// whether anybody asked (bumblebee `ig/input/fsh/medications.fsh`,
/// BumblebeeAllergy and BumblebeeAllergyList, main de5dba8; Grey decided
/// the list 2026-12-28, Scarab SCREEN-ALLERGIES.md section 5).

/// bumblebee's allergy profile, BumblebeeAllergy.
const allergyProfile =
    'http://fhir-fli.dev/bumblebee/StructureDefinition/bumblebee-allergy';

/// bumblebee's allergy list profile, BumblebeeAllergyList.
const allergyListProfile =
    'http://fhir-fli.dev/bumblebee/StructureDefinition/bumblebee-allergy-list';

/// The LOINC code of an allergy list: BumblebeeAllergyList fixes it, and
/// FHIR's own allergy list example carries it with the display written
/// below (`fhir_generator/fhir_r4/examples-json.zip`,
/// `list-example-allergies.json`, read 2026-12-29).
const allergyListCode = '52472-8';

/// SNOMED CT's code for no known allergy: the record Scarab writes for
/// "none known", as IPS 2.0.1's example AllergyIntolerance-eumfh-39-07-1
/// does (`~/.fhir/packages/hl7.fhir.uv.ips#2.0.1/package/example/`, read
/// 2026-12-29).
const noKnownAllergyCode = '716186003';

const _clinical =
    'http://terminology.hl7.org/CodeSystem/allergyintolerance-clinical';
const _verification =
    'http://terminology.hl7.org/CodeSystem/allergyintolerance-verification';
const _emptyReason = 'http://terminology.hl7.org/CodeSystem/list-empty-reason';
const _snomed = 'http://snomed.info/sct';

/// What the record says, the four states of SCREEN-ALLERGIES.md section 1.
enum AllergyState {
  /// At least one allergy is in force.
  listed,

  /// Asked, and none known.
  noneKnown,

  /// Could not ask: unconscious, no shared language, no time.
  couldNotAsk,

  /// Nobody has answered.
  notAsked,
}

/// The id of a patient's allergy list, worked out from the patient's id:
/// two phones that each make the list for one patient, offline, make the
/// same record, and a sync ends with one list. Made under random ids they
/// would stay two lists that never merge (measured by Scarab security
/// 2026-12-29 on fhirant 644d549, four two-phone runs: an id that is not a
/// UUID goes up and comes down, and the later save of the list wins
/// whole). So the list's entries are built again from the allergy records
/// at every save ([AllergyWriter]), never trusted to be complete. After a
/// save about one allergy, beside others nobody has confirmed, it names
/// none and says nobody has asked.
///
/// A patient id too long to carry whole is carried as its SHA-256, in
/// hexadecimal, cut to fit an id's 64 characters.
String allergyListId(String patientId) {
  if (patientId.length <= 54) return 'allergies-$patientId';
  final hash = const DartSha256().hashSync(utf8.encode(patientId)).bytes;
  return 'allergies-${_hex(hash).substring(0, 54)}';
}

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// One patient's allergy record, as read.
class AllergyRecord {
  /// The record these stored [allergies] and allergy [lists] make for
  /// [patientId].
  ///
  /// Every allergy in force is in [active] whether or not the list names
  /// it: a sync keeps one phone's list whole and drops the other's
  /// entries, never an allergy's own record, and a warning is not hidden
  /// for a missing list entry. The next confirmation here puts the list right.
  factory AllergyRecord.of(
    String patientId,
    List<AllergyIntolerance> allergies,
    List<FhirList> lists,
  ) {
    final sorted = [...allergies]..sort(_oldestFirst);
    final inForce = [
      for (final a in sorted)
        if (allergyInForce(a)) a,
    ];
    final ours = allergyListId(patientId);
    // The patient's current working allergy lists. A list retired,
    // entered in error, of another kind, or not a working list is not
    // read, nor one about anybody else. The list-status code system
    // calls a retired list old and not accurate (hl7.fhir.r4b.core 4.3.0,
    // CodeSystem-list-status.json, read 2026-12-29); BumblebeeAllergyList
    // fixes the mode to working.
    bool reads(FhirList l) =>
        refKey(l.subject?.reference?.valueString) == 'Patient/$patientId' &&
        l.status.valueString == 'current' &&
        l.mode.valueString == 'working' &&
        (l.code?.coding ?? []).any(
          (c) => c.code?.valueString == allergyListCode,
        );
    final kept = lists.where(reads).toList()
      ..sort((a, b) {
        // The list this app makes first; else the newest.
        final mine =
            (b.id?.valueString == ours ? 1 : 0) -
            (a.id?.valueString == ours ? 1 : 0);
        if (mine != 0) return mine;
        return (b.date?.valueDateTime ?? DateTime.utc(0)).compareTo(
          a.date?.valueDateTime ?? DateTime.utc(0),
        );
      });
    return AllergyRecord._(
      patientId: patientId,
      list: kept.firstOrNull,
      unread: lists
          .where((l) => l.id?.valueString == ours && !reads(l))
          .firstOrNull,
      active: [
        for (final a in inForce)
          if (!isNoKnownAllergy(a) && !isNoKnownOfOneKind(a)) a,
      ],
      noneKnown: inForce.where(isNoKnownAllergy).toList(),
      oneKind: inForce.where(isNoKnownOfOneKind).toList(),
      notActive: [
        for (final a in sorted)
          if (!allergyInForce(a)) a,
      ],
    );
  }

  const AllergyRecord._({
    required this.patientId,
    required this.list,
    required this.unread,
    required this.active,
    required this.noneKnown,
    required this.oneKind,
    required this.notActive,
  });

  /// The patient's id.
  final String patientId;

  /// The allergy list, or null when none is stored.
  final FhirList? list;

  /// The record under this app's own list id ([allergyListId]) when it is
  /// not read as the list: retired, entered in error, or changed into
  /// something else. The next save writes the list over it, as its next
  /// version: a new list cannot be made under an id the store holds.
  final FhirList? unread;

  /// The allergies in force, oldest recorded first.
  final List<AllergyIntolerance> active;

  /// The no-known-allergy records in force: one, as this app writes it;
  /// more only when records came from elsewhere.
  final List<AllergyIntolerance> noneKnown;

  /// Records in force that say no allergy of one kind is known (food,
  /// environment, latex): not an allergy, and not "none known".
  final List<AllergyIntolerance> oneKind;

  /// Every record no longer in force: inactive or resolved, refuted, or
  /// entered in error. Nothing is deleted.
  final List<AllergyIntolerance> notActive;

  /// What the record says.
  AllergyState get state {
    if (active.isNotEmpty) return AllergyState.listed;
    if (noneKnown.isNotEmpty || _nilKnown) return AllergyState.noneKnown;
    final why = list?.emptyReason?.coding ?? const <Coding>[];
    return why.any((c) => c.code?.valueString == 'unavailable')
        ? AllergyState.couldNotAsk
        : AllergyState.notAsked;
  }

  /// Whether the list itself says none are known: a list from elsewhere,
  /// empty, with the reason nilknown, which the list-empty-reason code
  /// system gives for nil known allergies (hl7.fhir.r4b.core 4.3.0,
  /// CodeSystem-list-empty-reason.json, read 2026-12-30). This app says
  /// none known with a record on the list instead.
  bool get _nilKnown {
    final l = list;
    return l != null &&
        listNames(l).isEmpty &&
        _has(l.emptyReason, const {'nilknown'});
  }

  /// When the record was last confirmed (the list's date), and by whom
  /// (its source). For [AllergyState.couldNotAsk], when somebody could
  /// not ask, and who.
  ///
  /// Null unless the list says what the record says: it names an allergy
  /// in force, or the no-known-allergy record in force. A list that says
  /// could not ask, or names only records no longer in force, confirms
  /// nothing about an allergy a sync brought in beside it.
  ({DateTime? at, Reference? by})? get confirmed {
    final l = list;
    if (l == null) return null;
    bool names(List<AllergyIntolerance> records) => listNames(l).any(
      (key) => records.any(
        (a) => 'AllergyIntolerance/${a.id?.valueString}' == key,
      ),
    );
    final says = switch (state) {
      AllergyState.listed => names(active),
      AllergyState.noneKnown => noneKnown.isEmpty || names(noneKnown),
      AllergyState.couldNotAsk => true,
      AllergyState.notAsked => false,
    };
    return says ? (at: l.date?.valueDateTime, by: l.source) : null;
  }

  /// Why nobody could ask, in the words recorded.
  String? get couldNotAskWhy => state == AllergyState.couldNotAsk
      ? list?.emptyReason?.text?.valueString
      : null;
}

/// The records [list] names as on it, each as `Type/id`: an entry marked
/// deleted is not on the list (R4B StructureDefinition-List.json,
/// List.entry.deleted, read 2026-12-29: "If deleted is true, then the item
/// included in the list isn't actually part of the list anymore").
Iterable<String> listNames(FhirList list) => [
  for (final e in list.entry ?? const <ListEntry>[])
    if (e.deleted?.valueBoolean != true) ?refKey(e.item.reference?.valueString),
];

int _oldestFirst(AllergyIntolerance a, AllergyIntolerance b) {
  final at = (a.recordedDate?.valueDateTime ?? DateTime.utc(0)).compareTo(
    b.recordedDate?.valueDateTime ?? DateTime.utc(0),
  );
  return at != 0
      ? at
      : (a.id?.valueString ?? '').compareTo(b.id?.valueString ?? '');
}

bool _has(CodeableConcept? c, Set<String> codes) =>
    (c?.coding ?? []).any((x) => codes.contains(x.code?.valueString));

/// The substance as shown: the words recorded, else the first code's
/// name, else its code. Empty when the record names none.
String allergySubstance(AllergyIntolerance a) => _words(a.code);

/// A reaction as shown: the words recorded, else the first code's name.
String reactionWords(CodeableConcept m) => _words(m);

/// The first of a concept's text, a coding's name and a coding's code
/// that is not blank.
String _words(CodeableConcept? c) => [
  c?.text?.valueString,
  for (final x in c?.coding ?? <Coding>[]) x.display?.valueString,
  for (final x in c?.coding ?? <Coding>[]) x.code?.valueString,
].map((s) => s?.trim() ?? '').firstWhere((s) => s.isNotEmpty, orElse: () => '');

/// A patient's allergy record, following the store.
final StoreWatchFamily<AllergyRecord, String> allergyRecordProvider =
    watchStoreFamily<AllergyRecord, String>(
      (reading, id) => readAllergyRecord(reading.store, id),
    );

/// Reads a patient's allergy record from [store].
Future<AllergyRecord> readAllergyRecord(
  FhirStore store,
  String patientId,
) async {
  final allergies = await store.search(
    resourceType: 'AllergyIntolerance',
    parameters: {
      'patient': ['Patient/$patientId'],
    },
  );
  final lists = await store.search(
    resourceType: 'List',
    parameters: {
      'patient': ['Patient/$patientId'],
    },
  );
  // The record under this app's list id, when the search does not find
  // it (it names another patient, or none): a save must know it is held.
  final ours = allergyListId(patientId);
  final found = lists.whereType<FhirList>().toList();
  if (!found.any((l) => l.id?.valueString == ours)) {
    final own = await store.read(resourceType: 'List', id: ours);
    if (own is FhirList) found.add(own);
  }
  return AllergyRecord.of(
    patientId,
    allergies.whereType<AllergyIntolerance>().toList(),
    found,
  );
}

/// Who said the patient has the allergy (AllergyIntolerance.asserter).
enum WhoSaid { patient, family, healthWorker }

/// Who [asserter] says said so, as the form shows it: read from the kind
/// of record it names, by its address or its type; null when it names
/// neither.
WhoSaid? whoSaidOf(Reference? asserter) {
  final kind =
      refKey(asserter?.reference?.valueString)?.split('/').first ??
      asserter?.type?.valueString?.split('/').last;
  return switch (kind) {
    'Patient' => WhoSaid.patient,
    'RelatedPerson' => WhoSaid.family,
    'Practitioner' || 'PractitionerRole' => WhoSaid.healthWorker,
    _ => null,
  };
}

/// When [a] happened, as the form holds it ([AllergyEntry.when]): the
/// date or the words as recorded. Null when none is recorded, and for an
/// onset the form cannot show (an age, a period, a range).
String? allergyWhen(AllergyIntolerance a) => switch (a.onsetX) {
  final FhirDateTime d => d.valueString,
  final FhirString s => s.valueString,
  _ => null,
};

/// One reaction (AllergyIntolerance.reaction.manifestation): its words,
/// and its SNOMED CT code when picked from the suggestions.
typedef AllergyReaction = ({String text, String? snomed});

/// An allergy as the form holds it.
class AllergyEntry {
  const AllergyEntry({
    required this.substance,
    this.reactions = const [],
    this.severity,
    this.when,
    this.who,
    this.whoWords,
    this.confirmed,
  });

  /// What they are allergic to, in the words given: the only field that
  /// is required (bumblebee BumblebeeAllergy: code 1..1, free text
  /// allowed).
  final String substance;

  final List<AllergyReaction> reactions;

  /// `mild`, `moderate` or `severe` (reaction-event-severity), or null.
  /// Only with a reaction: the severity is the reaction's
  /// (AllergyIntolerance.reaction.severity), and a reaction has at least
  /// one manifestation (reaction.manifestation 1..*, R4B
  /// StructureDefinition-AllergyIntolerance.json).
  final String? severity;

  /// When it happened. A year, a month or a day written as FHIR writes a
  /// date (`2010`, `2010-06`, `2010-06-12`) is stored as a date; anything
  /// else word for word.
  final String? when;

  final WhoSaid? who;

  /// [who] in the writer's words: what a reference that names no record
  /// shows.
  final String? whoWords;

  /// Confirmed, or reported and not confirmed. Null when nobody said in
  /// the form: a new entry is then not confirmed, and a changed one keeps
  /// the status it has.
  final bool? confirmed;
}

/// Why a change to the allergy record is refused.
enum AllergyRefusal {
  /// No substance was given.
  noSubstance,

  /// The substance is already an allergy in force.
  alreadyListed,

  /// A severity was given with no reaction.
  severityWithoutReaction,

  /// No reason was given.
  noReason,

  /// The record does not allow it as it stands now: none known or could
  /// not ask while an allergy is in force, a confirmation with nothing to
  /// confirm, a change to a record no longer in force.
  notNow,

  /// The record holds what the form cannot show (several reactions, or
  /// an onset given as an age, a period or a range): changing it there
  /// would lose them.
  cannotShow,

  /// The store already holds a record this save would make.
  alreadyStored,

  /// A record this save changes was changed after it was read.
  changedSince,
}

/// A change to the allergy record that is refused, and why.
class AllergyRefused implements Exception {
  const AllergyRefused(this.why);

  final AllergyRefusal why;

  @override
  String toString() => 'AllergyRefused(${why.name})';
}

/// The records one change to the allergy record saves, together, and the
/// version each updated record was read at, by `Type/id`.
typedef AllergySave = ({
  List<Resource> update,
  List<Resource> create,
  Map<String, String> readAt,
});

/// Writes one patient's allergy record as one person.
///
/// Each change is the records to save, built from the record as read:
/// the allergy's own record, and the list as it then stands, its entries
/// built again from the allergies in force. They are saved together
/// ([saveAllergies]), so a sync sees all of a change or none.
class AllergyWriter {
  const AllergyWriter({
    required this.record,
    required this.person,
    required this.noneKnownNote,
    this.encounter,
    this.test = false,
    this.newId = newRecordId,
  });

  /// The record as read, which each change starts from.
  final AllergyRecord record;

  /// The person signed in.
  final AuditPerson person;

  /// The note written on a no-known-allergy record when it is made
  /// inactive because an allergy is in force, in the writer's words.
  final String noneKnownNote;

  /// The stay under way ("Encounter/id"), if one is.
  final String? encounter;

  /// Whether the patient is a fake one: their records are marked test
  /// data (v3-ActReason HTEST), as their notes are.
  final bool test;

  /// Makes a new record's id.
  final String Function() newId;

  String get _patient => record.patientId;

  /// Asked again, nothing new: the list's date, source and encounter move
  /// to now; its contents stay.
  AllergySave confirm(DateTime now) {
    if (record.active.isEmpty && record.noneKnown.isEmpty) {
      throw const AllergyRefused(AllergyRefusal.notNow);
    }
    return _save(now, active: record.active, confirm: true);
  }

  /// Asked, and none known: the no-known-allergy record, on the list. A
  /// statement a person makes: never written by the app alone.
  AllergySave noneKnown(DateTime now) {
    if (record.active.isNotEmpty) {
      throw const AllergyRefused(AllergyRefusal.notNow);
    }
    final made = record.noneKnown.isNotEmpty
        ? null
        : AllergyIntolerance(
            id: FhirId(newId()),
            meta: _meta(allergyProfile),
            clinicalStatus: _code(_clinical, 'active'),
            verificationStatus: _code(_verification, 'confirmed'),
            code: CodeableConcept(
              coding: [
                Coding(
                  system: FhirUri(_snomed),
                  code: FhirCode(noKnownAllergyCode),
                  display: FhirString('No known allergy'),
                ),
              ],
            ),
            patient: _patientRef,
            encounter: _encounterRef,
            recordedDate: _time(now),
            recorder: person.reference,
          );
    return _save(
      now,
      active: const [],
      none: made == null ? record.noneKnown : [made],
      create: [?made],
      confirm: true,
    );
  }

  /// Could not ask, and [why] (unconscious, no shared language, no time):
  /// the empty list's reason, with who could not ask and when.
  AllergySave couldNotAsk(DateTime now, String why) {
    if (record.active.isNotEmpty || record.noneKnown.isNotEmpty) {
      throw const AllergyRefused(AllergyRefusal.notNow);
    }
    final words = why.trim();
    if (words.isEmpty) throw const AllergyRefused(AllergyRefusal.noReason);
    return _save(
      now,
      active: const [],
      confirm: true,
      emptyReason: CodeableConcept(
        coding: [
          Coding(
            system: FhirUri(_emptyReason),
            code: FhirCode('unavailable'),
            display: FhirString('Unavailable'),
          ),
        ],
        text: FhirString(words),
      ),
    );
  }

  /// A new allergy. A no-known-allergy record in force is made inactive
  /// with [noneKnownNote]: BumblebeeAllergyList has the app retire that
  /// record when an allergy is added (medications.fsh, entry.item).
  ///
  /// The list's date and source move only when this is the list's first
  /// entry: the person has just asked. Adding to a list that has entries
  /// is not a confirmation of the rest (Grey 2026-12-28), and beside
  /// allergies nobody has confirmed the list goes on saying so.
  AllergySave add(DateTime now, AllergyEntry entry) {
    _checkEntry(entry);
    _checkNotListed(entry.substance);
    final made = AllergyIntolerance(
      id: FhirId(newId()),
      meta: _meta(allergyProfile),
      clinicalStatus: _code(_clinical, 'active'),
      verificationStatus: _verified(entry),
      code: CodeableConcept(text: FhirString(entry.substance.trim())),
      patient: _patientRef,
      encounter: _encounterRef,
      onsetX: _onset(entry.when),
      recordedDate: _time(now),
      recorder: person.reference,
      asserter: _asserter(entry),
      reaction: _reactions(entry, null),
    );
    return _save(now, active: [...record.active, made], create: [made]);
  }

  /// [held], an allergy in force, as [entry] now says. Who recorded it
  /// and when stay; who changed it is the saver of the new version.
  AllergySave change(
    DateTime now,
    AllergyIntolerance held,
    AllergyEntry entry,
  ) {
    final id = _idOf(held);
    if (!record.active.any((a) => _idOf(a) == id)) {
      throw const AllergyRefused(AllergyRefusal.notNow);
    }
    if (!canChangeAllergy(held)) {
      throw const AllergyRefused(AllergyRefusal.cannotShow);
    }
    _checkEntry(entry);
    // A name left as it was is no new clash: a sync can leave two of one
    // name in force, and each can still be put right.
    if (entry.substance.trim().toLowerCase() !=
        allergySubstance(held).trim().toLowerCase()) {
      _checkNotListed(entry.substance);
    }
    final reaction = held.reaction?.firstOrNull;
    if (reaction != null && reactionHoldsMore(reaction)) {
      final kept = {for (final r in entry.reactions) r.text.trim()};
      if (!reaction.manifestation.every(
        (m) => kept.contains(reactionWords(m)),
      )) {
        throw const AllergyRefused(AllergyRefusal.cannotShow);
      }
    }
    final substance = entry.substance.trim();
    // Each of these stays as recorded while the form says the same: a
    // person's own record, a time of day, or a status's own words are
    // more than the form holds. One the form cannot show, it cannot
    // have changed.
    final said = switch (entry.confirmed) {
      null => null,
      true => 'confirmed',
      false => 'unconfirmed',
    };
    final verification = said == null || _has(held.verificationStatus, {said})
        ? held.verificationStatus
        : _verified(entry);
    final changed = held.copyWith(
      // A verification status needs a clinical status (rule ait-1 of R4B
      // StructureDefinition-AllergyIntolerance.json); the record is in
      // force, and one with none is given active.
      clinicalStatus:
          held.clinicalStatus ??
          (verification == null ? null : _code(_clinical, 'active')),
      // The codes stay only while the words they were recorded with do.
      code: allergySubstance(held) == substance
          ? held.code
          : CodeableConcept(text: FhirString(substance)),
      verificationStatus: verification,
      onsetX: (entry.when?.trim() ?? '') == (allergyWhen(held)?.trim() ?? '')
          ? held.onsetX
          : _onset(entry.when),
      asserter: entry.who == whoSaidOf(held.asserter)
          ? held.asserter
          : _asserter(entry),
      reaction: _reactions(entry, held.reaction?.firstOrNull),
    );
    return _save(
      now,
      active: [
        for (final a in record.active)
          if (_idOf(a) == id) changed else a,
      ],
      update: [changed],
    );
  }

  /// [held] is no longer an allergy: clinical status inactive, with
  /// [note] (why, in the writer's words) as a note signed and timed. R4B
  /// AllergyIntolerance has no element for the reason a status changed.
  AllergySave noLongerActive(
    DateTime now,
    AllergyIntolerance held,
    String note,
  ) => _end(
    now,
    held,
    note,
    (a) => a.copyWith(clinicalStatus: _code(_clinical, 'inactive')),
  );

  /// [held] was entered in error: verification status entered-in-error
  /// and no clinical status (rule ait-2 of R4B
  /// StructureDefinition-AllergyIntolerance.json, read 2026-12-29:
  /// "AllergyIntolerance.clinicalStatus SHALL NOT be present if
  /// verification Status is entered-in-error"), with [note].
  AllergySave enteredInError(
    DateTime now,
    AllergyIntolerance held,
    String note,
  ) => _end(
    now,
    held,
    note,
    (a) => a.copyWith(
      clinicalStatus: null,
      verificationStatus: _code(_verification, 'entered-in-error'),
    ),
  );

  AllergySave _end(
    DateTime now,
    AllergyIntolerance held,
    String note,
    AllergyIntolerance Function(AllergyIntolerance) ended,
  ) {
    final id = _idOf(held);
    final all = [...record.active, ...record.noneKnown, ...record.oneKind];
    if (!all.any((a) => _idOf(a) == id)) {
      throw const AllergyRefused(AllergyRefusal.notNow);
    }
    final words = note.trim();
    if (words.isEmpty) throw const AllergyRefused(AllergyRefusal.noReason);
    return _save(
      now,
      active: [
        for (final a in record.active)
          if (_idOf(a) != id) a,
      ],
      none: [
        for (final a in record.noneKnown)
          if (_idOf(a) != id) a,
      ],
      update: [_noted(ended(held), now, words)],
    );
  }

  /// [held], made inactive earlier, is an allergy again: clinical status
  /// active, with [note]. Its earlier notes stay. A no-known-allergy
  /// record in force is made inactive with [noneKnownNote].
  AllergySave activeAgain(
    DateTime now,
    AllergyIntolerance held, {
    required String note,
  }) {
    final id = _idOf(held);
    if (!record.notActive.any((a) => _idOf(a) == id) ||
        _has(held.verificationStatus, const {'refuted', 'entered-in-error'}) ||
        isNoKnownAllergy(held) ||
        isNoKnownOfOneKind(held)) {
      throw const AllergyRefused(AllergyRefusal.notNow);
    }
    final words = note.trim();
    if (words.isEmpty) throw const AllergyRefused(AllergyRefusal.noReason);
    _checkNotListed(allergySubstance(held));
    final again = _noted(
      held.copyWith(clinicalStatus: _code(_clinical, 'active')),
      now,
      words,
    );
    return _save(now, active: [...record.active, again], update: [again]);
  }

  void _checkEntry(AllergyEntry entry) {
    if (entry.substance.trim().isEmpty) {
      throw const AllergyRefused(AllergyRefusal.noSubstance);
    }
    // reaction.severity is bound, required, to reaction-event-severity.
    if (entry.severity != null && !allergySeverities.contains(entry.severity)) {
      throw ArgumentError.value(entry.severity, 'severity');
    }
    if (entry.severity != null && _words(entry.reactions).isEmpty) {
      throw const AllergyRefused(AllergyRefusal.severityWithoutReaction);
    }
  }

  void _checkNotListed(String substance) {
    final name = substance.trim().toLowerCase();
    // A record with no substance has no name to clash.
    if (name.isEmpty) return;
    for (final a in record.active) {
      if (allergySubstance(a).trim().toLowerCase() == name) {
        throw const AllergyRefused(AllergyRefusal.alreadyListed);
      }
    }
  }

  /// The change's records, and the list as the change leaves it. [active]
  /// are the allergies in force after it, and [none] the no-known-allergy
  /// records in force after it.
  ///
  /// The two are never in force together. A sync can leave them so: one
  /// phone records none known, another an allergy, each offline. So while
  /// an allergy was in force before the change, or is after it, every
  /// no-known-allergy record is made inactive with [noneKnownNote], and
  /// the list names the allergies only.
  AllergySave _save(
    DateTime now, {
    required List<AllergyIntolerance> active,
    List<AllergyIntolerance>? none,
    List<Resource> update = const [],
    List<Resource> create = const [],
    bool confirm = false,
    CodeableConcept? emptyReason,
  }) {
    var noneAfter = none ?? record.noneKnown;
    final ended = <Resource>[];
    if (noneAfter.isNotEmpty &&
        (record.active.isNotEmpty || active.isNotEmpty)) {
      final words = noneKnownNote.trim();
      if (words.isEmpty) throw const AllergyRefused(AllergyRefusal.noReason);
      for (final a in noneAfter) {
        ended.add(
          _noted(
            a.copyWith(clinicalStatus: _code(_clinical, 'inactive')),
            now,
            words,
          ),
        );
      }
      noneAfter = const [];
    }
    final inForce = active.isNotEmpty ? active : noneAfter;
    final held = record.list;
    final had = held?.entry ?? const <ListEntry>[];
    final before = {
      for (final a in [...record.active, ...record.noneKnown])
        'AllergyIntolerance/${_idOf(a)}',
    };
    final entries = <ListEntry>[];
    final keys = <String>{};
    // An entry the list already holds keeps its place and what else it
    // carries. It is written as on the list (not deleted: rule lst-2
    // allows that mark only on a list of changes) and by the record's
    // address here, with no server and no version.
    for (final e in had) {
      final key = refKey(e.item.reference?.valueString);
      if (key != null &&
          inForce.any((a) => 'AllergyIntolerance/${_idOf(a)}' == key) &&
          keys.add(key)) {
        entries.add(
          e.copyWith(
            deleted: null,
            item: e.item.copyWith(reference: FhirString(key)),
          ),
        );
      }
    }
    for (final a in inForce) {
      final key = 'AllergyIntolerance/${_idOf(a)}';
      if (keys.add(key)) {
        entries.add(ListEntry(item: Reference(reference: FhirString(key))));
      }
    }
    final named = held != null && listNames(held).any(before.contains);
    // The list's date is when it was last confirmed (BumblebeeAllergyList).
    // Of the allergies in force before and after this save, the list names
    // none, so nobody has confirmed them, and this save is about one
    // allergy. The list then names nothing and says nobody has asked,
    // until somebody confirms. It is written every time, so that a save
    // made from an old reading is refused.
    final kept = {
      for (final a in active)
        if (before.contains('AllergyIntolerance/${_idOf(a)}'))
          'AllergyIntolerance/${_idOf(a)}',
    };
    final unconfirmed =
        !confirm &&
        kept.isNotEmpty &&
        !(held != null && listNames(held).any(kept.contains));
    if (unconfirmed) entries.clear();
    // The first entry of a list that named nothing in force: the person
    // has just asked.
    final moves = confirm || held == null || (!named && entries.isNotEmpty);
    // An empty list that said could not ask, or from elsewhere that none
    // are known, still says it, when nothing
    // was in force before the change either: the change was not about
    // the asking.
    final couldNot =
        before.isEmpty &&
            _has(held?.emptyReason, const {'unavailable', 'nilknown'})
        ? held?.emptyReason
        : null;
    final notAsked = CodeableConcept(
      coding: [
        Coding(
          system: FhirUri(_emptyReason),
          code: FhirCode('notasked'),
          display: FhirString('Not Asked'),
        ),
      ],
    );
    final reason = entries.isNotEmpty
        ? null
        : emptyReason ?? couldNot ?? notAsked;
    final FhirList list;
    if (held == null) {
      list = FhirList(
        id: FhirId(allergyListId(_patient)),
        meta: _meta(allergyListProfile),
        status: ListStatus.current,
        mode: ListMode.working,
        code: CodeableConcept(
          coding: [
            Coding(
              system: FhirUri('http://loinc.org'),
              code: FhirCode(allergyListCode),
              display: FhirString('Allergies and Adverse Drug Reactions'),
            ),
          ],
        ),
        subject: _patientRef,
        encounter: unconfirmed ? null : _encounterRef,
        date: _time(now),
        source: unconfirmed ? null : person.reference,
        entry: entries.isEmpty ? null : entries,
        emptyReason: reason,
      );
    } else {
      list = held.copyWith(
        encounter: moves ? _encounterRef : held.encounter,
        date: moves ? _time(now) : held.date,
        source: moves ? person.reference : held.source,
        entry: entries.isEmpty ? null : entries,
        emptyReason: reason,
      );
    }
    final same =
        !unconfirmed &&
        held != null &&
        jsonEncode(held.toJson()) == jsonEncode(list.toJson());
    // Under an id the store holds, the list is the record's next version.
    final stored = held != null || record.unread != null;
    final changed = [...update, ...ended];
    return (
      update: [...changed, if (stored && !same) list],
      create: [...create, if (!stored) list],
      readAt: {
        for (final r in changed)
          '${r.resourceType}/${r.id!.valueString}':
              ?r.meta?.versionId?.valueString,
        // The list as read, not as built: one that could not be read is
        // built anew and carries no version.
        if (stored && !same)
          'List/${list.id!.valueString}':
              ?(held ?? record.unread)?.meta?.versionId?.valueString,
      },
    );
  }

  FhirMeta _meta(String profile) => FhirMeta(
    profile: [FhirCanonical(profile)],
    security: test
        ? [
            Coding(
              system: FhirUri(
                'http://terminology.hl7.org/CodeSystem/v3-ActReason',
              ),
              code: FhirCode('HTEST'),
              display: FhirString('test health data'),
            ),
          ]
        : null,
  );

  Reference get _patientRef =>
      Reference(reference: FhirString('Patient/$_patient'));

  Reference? get _encounterRef =>
      encounter == null ? null : Reference(reference: FhirString(encounter));

  AllergyIntolerance _noted(AllergyIntolerance a, DateTime now, String text) =>
      a.copyWith(
        note: [
          ...?a.note,
          Annotation(
            authorReference: person.reference,
            time: _time(now),
            text: FhirMarkdown(text),
          ),
        ],
      );

  CodeableConcept _verified(AllergyEntry entry) => _code(
    _verification,
    (entry.confirmed ?? false) ? 'confirmed' : 'unconfirmed',
  );

  /// Who said so. The patient is their own record. A family member or a
  /// health worker has no record here: the reference gives the kind of
  /// record and the words, with no address (my call; R4B
  /// StructureDefinition-Reference.json, Reference.type, read 2026-12-29:
  /// "This may be used which ever of the other elements are populated (or
  /// not)").
  Reference? _asserter(AllergyEntry entry) => switch (entry.who) {
    null => null,
    WhoSaid.patient => _patientRef,
    WhoSaid.family => Reference(
      type: FhirUri('RelatedPerson'),
      display: FhirString(_whoWords(entry)),
    ),
    WhoSaid.healthWorker => Reference(
      type: FhirUri('Practitioner'),
      display: FhirString(_whoWords(entry)),
    ),
  };

  String _whoWords(AllergyEntry entry) {
    final words = entry.whoWords?.trim() ?? '';
    if (words.isEmpty) {
      throw ArgumentError.value(entry.whoWords, 'whoWords', 'needed');
    }
    return words;
  }

  /// One reaction holding every manifestation, with the severity. [held],
  /// the record's reaction before a change, keeps what the form does not
  /// show (its description, onset, route), and a manifestation whose
  /// words are unchanged keeps its codes.
  List<AllergyIntoleranceReaction>? _reactions(
    AllergyEntry entry,
    AllergyIntoleranceReaction? held,
  ) {
    final reactions = _words(entry.reactions);
    if (reactions.isEmpty) return null;
    final manifestation = [
      for (final r in reactions)
        held?.manifestation
                .where((m) => reactionWords(m) == r.text.trim())
                .firstOrNull ??
            CodeableConcept(
              coding: r.snomed == null
                  ? null
                  : [
                      Coding(
                        system: FhirUri(_snomed),
                        code: FhirCode(r.snomed),
                        display: FhirString(r.text.trim()),
                      ),
                    ],
              text: FhirString(r.text.trim()),
            ),
    ];
    final severity = entry.severity == null
        ? null
        : AllergyIntoleranceSeverity(entry.severity);
    return [
      if (held == null)
        AllergyIntoleranceReaction(
          manifestation: manifestation,
          severity: severity,
        )
      else
        held.copyWith(manifestation: manifestation, severity: severity),
    ];
  }

  static List<AllergyReaction> _words(List<AllergyReaction> reactions) => [
    for (final r in reactions)
      if (r.text.trim().isNotEmpty) r,
  ];

  static final _date = RegExp(
    r'^([1-9]\d{3})(?:-(0[1-9]|1[0-2])(?:-(\d{2}))?)?$',
  );

  static OnsetXAllergyIntolerance? _onset(String? when) {
    final words = when?.trim() ?? '';
    if (words.isEmpty) return null;
    final m = _date.firstMatch(words);
    if (m == null) return FhirString(words);
    final day = m.group(3);
    if (day != null) {
      // Not a day there is ("2010-02-31"): kept as the words given.
      final y = int.parse(m.group(1)!);
      final month = int.parse(m.group(2)!);
      final d = int.parse(day);
      final real = DateTime.utc(y, month, d);
      if (real.year != y || real.month != month || real.day != d) {
        return FhirString(words);
      }
    }
    return FhirDateTime.fromString(words);
  }

  static FhirDateTime _time(DateTime now) =>
      FhirDateTime.fromString(offsetTime(now));

  static CodeableConcept _code(String system, String code) => CodeableConcept(
    coding: [Coding(system: FhirUri(system), code: FhirCode(code))],
  );

  static String _idOf(AllergyIntolerance a) =>
      a.id?.valueString ??
      (throw ArgumentError.value(a, 'allergy', 'has no id'));
}

/// Whether the form can change [a] without losing what it holds: the form
/// shows one reaction, whose signs each have words of their own (two worded
/// alike with different codes would be saved with one code) and whose
/// severity is one of the three it offers, and an onset that is a date or
/// words.
bool canChangeAllergy(AllergyIntolerance a) =>
    (a.reaction?.length ?? 0) <= 1 &&
    (a.onsetX == null || allergyWhen(a) != null) &&
    (a.reaction ?? const []).every(
      (r) =>
          r.manifestation.isNotEmpty &&
          r.manifestation.every((m) => reactionWords(m).isNotEmpty) &&
          {
                for (final m in r.manifestation) reactionWords(m).toLowerCase(),
              }.length ==
              r.manifestation.length &&
          (r.severity == null ||
              allergySeverities.contains(r.severity!.valueString)),
    );

/// Whether [r] says more about its signs than which they are and how bad:
/// a description, a route, a time. The form shows none of it, and it is
/// about the signs recorded with it, which therefore stay.
bool reactionHoldsMore(AllergyIntoleranceReaction r) =>
    r.description != null ||
    r.exposureRoute != null ||
    r.onset != null ||
    r.substance != null ||
    (r.note ?? const []).isNotEmpty;

/// The severities a reaction can have (reaction-event-severity).
const allergySeverities = ['mild', 'moderate', 'severe'];

/// Saves what [change] makes of the patient's allergy record as it is
/// stored now, read again: the screen may be behind a sync. Returns the
/// record as it was before. For [form], see [saveAllergies].
Future<AllergyRecord> writeAllergies({
  required FhirStore store,
  required Patient patient,
  required AuditPerson person,
  required String noneKnownNote,
  required AllergySave Function(AllergyWriter writer, AllergyRecord record)
  change,
  ({String patientId, String kind})? form,
}) async {
  final id = patient.id!.valueString!;
  final record = await readAllergyRecord(store, id);
  final writer = AllergyWriter(
    record: record,
    person: person,
    noneKnownNote: noneKnownNote,
    encounter: await stayEncounter(store, id),
    test: isTestRecord(patient),
  );
  await saveAllergies(store, change(writer, record), form: form);
  return record;
}

/// Saves [save] in [store], every record or none. None when a record it
/// changes was changed after it was read, here or by a sync: the save
/// would write over that change.
///
/// The unsaved [form] it was typed in is forgotten with the save or not at
/// all: one left behind would call a saved allergy not saved.
Future<void> saveAllergies(
  FhirStore store,
  AllergySave save, {
  ({String patientId, String kind})? form,
}) async {
  if (save.update.isEmpty && save.create.isEmpty) return;
  final bool saved;
  try {
    saved = await store.writeTogether(
      update: save.update,
      create: save.create,
      ifVersions: save.readAt,
      forgetUnsaved: form,
    );
  } on VersionConflict {
    throw const AllergyRefused(AllergyRefusal.changedSince);
  }
  if (!saved) throw const AllergyRefused(AllergyRefusal.alreadyStored);
}
