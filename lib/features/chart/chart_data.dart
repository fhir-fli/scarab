import 'dart:convert';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/shared/l10n_fhir.dart';
import 'package:scarab/shared/providers/store_provider.dart';

/// The records the chart frame and the Overview page show, read from the
/// store for one patient id. Each provider takes the store before its first
/// wait: a provider may be disposed while a search runs, and its ref is
/// then unusable.
final FutureProviderFamily<Patient, String> chartPatientProvider =
    FutureProvider.autoDispose.family<Patient, String>((ref, id) async {
      final r = await ref
          .watch(fhirStoreProvider)
          .read(resourceType: 'Patient', id: id);
      return r is Patient ? r : throw StateError('No patient $id');
    });

/// The "no known allergy" statements of US Core 3.1.0's allergy substance
/// value set (`ValueSet-us-core-allergy-substance.json`): a record that
/// there is no allergy, not an allergy.
const Set<String> noKnownAllergy = {
  '716186003',
  '409137002',
  '429625007',
  '428607008',
  '716184000',
};

/// The allergies for the banner: every one recorded except those inactive
/// or resolved (allergyintolerance-clinical) and those refuted or entered
/// in error. One with no status is shown: a safety warning is not hidden
/// for a missing field.
final FutureProviderFamily<List<AllergyIntolerance>, String> allergiesProvider =
    FutureProvider.autoDispose.family<List<AllergyIntolerance>, String>((
      ref,
      id,
    ) async {
      final store = ref.watch(fhirStoreProvider);
      return [
        for (final a in await _search<AllergyIntolerance>(
          store,
          'AllergyIntolerance',
          {
            'patient': ['Patient/$id'],
          },
        ))
          if (!_ruledOut(a.verificationStatus) &&
              !const {'inactive', 'resolved'}.contains(
                a.clinicalStatus?.coding?.firstOrNull?.code?.valueString,
              ))
            a,
      ];
    });

/// Whole years from [birth] to today.
int yearsOld(DateTime birth) {
  final now = DateTime.now();
  final had =
      now.month > birth.month ||
      (now.month == birth.month && now.day >= birth.day);
  return now.year - birth.year - (had ? 0 : 1);
}

/// Whether [a] says the patient has no known allergy.
bool isNoKnownAllergy(AllergyIntolerance a) => (a.code?.coding ?? []).any(
  (c) => noKnownAllergy.contains(c.code?.valueString),
);

/// The Overview's problems. Acute: this stay's diagnoses (category
/// `encounter-diagnosis`). Chronic: every other active problem, and those
/// in remission, which stay in Chronic (the-tinkering visit-v35). A
/// current social need is on the Social needs card instead: visit-v44's
/// Overview does not list the transportation need its Social needs card
/// shows. One in remission or over is in
/// History's Past. Newest
/// onset first until clinicians can reorder them.
typedef Problems = ({List<Condition> acute, List<Condition> chronic});

final FutureProviderFamily<Problems, String> problemsProvider = FutureProvider
    .autoDispose
    .family<Problems, String>((ref, id) async {
      final store = ref.watch(fhirStoreProvider);
      // Searched for all, not `clinical-status=active`: recurrence and
      // relapse are active too (isActiveCondition).
      final all = [
        for (final c in await _search<Condition>(store, 'Condition', {
          'subject': ['Patient/$id'],
        }))
          if (!_ruledOut(c.verificationStatus) &&
              !isSocialNeed(c) &&
              (isActiveCondition(c) || clinicalStatusCode(c) == 'remission'))
            c,
      ]..sort((a, b) => _onset(b).compareTo(_onset(a)));
      bool isAcute(Condition c) =>
          clinicalStatusCode(c) != 'remission' &&
          (c.category ?? []).any(
            (k) => (k.coding ?? []).any(
              (x) => x.code?.valueString == 'encounter-diagnosis',
            ),
          );
      return (
        acute: all.where(isAcute).toList(),
        chronic: all.where((c) => !isAcute(c)).toList(),
      );
    });

/// Refuted or entered in error: the codes shared by
/// condition-ver-status and allergyintolerance-verification.
bool _ruledOut(CodeableConcept? status) => (status?.coding ?? []).any(
  (c) => const {
    'refuted',
    'entered-in-error',
  }.contains(c.code?.valueString),
);

DateTime _onset(Condition c) =>
    c.onsetDateTime?.valueDateTime ??
    c.onsetPeriod?.start?.valueDateTime ??
    DateTime.utc(0);

/// The rows of the vitals table, top to bottom.
enum Vital { bp, hr, rr, spo2, temp, pain }

/// LOINC codes of each row: the R4B vital-signs profiles' codes
/// (`StructureDefinition-bp.json` etc.), and US Core 3.1.0's pulse oximetry
/// code beside the base oxygensat's.
const Map<String, Vital> _codes = {
  '85354-9': Vital.bp,
  '8867-4': Vital.hr,
  '9279-1': Vital.rr,
  '2708-6': Vital.spo2,
  '59408-5': Vital.spo2,
  '8310-5': Vital.temp,
  '72514-3': Vital.pain,
};

/// One vitals table: the times of the sets, oldest first, and each cell.
typedef VitalsTable = ({
  List<DateTime> times,
  Map<(Vital, DateTime), Observation> cells,
});

final FutureProviderFamily<VitalsTable, String> vitalsProvider = FutureProvider
    .autoDispose
    .family<VitalsTable, String>((ref, id) async {
      final store = ref.watch(fhirStoreProvider);
      final subject = ['Patient/$id'];
      final found = {
        for (final o in [
          ...await _search<Observation>(store, 'Observation', {
            'subject': subject,
            'category': ['vital-signs'],
          }),
          // A pain score is not a vital sign in FHIR's category, but it is
          // a row of the table.
          ...await _search<Observation>(store, 'Observation', {
            'subject': subject,
            'code': ['http://loinc.org|72514-3'],
          }),
        ])
          o.id?.valueString: o,
      }.values;
      final cells = <(Vital, DateTime), Observation>{};
      for (final o in found) {
        if (!_stands(o)) continue;
        final row = vitalOf(o);
        final at = o.effectiveDateTime?.valueDateTime;
        if (row != null && at != null) cells[(row, at)] = o;
      }
      final times = {for (final k in cells.keys) k.$2}.toList()..sort();
      return (times: times, cells: cells);
    });

Vital? vitalOf(Observation o) {
  for (final c in o.code.coding ?? <Coding>[]) {
    final v = _codes[c.code?.valueString];
    if (v != null) return v;
  }
  return null;
}

Future<List<T>> _search<T extends Resource>(
  FhirStore store,
  String type,
  Map<String, List<String>> parameters,
) async => (await store.search(
  resourceType: type,
  parameters: parameters,
)).whereType<T>().toList();

/// The History page's records beside the Overview's problems: past
/// problems, family history and social history.
typedef History = ({
  List<Condition> past,
  List<FamilyMemberHistory> family,
  Map<SocialItem, Observation> social,
  List<Observation> otherSocial,
});

/// The social history rows the History page always lists, "Not asked"
/// until recorded (the-tinkering visit-v34), with their LOINC codes:
/// IPS 1.1.0 tobacco use and alcohol use, and the H&P history codes
/// bumblebee-social-history names.
enum SocialItem { tobacco, alcohol, drugs, occupation, sex }

const Map<String, SocialItem> _socialCodes = {
  '72166-2': SocialItem.tobacco,
  '11331-6': SocialItem.alcohol,
  '74013-4': SocialItem.alcohol,
  '11343-1': SocialItem.drugs,
  '11341-5': SocialItem.occupation,
  '11351-4': SocialItem.sex,
  '11350-6': SocialItem.sex,
};

final FutureProviderFamily<History, String> historyProvider = FutureProvider
    .autoDispose
    .family<History, String>((ref, id) async {
      final store = ref.watch(fhirStoreProvider);
      final subject = ['Patient/$id'];
      // Past: over (condition-clinical inactive or resolved). Remission
      // stays in Chronic (visit-v35); a social need in remission, kept
      // off the problem lists (BumblebeeSocialNeed), is here.
      final past = [
        for (final c in await _search<Condition>(store, 'Condition', {
          'subject': subject,
        }))
          if (!_ruledOut(c.verificationStatus) &&
              (const {'inactive', 'resolved'}.contains(clinicalStatusCode(c)) ||
                  (isSocialNeed(c) && clinicalStatusCode(c) == 'remission')))
            c,
      ]..sort((a, b) => _onset(b).compareTo(_onset(a)));
      final family = [
        for (final f in await _search<FamilyMemberHistory>(
          store,
          'FamilyMemberHistory',
          {'patient': subject},
        ))
          if (f.status.valueString != 'entered-in-error') f,
      ];
      // The newest answer to each question stands. Searched by category
      // and by code: IPS 1.1.0's tobacco and alcohol records need no
      // category (its examples have none).
      final found = {
        for (final o in [
          ...await _search<Observation>(store, 'Observation', {
            'subject': subject,
            'category': ['social-history'],
          }),
          ...await _search<Observation>(store, 'Observation', {
            'subject': subject,
            // One value, commas between: any of these codes.
            'code': [
              _socialCodes.keys.map((c) => 'http://loinc.org|$c').join(','),
            ],
          }),
        ])
          if (_stands(o)) o.id?.valueString: o,
      }.values.toList()..sort(_newestFirst);
      final social = <SocialItem, Observation>{};
      final others = <String, Observation>{};
      for (final o in found) {
        final codes = [
          for (final c in o.code.coding ?? <Coding>[])
            (c.system?.valueString, c.code?.valueString),
        ];
        final item = codes
            .where((c) => c.$1 == 'http://loinc.org')
            .map((c) => _socialCodes[c.$2])
            .nonNulls
            .firstOrNull;
        if (item != null) {
          social.putIfAbsent(item, () => o);
        } else {
          // Other questions: the newest answer to each, too.
          others.putIfAbsent(
            codes.isEmpty ? o.code.display : '${codes.first}',
            () => o,
          );
        }
      }
      final other = others.values.toList();
      return (past: past, family: family, social: social, otherSocial: other);
    });

/// An observation whose value stands (observation-status): not one
/// registered, cancelled or entered in error.
bool _stands(Observation o) => const {
  'preliminary',
  'final',
  'amended',
  'corrected',
}.contains(o.status.valueString);

DateTime _effective(Observation o) =>
    o.effectiveDateTime?.valueDateTime ??
    o.effectiveInstant?.valueDateTime ??
    o.effectivePeriod?.start?.valueDateTime ??
    DateTime.utc(0);

/// Newest first; for the same time, the most recently stored (meta
/// lastUpdated), then by id, so the order never depends on the store's.
int _newestFirst(Observation a, Observation b) {
  final t = _effective(b).compareTo(_effective(a));
  if (t != 0) return t;
  final u = (b.meta?.lastUpdated?.valueDateTime ?? DateTime.utc(0)).compareTo(
    a.meta?.lastUpdated?.valueDateTime ?? DateTime.utc(0),
  );
  if (u != 0) return u;
  return (a.id?.valueString ?? '').compareTo(b.id?.valueString ?? '');
}

/// One row of the Medicines page (the-tinkering visit-v38): an order here,
/// the home record it is about, or both as one row (a home medicine
/// continued, held or stopped here); and when it was last given.
typedef MedicineRow = ({
  String name,
  MedicationRequest? order,
  MedicationStatement? home,

  /// The order is about a home medicine, whether or not that record is
  /// here to read.
  bool fromHome,
  DateTime? lastGiven,
});

/// The rows split as the page shows them: Current, and Past (stopped,
/// completed, cancelled).
typedef Medicines = ({List<MedicineRow> current, List<MedicineRow> past});

final FutureProviderFamily<Medicines, String> medicinesProvider = FutureProvider
    .autoDispose
    .family<Medicines, String>((ref, id) async {
      final store = ref.watch(fhirStoreProvider);
      final subject = {
        'subject': ['Patient/$id'],
      };
      final orders = [
        for (final r in await _search<MedicationRequest>(
          store,
          'MedicationRequest',
          subject,
        ))
          if (r.status.valueString != 'entered-in-error') r,
      ];
      final homes = {
        for (final s in await _search<MedicationStatement>(
          store,
          'MedicationStatement',
          subject,
        ))
          if (s.status.valueString != 'entered-in-error')
            'MedicationStatement/${s.id?.valueString}': s,
      };
      // Last given: the newest completed administration per order
      // (medication-admin-status).
      final last = <String, DateTime>{};
      for (final a in await _search<MedicationAdministration>(
        store,
        'MedicationAdministration',
        subject,
      )) {
        final order = refKey(a.request?.reference?.valueString);
        final at =
            a.effectiveDateTime?.valueDateTime ??
            a.effectivePeriod?.end?.valueDateTime ??
            a.effectivePeriod?.start?.valueDateTime;
        if (a.status.valueString != 'completed' ||
            order == null ||
            at == null) {
          continue;
        }
        if (last[order] == null || at.isAfter(last[order]!)) last[order] = at;
      }
      // Medicines named by reference: the referenced record's code, else
      // the reference's own words.
      final medication = <String, String>{};
      for (final r in [
        for (final o in orders) o.medicationReference,
        for (final h in homes.values) h.medicationReference,
      ].nonNulls) {
        final key = refKey(r.reference?.valueString);
        if (key == null || medication.containsKey(key)) continue;
        final parts = key.split('/');
        final found = parts.first == 'Medication'
            ? await store.read(resourceType: 'Medication', id: parts.last)
            : null;
        final name = found is Medication ? found.code?.display : null;
        if (name != null && name.isNotEmpty) medication[key] = name;
      }
      String name(MedicationRequest? o, MedicationStatement? h) {
        String? of(CodeableConcept? c, Reference? r) =>
            (c == null || c.display.isEmpty ? null : c.display) ??
            medication[refKey(r?.reference?.valueString)] ??
            r?.display?.valueString;
        return of(o?.medicationCodeableConcept, o?.medicationReference) ??
            of(h?.medicationCodeableConcept, h?.medicationReference) ??
            '';
      }

      final linked = <String>{};
      final rows = <MedicineRow>[];
      for (final r in orders) {
        final refs = [
          for (final s in r.supportingInformation ?? <Reference>[])
            refKey(s.reference?.valueString),
        ].nonNulls.where((k) => k.startsWith('MedicationStatement/'));
        final home = refs.where(homes.containsKey).firstOrNull;
        if (home != null) linked.add(home);
        rows.add((
          name: name(r, homes[home]),
          order: r,
          home: homes[home],
          fromHome: refs.isNotEmpty,
          lastGiven: last['MedicationRequest/${r.id?.valueString}'],
        ));
      }
      // A home medicine nobody has decided about yet: a row of its own.
      for (final MapEntry(:key, :value) in homes.entries) {
        if (!linked.contains(key)) {
          rows.add((
            name: name(null, value),
            order: null,
            home: value,
            fromHome: true,
            lastGiven: null,
          ));
        }
      }
      rows.sort(_medicineOrder);
      return (
        current: rows.where((m) => !isPastMedicine(m)).toList(),
        past: rows.where(isPastMedicine).toList(),
      );
    });

/// Over: an order stopped, completed or cancelled
/// (medicationrequest-status); a home medicine, with no order, no longer
/// taken (medication-statement-status completed, stopped, not-taken).
bool isPastMedicine(MedicineRow m) => m.order != null
    ? const {
        'stopped',
        'completed',
        'cancelled',
      }.contains(m.order!.status.valueString)
    : const {
        'completed',
        'stopped',
        'not-taken',
      }.contains(m.home!.status.valueString);

/// Active first, then held, then other orders, then home medicines not yet
/// decided; within each, the oldest order first, then by name.
int _medicineOrder(MedicineRow a, MedicineRow b) {
  int rank(MedicineRow m) => switch (m.order?.status.valueString) {
    'active' => 0,
    'on-hold' => 1,
    null => 3,
    _ => 2,
  };
  final r = rank(a).compareTo(rank(b));
  if (r != 0) return r;
  final t = (a.order?.authoredOn?.valueDateTime ?? DateTime.utc(0)).compareTo(
    b.order?.authoredOn?.valueDateTime ?? DateTime.utc(0),
  );
  if (t != 0) return t;
  return medicineName(a).compareTo(medicineName(b));
}

/// The medicine's name and form, as ordered, else as taken at home.
String medicineName(MedicineRow m) => m.name;

/// A reference as `Type/id`, whether written relative, absolute or with a
/// version (`…/Type/id/_history/2`).
String? refKey(String? reference) {
  if (reference == null) return null;
  final parts = reference.split('/');
  final at = parts.indexOf('_history');
  final end = at < 0 ? parts.length : at;
  return end >= 2 ? '${parts[end - 2]}/${parts[end - 1]}' : null;
}

/// The stay under way: the patient's encounter in progress (the newest,
/// if several), or null.
Future<({String key, DateTime? start})?> _currentStay(
  FhirStore store,
  String patientId,
) async {
  final stays = [
    for (final e in await _search<Encounter>(store, 'Encounter', {
      'subject': ['Patient/$patientId'],
    }))
      if (e.status.valueString == 'in-progress') e,
  ];
  DateTime? begun(Encounter e) => e.period?.start?.valueDateTime;
  stays.sort(
    (a, b) =>
        (begun(b) ?? DateTime.utc(0)).compareTo(begun(a) ?? DateTime.utc(0)),
  );
  final stay = stays.firstOrNull;
  return stay == null
      ? null
      : (key: 'Encounter/${stay.id?.valueString}', start: begun(stay));
}

extension on ({String key, DateTime? start}) {
  /// A record is of this stay when it names the stay's encounter, or,
  /// naming none, when it happened since the stay began.
  bool holds(List<Reference>? encounters, DateTime? at) {
    final named = [
      for (final e in encounters ?? <Reference>[])
        refKey(e.reference?.valueString),
    ].nonNulls;
    if (named.isNotEmpty) return named.contains(key);
    return at != null && (start == null || !at.isBefore(start!));
  }
}

/// The Notes page's notes (the-tinkering visit-v39/v41): every note of
/// this stay, newest first; with no stay under way, every note. The stay
/// is the patient's encounter in progress (the newest, if several); a note
/// is of it when its context names that encounter, or, naming none, when
/// it was written since the stay began. Hidden: a note superseded or
/// entered in error (document-reference-status), or whose document is
/// entered in error (composition-status: "should not be considered as
/// valid").
final FutureProviderFamily<List<DocumentReference>, String> notesProvider =
    FutureProvider.autoDispose.family<List<DocumentReference>, String>((
      ref,
      id,
    ) async {
      final store = ref.watch(fhirStoreProvider);
      final subject = {
        'subject': ['Patient/$id'],
      };
      final docs = await _search<DocumentReference>(
        store,
        'DocumentReference',
        subject,
      );
      final stay = await _currentStay(store, id);
      bool ofStay(DocumentReference d) =>
          stay == null || stay.holds(d.context?.encounter, noteTime(d)?.at);

      return [
        for (final d in docs)
          if (d.status.valueString == 'current' &&
              d.docStatus?.valueString != 'entered-in-error' &&
              ofStay(d))
            d,
      ]..sort((a, b) {
        // Undated last.
        final x = noteTime(a)?.at;
        final y = noteTime(b)?.at;
        final t = x == null || y == null
            ? (x == null ? 1 : 0) - (y == null ? 1 : 0)
            : y.compareTo(x);
        return t != 0
            ? t
            : (a.id?.valueString ?? '').compareTo(b.id?.valueString ?? '');
      });
    });

/// When a note was written: its date, else the start of the time it
/// covers; `dayOnly` when that is a day with no time. Null when neither is
/// recorded.
({DateTime at, bool dayOnly})? noteTime(DocumentReference d) {
  if (d.date?.valueDateTime case final at?) return (at: at, dayOnly: false);
  final start = d.context?.period?.start;
  final at = start?.valueDateTime;
  if (at == null) return null;
  // A day, month or year with no time ("2026-12-02").
  final dayOnly = !(start!.valueString ?? '').contains('T');
  return (at: at, dayOnly: dayOnly);
}

/// A note's words: the plain text of its attachment in [language] if it
/// has one, else of its first plain-text attachment; with the attachment's
/// language. Null when it has no text to read here (a link elsewhere, a
/// PDF). Base64 may be wrapped over lines (base64Binary allows spaces).
({String text, String? language})? noteText(
  DocumentReference d, {
  String? language,
}) {
  final texts = <({String text, String? language})>[];
  for (final c in d.content) {
    final a = c.attachment;
    final type = (a.contentType?.valueString ?? '').toLowerCase().trim();
    final data = a.data?.valueString;
    if (data == null || !(type.isEmpty || type.startsWith('text/plain'))) {
      continue;
    }
    try {
      texts.add((
        text: utf8.decode(base64.decode(data.replaceAll(RegExp(r'\s'), ''))),
        language: a.language?.valueString,
      ));
    } on FormatException {
      continue;
    }
  }
  String? base(String? tag) => tag?.split(RegExp('[-_]')).first.toLowerCase();
  return texts
          .where((t) => language != null && base(t.language) == base(language))
          .firstOrNull ??
      texts.firstOrNull;
}

/// One procedure as the page shows it: the record, where and who as words,
/// and its note (id and type) when the note is here to open.
typedef ProcedureRow = ({
  Procedure procedure,
  String where,
  String who,
  ({String id, String type})? note,
});

/// The Procedures & surgeries page (the-tinkering visit-v36): one-time
/// events, newest first, split into this stay and earlier. Shown: done,
/// being done, stopped part way, or status unknown (event-status
/// completed, in-progress, stopped, unknown; the page says which of the
/// last three, since unknown may be any status); a procedure planned, not
/// done, on hold or entered in error is not something done to the
/// patient. Its note links even when the note is of another stay.
final FutureProviderFamily<
  ({List<ProcedureRow> stay, List<ProcedureRow> earlier}),
  String
>
proceduresProvider = FutureProvider.autoDispose
    .family<({List<ProcedureRow> stay, List<ProcedureRow> earlier}), String>((
      ref,
      id,
    ) async {
      final store = ref.watch(fhirStoreProvider);
      final found = [
        for (final p in await _search<Procedure>(store, 'Procedure', {
          'subject': ['Patient/$id'],
        }))
          if (const {
            'completed',
            'in-progress',
            'stopped',
            'unknown',
          }.contains(p.status.valueString))
            p,
      ];
      final stay = await _currentStay(store, id);

      // Names of who and where by reference, when the reference has no
      // words of its own.
      final names = <String, String?>{};
      Future<String?> name(Reference? r) async {
        final own = r?.display?.valueString;
        if (own != null && own.isNotEmpty) return own;
        final key = refKey(r?.reference?.valueString);
        if (key == null) return null;
        if (names.containsKey(key)) return names[key];
        final [type, rid] = key.split('/');
        final res = await store.read(resourceType: type, id: rid);
        return names[key] = switch (res) {
          final Location x => x.name?.valueString,
          final Organization x => x.name?.valueString,
          final Practitioner x => _personName(x.name),
          final Patient x => _personName(x.name),
          final RelatedPerson x => _personName(x.name),
          // A role: its person, else the role's own words.
          final PractitionerRole x =>
            await name(x.practitioner) ??
                x.code?.firstOrNull?.display ??
                await name(x.organization),
          final Device x =>
            x.deviceName?.firstOrNull?.name.valueString ?? x.type?.display,
          _ => null,
        };
      }

      final rows = <(ProcedureRow, bool)>[];
      for (final p in found) {
        ({String id, String type})? note;
        for (final r in p.report ?? <Reference>[]) {
          final key = refKey(r.reference?.valueString);
          if (key == null || !key.startsWith('DocumentReference/')) continue;
          final doc = await store.read(
            resourceType: 'DocumentReference',
            id: key.split('/').last,
          );
          if (doc is DocumentReference &&
              doc.status.valueString == 'current' &&
              doc.docStatus?.valueString != 'entered-in-error') {
            note = (
              id: doc.id!.valueString!,
              type: doc.type?.display ?? r.display?.valueString ?? '',
            );
            break;
          }
        }
        final who = [
          for (final f in p.performer ?? <ProcedurePerformer>[])
            await name(f.actor),
        ].nonNulls.where((s) => s.isNotEmpty);
        rows.add((
          (
            procedure: p,
            where: await name(p.location) ?? '',
            who: who.join(', '),
            note: note,
          ),
          stay != null &&
              stay.holds(
                p.encounter == null ? null : [p.encounter!],
                procedureTime(p),
              ),
        ));
      }
      rows.sort((a, b) {
        // Newest first; with no time to place it (an age, words, none),
        // last, by name.
        final x = procedureTime(a.$1.procedure);
        final y = procedureTime(b.$1.procedure);
        if (x != null && y != null) return y.compareTo(x);
        if (x != null || y != null) return x == null ? 1 : -1;
        return (a.$1.procedure.code?.display ?? '').compareTo(
          b.$1.procedure.code?.display ?? '',
        );
      });
      return (
        stay: [
          for (final (r, s) in rows)
            if (s) r,
        ],
        earlier: [
          for (final (r, s) in rows)
            if (!s) r,
        ],
      );
    });

/// A person's name as written: its text, else given and family names.
String? _personName(List<HumanName>? names) {
  final n = names?.firstOrNull;
  if (n == null) return null;
  final text = n.text?.valueString;
  if (text != null && text.isNotEmpty) return text;
  final parts = [
    ...?n.given?.map((g) => g.valueString),
    n.family?.valueString,
  ].nonNulls.where((s) => s.isNotEmpty);
  return parts.isEmpty ? null : parts.join(' ');
}

/// When a procedure was done, as a time to sort by: performedDateTime, or
/// the start (else end) of performedPeriod. Null for an age, a range or
/// words.
DateTime? procedureTime(Procedure p) => switch (p.performedX) {
  final FhirDateTime d => d.valueDateTime,
  final Period d => d.start?.valueDateTime ?? d.end?.valueDateTime,
  _ => null,
};

/// One note by id, for a note link to a note not in the Notes list (of
/// another stay); null when it is not here or not to be shown.
final FutureProviderFamily<DocumentReference?, String> noteProvider =
    FutureProvider.autoDispose.family<DocumentReference?, String>((
      ref,
      id,
    ) async {
      final store = ref.watch(fhirStoreProvider);
      final d = await store.read(resourceType: 'DocumentReference', id: id);
      return d is DocumentReference &&
              d.status.valueString == 'current' &&
              d.docStatus?.valueString != 'entered-in-error'
          ? d
          : null;
    });

/// Which group of the Orders page an order shows under.
enum OrderGroup { care, tests, referrals }

/// An order that is not a medicine: the request, where it has got to (its
/// newest live Task), and the order that replaced it, if one did.
typedef ServiceOrder = ({
  ServiceRequest request,
  OrderGroup group,
  Task? progress,
  ServiceRequest? replacedBy,
});

/// The Orders page (the-tinkering visit-v43, visit-v44): every order, as
/// a place to read them. Care and nursing orders, tests and referrals are
/// ServiceRequests, grouped by category (bumblebee orders.fsh); the diet a
/// NutritionOrder; medicines the Medicines page's own rows (one record,
/// several views). Only orders are read (intent order and its kinds), not
/// plans or proposals; entered-in-error and drafts are not shown.
typedef Orders = ({
  List<ServiceOrder> services,
  List<NutritionOrder> diets,
  Medicines medicines,
});

final FutureProviderFamily<Orders, String> ordersProvider = FutureProvider
    .autoDispose
    .family<Orders, String>((ref, id) async {
      final store = ref.watch(fhirStoreProvider);
      final medicines = ref.watch(medicinesProvider(id).future);
      const shown = {
        'active',
        'on-hold',
        'completed',
        'revoked',
        'unknown',
      };
      const orders = {
        'order',
        'original-order',
        'reflex-order',
        'filler-order',
        'instance-order',
      };
      final requests = [
        for (final r in await _search<ServiceRequest>(
          store,
          'ServiceRequest',
          {
            'subject': ['Patient/$id'],
          },
        ))
          if (shown.contains(r.status.valueString) &&
              orders.contains(r.intent.valueString))
            r,
      ];
      final tasks = await _search<Task>(store, 'Task', {
        'patient': ['Patient/$id'],
      });
      const dead = {'cancelled', 'rejected', 'failed', 'entered-in-error'};
      final progress = <String, Task>{};
      DateTime when(Task t) =>
          t.executionPeriod?.start?.valueDateTime ??
          t.authoredOn?.valueDateTime ??
          t.meta?.lastUpdated?.valueDateTime ??
          DateTime.utc(0);
      for (final t in tasks) {
        if (dead.contains(t.status.valueString)) continue;
        for (final key in {
          for (final r in [...?t.basedOn, ?t.focus])
            ?refKey(r.reference?.valueString),
        }) {
          final had = progress[key];
          if (had == null || when(t).isAfter(when(had))) progress[key] = t;
        }
      }
      final replacedBy = <String, ServiceRequest>{};
      for (final r in requests) {
        for (final old in r.replaces ?? <Reference>[]) {
          final key = refKey(old.reference?.valueString);
          if (key != null) replacedBy[key] = r;
        }
      }
      final diets = [
        for (final n in await _search<NutritionOrder>(
          store,
          'NutritionOrder',
          {
            'patient': ['Patient/$id'],
          },
        ))
          if (shown.contains(n.status.valueString) &&
              orders.contains(n.intent.valueString))
            n,
      ];
      return (
        services: [
          for (final r in requests)
            (
              request: r,
              group: orderGroup(r),
              progress: progress['ServiceRequest/${r.id?.valueString}'],
              replacedBy: replacedBy['ServiceRequest/${r.id?.valueString}'],
            ),
        ],
        diets: diets,
        medicines: await medicines,
      );
    });

/// The group of an order by its category (SNOMED CT, bumblebee
/// orders.fsh): tests, referrals, else care and nursing. A transfer
/// referral (bumblebee-referral) is a referral.
OrderGroup orderGroup(ServiceRequest r) {
  final codes = {
    for (final c in r.category ?? <CodeableConcept>[])
      for (final cd in c.coding ?? <Coding>[])
        if (cd.system?.valueString == 'http://snomed.info/sct')
          cd.code?.valueString,
  };
  if (codes.intersection({'108252007', '363679005', '386053000'}).isNotEmpty) {
    return OrderGroup.tests;
  }
  final referral = (r.meta?.profile ?? []).any(
    (p) => (p.valueString ?? '').endsWith('/bumblebee-referral'),
  );
  if (referral || codes.intersection({'3457005', '410606002'}).isNotEmpty) {
    return OrderGroup.referrals;
  }
  return OrderGroup.care;
}

/// R5 MedicationRequest.statusChanged as an R4 extension, from the
/// cross-version package hl7.fhir.uv.xver-r5.r4 0.1.0
/// (StructureDefinition-ext-R5-MedicationRequest.statusChanged.json, read
/// 2026-12-10; R5 definition, verbatim: "The date (and perhaps time) when
/// the status was changed.").
const statusChangedUrl =
    'http://hl7.org/fhir/5.0/StructureDefinition/extension-MedicationRequest.statusChanged';

/// When the order's status last changed (for a held order, when it was
/// held), or null when not recorded.
FhirDateTime? statusChanged(MedicationRequest o) => [
  for (final e in o.extension_ ?? <FhirExtension>[])
    if (e.url.valueString == statusChangedUrl && e.valueX is FhirDateTime)
      e.valueX! as FhirDateTime,
].firstOrNull;

/// The five core domains of the CMS Accountable Health Communities (AHC)
/// health-related social needs screening tool, in its order.
enum NeedDomain { living, food, transport, utilities, safety }

/// What the answers to one domain say. Null in a [SocialNeed]: answered,
/// but the answers decide nothing (an answer as words only, a safety
/// screen part asked).
enum NeedVerdict { need, noNeed, declined }

/// One domain of the Social needs card: the standing answers, newest first;
/// the active social needs recorded from them; and, for safety, the HITS
/// score.
typedef SocialNeed = ({
  NeedVerdict? verdict,
  List<Observation> answers,
  List<Condition> concerns,
  num? score,
  bool scoreSoFar,
});

/// The Social needs card: each domain asked (one not asked is absent), and
/// the active social needs not drawn from any answer.
typedef SocialNeeds = ({
  Map<NeedDomain, SocialNeed> domains,
  List<Condition> other,
});

/// The core questions of the AHC tool (CMS, "AHC HRSN Screening Tool Core
/// Questions", questions 1–10) by LOINC code (panel 96777-8; codes looked
/// up on tx.fhir.org 2026-12-10).
const Map<String, NeedDomain> _ahcItems = {
  '71802-3': NeedDomain.living,
  '96778-6': NeedDomain.living,
  '88122-7': NeedDomain.food,
  '88123-5': NeedDomain.food,
  '93030-5': NeedDomain.transport,
  '96779-4': NeedDomain.utilities,
  '95618-5': NeedDomain.safety,
  '95617-7': NeedDomain.safety,
  '95616-9': NeedDomain.safety,
  '95615-1': NeedDomain.safety,
  '95614-4': NeedDomain.safety,
};

/// The answers the tool underlines ("If someone chooses the underlined
/// answers, they might have an unmet health-related social need", CMS
/// tool page 3, verbatim, read 2026-12-10), as LOINC answer codes.
/// Question 2 (96778-6) underlines every answer but None of the above.
const Map<String, Set<String>> _ahcPositive = {
  '71802-3': {'LA31994-9', 'LA31995-6'},
  '96778-6': {
    'LA31996-4',
    'LA28580-1',
    'LA31997-2',
    'LA31998-0',
    'LA31999-8',
    'LA32000-4',
    'LA32001-2',
  },
  '88122-7': {'LA28397-0', 'LA6729-3'},
  '88123-5': {'LA28397-0', 'LA6729-3'},
  '93030-5': {'LA33-6'},
  '96779-4': {'LA33-6', 'LA32002-0'},
};

/// The tool's answers it does not underline. Any other answer (another
/// tool's answer list asks some of the same questions) decides nothing.
const Map<String, Set<String>> _ahcNegative = {
  '71802-3': {'LA31993-1'},
  '96778-6': {'LA9-3'},
  '88122-7': {'LA28398-8'},
  '88123-5': {'LA28398-8'},
  '93030-5': {'LA32-8'},
  '96779-4': {'LA32-8'},
};

/// The safety questions (HITS) and each answer's number, Never (1) to
/// Frequently (5); the total is 95614-4. "A score of 11 or more … shows
/// that the person might not be safe" (CMS tool page 5, verbatim, read
/// 2026-12-10).
const Set<String> _hitsItems = {'95618-5', '95617-7', '95616-9', '95615-1'};
const Map<String, int> _hitsPoints = {
  'LA6270-8': 1,
  'LA10066-1': 2,
  'LA10082-8': 3,
  'LA16644-9': 4,
  'LA6482-9': 5,
};
const _hitsNeed = 11;
const _hitsMost = 5;

const _absent = 'http://terminology.hl7.org/CodeSystem/data-absent-reason';

final FutureProviderFamily<SocialNeeds, String> socialNeedsProvider =
    FutureProvider.autoDispose.family<SocialNeeds, String>((ref, id) async {
      final store = ref.watch(fhirStoreProvider);
      final subject = ['Patient/$id'];
      final found = {
        for (final o in await _search<Observation>(store, 'Observation', {
          'subject': subject,
          'code': [_ahcItems.keys.map((c) => 'http://loinc.org|$c').join(',')],
        }))
          // One with neither a value nor a reason for none only groups
          // the answers of a choose-all question (US Core 6.1.0
          // screening-assessment: such an observation "should not have a
          // value", verbatim, read 2026-12-10): not an answer.
          if (_stands(o) && (o.valueX != null || o.dataAbsentReason != null))
            o.id?.valueString: o,
      }.values.toList()..sort(_newestFirst);
      // The newest answers to each question stand: all of them when asked
      // at the same time, as a choose-all-that-apply question records one
      // answer each (US Core 6.1.0 multi-select examples).
      final byItem = <String, List<Observation>>{};
      for (final o in found) {
        final item = _loinc(o.code).where(_ahcItems.containsKey).firstOrNull;
        if (item == null) continue;
        final kept = byItem.putIfAbsent(item, () => []);
        if (kept.isEmpty || _effective(kept.first) == _effective(o)) {
          kept.add(o);
        }
      }
      final concerns = [
        for (final c in await _search<Condition>(store, 'Condition', {
          'subject': subject,
        }))
          if (isSocialNeed(c) &&
              !_ruledOut(c.verificationStatus) &&
              isActiveCondition(c))
            c,
      ]..sort((a, b) => _onset(b).compareTo(_onset(a)));
      final domains = <NeedDomain, SocialNeed>{};
      final linked = <Condition>{};
      for (final domain in NeedDomain.values) {
        final items = {
          for (final MapEntry(:key, :value) in byItem.entries)
            if (_ahcItems[key] == domain) key: value,
        };
        if (items.isEmpty) continue;
        // One screening: the answers given within a day before the
        // domain's newest answer, by the clock, whatever the time zone
        // written. A question last answered before that was not asked
        // this time. (A day is our choice: the tool gives no rule.)
        final newest = items.values
            .map((a) => _effective(a.first))
            .reduce((a, b) => a.isAfter(b) ? a : b);
        items.removeWhere(
          (_, a) => newest.difference(_effective(a.first)) >= _screening,
        );
        // Newest first; asked together, in the tool's order.
        final order = _ahcItems.keys.toList();
        int asked(Observation o) =>
            order.indexOf(_loinc(o.code).firstWhere(order.contains));
        final answers = items.values.expand((a) => a).toList()
          ..sort((a, b) {
            final t = _effective(b).compareTo(_effective(a));
            if (t != 0) return t;
            final q = asked(a).compareTo(asked(b));
            return q != 0 ? q : _newestFirst(a, b);
          });
        final refs = {
          for (final o in answers) 'Observation/${o.id?.valueString}',
        };
        final mine = [
          for (final c in concerns)
            if ((c.evidence ?? []).any(
              (e) => (e.detail ?? []).any(
                (d) => refs.contains(d.reference?.valueString),
              ),
            ))
              c,
        ];
        linked.addAll(mine);
        final (verdict, score, soFar) = domain == NeedDomain.safety
            ? _safety(items)
            : (_verdict(domain, items), null, false);
        domains[domain] = (
          verdict: mine.isNotEmpty ? NeedVerdict.need : verdict,
          answers: answers,
          concerns: mine,
          score: score,
          scoreSoFar: soFar,
        );
      }
      return (
        domains: domains,
        other: [
          for (final c in concerns)
            if (!linked.contains(c)) c,
        ],
      );
    });

/// How far apart the answers of one screening may be.
const _screening = Duration(days: 1);

/// A social need: a Condition with US Core's sdoh category. The Social
/// needs card shows the current ones; Overview does not.
bool isSocialNeed(Condition c) => (c.category ?? []).any(
  (k) => (k.coding ?? []).any(
    (x) =>
        x.code?.valueString == 'sdoh' &&
        x.system?.valueString ==
            'http://hl7.org/fhir/us/core/CodeSystem/us-core-category',
  ),
);

/// The LOINC codes of [c].
Iterable<String> _loinc(CodeableConcept? c) => [
  for (final x in c?.coding ?? <Coding>[])
    if (x.system?.valueString == 'http://loinc.org') ?x.code?.valueString,
];

/// Need when any answer is underlined. No need only when every question
/// of the domain was answered and none with an underlined answer: one
/// left unanswered could be the need. Declined when nothing was answered
/// and the person declined (data-absent-reason asked-declined). Anything
/// else decides nothing.
NeedVerdict? _verdict(NeedDomain domain, Map<String, List<Observation>> items) {
  Set<String> codes(Observation o) => o.valueX is CodeableConcept
      ? _loinc(o.valueX! as CodeableConcept).toSet()
      : const {};
  bool underlined(String item, Observation o) =>
      codes(o).intersection(_ahcPositive[item] ?? const {}).isNotEmpty;
  bool notUnderlined(String item, Observation o) =>
      codes(o).intersection(_ahcNegative[item] ?? const {}).isNotEmpty;
  if (items.entries.any((e) => e.value.any((o) => underlined(e.key, o)))) {
    return NeedVerdict.need;
  }
  final questions = [
    for (final MapEntry(:key, :value) in _ahcItems.entries)
      if (value == domain) key,
  ];
  if (questions.every(
    (q) =>
        (items[q] ?? []).isNotEmpty &&
        items[q]!.every((o) => notUnderlined(q, o)),
  )) {
    return NeedVerdict.noNeed;
  }
  final asked = items.values.expand((a) => a);
  final declined =
      asked.every((o) => o.valueX == null) &&
      asked.any(
        (o) => (o.dataAbsentReason?.coding ?? []).any(
          (c) =>
              c.system?.valueString == _absent &&
              c.code?.valueString == 'asked-declined',
        ),
      );
  return declined ? NeedVerdict.declined : null;
}

/// Safety by the HITS score: the sum of the four answers ("the numerical
/// values for answers to questions 7-10 are added", CMS tool page 5,
/// verbatim, read 2026-12-10); with not all four answered, the total
/// when recorded. Part answered: need once the sum reaches 11; no need when
/// it cannot reach 11 even if every question left were answered
/// Frequently (5). Nothing answered: declined, or nothing decided.
(NeedVerdict?, num?, bool) _safety(Map<String, List<Observation>> items) {
  var sum = 0;
  var scored = 0;
  for (final item in _hitsItems) {
    final value = items[item]?.first.valueX;
    final n = value is CodeableConcept
        ? _loinc(value).map((c) => _hitsPoints[c]).nonNulls.firstOrNull
        : null;
    if (n != null) {
      sum += n;
      scored++;
    }
  }
  final left = _hitsItems.length - scored;
  if (left == 0) {
    return (
      sum >= _hitsNeed ? NeedVerdict.need : NeedVerdict.noNeed,
      sum,
      false,
    );
  }
  // Not all four answered: the total, if one was recorded.
  final total = items['95614-4']?.first;
  final points = switch (total?.valueX) {
    final Quantity q => q.value?.valueNum,
    final FhirInteger i => i.valueNum,
    _ => null,
  };
  if (points != null) {
    return (
      points >= _hitsNeed ? NeedVerdict.need : NeedVerdict.noNeed,
      points,
      false,
    );
  }
  // Part answered: the sum so far.
  if (sum >= _hitsNeed) return (NeedVerdict.need, sum, true);
  if (sum + left * _hitsMost < _hitsNeed) {
    return (NeedVerdict.noNeed, sum, true);
  }
  final asked = items.values.expand((a) => a);
  if (asked.every((o) => o.valueX == null)) {
    return (_verdict(NeedDomain.safety, items), null, false);
  }
  return (null, scored == 0 ? null : sum, true);
}
