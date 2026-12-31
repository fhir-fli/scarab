import 'dart:async';
import 'dart:convert';

import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/fhir/store_watch.dart';
import 'package:scarab/core/security/access.dart';
import 'package:scarab/core/security/person_id.dart';
import 'package:scarab/features/chart/allergy_record.dart';
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/features/chart/note_writer.dart';
import 'package:scarab/features/chart/screens/chart_screen.dart';
import 'package:scarab/features/chart/widgets/allergy_form.dart';
import 'package:scarab/features/chart/widgets/chart_banner.dart';
import 'package:scarab/features/chart/widgets/chart_card.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/providers/store_provider.dart';
import 'package:scarab/shared/widgets/text_menu.dart';

/// When an allergy's entry was last changed, and the name of who changed
/// it: null when nobody is recorded as saving that version (a sync
/// brought it in), or their staff record is not on this phone.
typedef AllergyChange = ({DateTime? at, String? who});

/// What the Allergies page shows of one patient: the record, the names of
/// the people its records point to without naming, and each allergy's
/// last change.
class AllergyPage {
  const AllergyPage({
    required this.record,
    required this.names,
    required this.changed,
  });

  final AllergyRecord record;

  /// A person's name by the address a reference gives (`Type/id`), for a
  /// reference that carries no name of its own.
  final Map<String, String> names;

  /// The last change to each allergy, by the allergy's id; none for an
  /// allergy never changed since it was recorded.
  final Map<String, AllergyChange> changed;
}

/// A patient's allergy record with what the page says beside it,
/// following the store.
final StoreWatchFamily<AllergyPage, String> allergyPageProvider =
    watchStoreFamily<AllergyPage, String>(
      (reading, id) => readAllergyPage(reading.store, id),
    );

/// Reads what the Allergies page shows of [patientId] from [store].
Future<AllergyPage> readAllergyPage(FhirStore store, String patientId) async {
  final record = await readAllergyRecord(store, patientId);
  final all = [
    ...record.active,
    ...record.oneKind,
    ...record.noneKnown,
    ...record.notActive,
  ];
  final names = <String, String>{};
  final asked = <String>{};
  Future<String?> person(String key) async {
    if (names.containsKey(key) || !asked.add(key)) return names[key];
    final [type, id] = key.split('/');
    // Only a record that can hold a person's name, that this person may
    // read, under an id a record can have: a reference to anything else
    // is left unnamed, and never asked for.
    if (!_people.contains(type) ||
        !_recordId.hasMatch(id) ||
        !store.allows(Interaction.read, type)) {
      return null;
    }
    final Resource? found;
    try {
      found = await store.read(resourceType: type, id: id);
    } on Object {
      // A name that cannot be read does not take the allergies with it.
      return null;
    }
    final name = switch (found) {
      final Practitioner x => personNameOf(x.name),
      final Patient x => personNameOf(x.name),
      final RelatedPerson x => personNameOf(x.name),
      final PractitionerRole x => switch (refKey(
        x.practitioner?.reference?.valueString,
      )) {
        final String p => await person(p),
        null => null,
      },
      _ => null,
    };
    if (name != null && name.isNotEmpty) names[key] = name;
    return names[key];
  }

  Future<void> named(Reference? r) async {
    if ((r?.display?.valueString?.trim() ?? '').isNotEmpty) return;
    final key = refKey(r?.reference?.valueString);
    if (key != null && key.split('/').length == 2) await person(key);
  }

  final changed = <String, AllergyChange>{};
  for (final a in all) {
    await named(a.recorder);
    if (whoSaidOf(a.asserter) == WhoSaid.healthWorker) await named(a.asserter);
    for (final n in a.note ?? <Annotation>[]) {
      await named(n.authorReference);
    }
    final id = a.id?.valueString;
    if (id == null) continue;
    final versions = (await store.history(
      resourceType: 'AllergyIntolerance',
      id: id,
    )).whereType<AllergyIntolerance>().toList();
    final at = lastAllergyChange(versions);
    if (at == null) continue;
    final savers = await store.savers(
      resourceType: 'AllergyIntolerance',
      id: id,
    );
    // The name is read from the person's own staff record: the id is not
    // a name, and is never shown. A person whose account took a staff
    // record held under another id (session.dart, _practitionerFor) is
    // not found this way, and is not named.
    final saver = savers[at.meta?.versionId?.valueString];
    final who = saver == null || !saver.startsWith('urn:uuid:')
        ? null
        : await person('Practitioner/${PersonId.practitionerId(saver)}');
    changed[id] = (at: at.meta?.lastUpdated?.valueDateTime, who: who);
  }
  return AllergyPage(record: record, names: names, changed: changed);
}

/// The records that can hold a person's name.
const _people = {
  'Practitioner',
  'PractitionerRole',
  'Patient',
  'RelatedPerson',
};

/// An id a record can have (hl7.fhir.r4b.core 4.3.0, datatypes, id:
/// `[A-Za-z0-9\-\.]{1,64}`).
final _recordId = RegExp(r'^[A-Za-z0-9\-.]{1,64}$');

/// Of an allergy's [versions], oldest first: the last one that changed
/// what the allergy says. A version that only changed its status (no
/// longer active, entered in error, active again) is not it: the note
/// that change wrote says who and when. Null when no version changed
/// what the first one said.
AllergyIntolerance? lastAllergyChange(List<AllergyIntolerance> versions) {
  bool error(AllergyIntolerance a) => (a.verificationStatus?.coding ?? []).any(
    (c) => c.code?.valueString == 'entered-in-error',
  );
  String says(AllergyIntolerance a, {required bool sure}) {
    final json = a.toJson()
      ..remove('meta')
      ..remove('clinicalStatus')
      ..remove('note');
    // Marking an entry entered in error replaces how sure it was.
    if (!sure) json.remove('verificationStatus');
    return jsonEncode(json);
  }

  for (var i = versions.length - 1; i > 0; i--) {
    final sure = !error(versions[i]) && !error(versions[i - 1]);
    if (says(versions[i], sure: sure) != says(versions[i - 1], sure: sure)) {
      return versions[i];
    }
  }
  return null;
}

/// Whether [a], not in force, can be made active again: it was made
/// inactive or resolved, not refuted or entered in error, and it is an
/// allergy, not a record that none is known ([AllergyWriter.activeAgain]).
bool canReviveAllergy(AllergyIntolerance a) =>
    !allergyInForce(a) &&
    !_verified(a, const {'refuted', 'entered-in-error'}) &&
    !isNoKnownAllergy(a) &&
    !isNoKnownOfOneKind(a);

bool _verified(AllergyIntolerance a, Set<String> codes) =>
    (a.verificationStatus?.coding ?? []).any(
      (c) => codes.contains(c.code?.valueString),
    );

/// The card is wide enough for five facts across (the-tinkering
/// allergies-v1: `@container (min-width:560px)`).
const _wide = 560.0;

/// The fact labels' column when facts are one under another
/// (allergies-v1 `.alf dt`, 118 px).
const _labelWidth = 118.0;

/// The Allergies page (the-tinkering allergies-v1, accepted 2026-12-28):
/// what the record says and who last confirmed it; each allergy with its
/// facts; entries no longer active, folded. Nothing is deleted: an entry
/// is marked no longer active or entered in error, with a reason. Adding
/// one and changing one open the form ([AllergyDesk]), docked beside or
/// under the page.
@RoutePage()
class AllergiesScreen extends ConsumerStatefulWidget {
  const AllergiesScreen({
    @PathParam.inherit('patientId') required this.patientId,
    super.key,
  });

  final String patientId;

  @override
  ConsumerState<AllergiesScreen> createState() => _AllergiesScreenState();
}

class _AllergiesScreenState extends ConsumerState<AllergiesScreen> {
  /// What the last action came to, said under the status.
  var _msg = '';
  var _busy = false;

  /// Whether "Why could you not ask?" is open.
  var _asking = false;
  final _cantOther = TextEditingController();

  /// The allergy being retired, and how; null when no question is open.
  ({String id, bool error})? _q;
  var _qReason = '';
  final _qOther = TextEditingController();

  /// Whether the entries not active are shown.
  var _open = false;

  /// The status card's first button, and each row's first: where the
  /// keyboard's focus goes after an action.
  final _statusFocus = FocusNode();
  final _rowFocus = <String, FocusNode>{};

  /// The chart's allergy form, and the saves of it already said here.
  AllergyDesk? _desk;
  var _saves = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final desk = ChartNav.maybeOf(context)?.allergies;
    if (desk == _desk) return;
    _desk?.removeListener(_formSaved);
    _desk = desk?..addListener(_formSaved);
    _saves = desk?.saves ?? 0;
  }

  void _formSaved() {
    final desk = _desk;
    if (desk == null || desk.saves == _saves) return;
    _saves = desk.saves;
    if (mounted) setState(() => _asking = false);
    _say(desk.said);
    if (desk.draft == null) _focus(_statusFocus);
  }

  @override
  void dispose() {
    _desk?.removeListener(_formSaved);
    _cantOther.dispose();
    _qOther.dispose();
    _statusFocus.dispose();
    for (final f in _rowFocus.values) {
      f.dispose();
    }
    super.dispose();
  }

  String get _pid => widget.patientId;

  void _say(String words) {
    if (mounted) setState(() => _msg = words);
  }

  void _focus(FocusNode? node) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && node != null && node.context != null) node.requestFocus();
    });
  }

  /// Runs [change], one at a time. A refusal or a failed save is said,
  /// and nothing is changed. True when it went through.
  Future<bool> _guard(
    Future<void> Function() change, {
    String? already,
  }) async {
    if (_busy) return false;
    final l = context.l10n;
    setState(() => _busy = true);
    try {
      await change();
      return true;
    } on AllergyRefused catch (e) {
      _say(
        e.why == AllergyRefusal.alreadyListed && already != null
            ? already
            : l.allergyMsgChanged,
      );
      return false;
    } on Object {
      _say(l.allergyMsgNotSaved);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Saves what [change] makes of the record as it is stored now, read
  /// again: the screen may be behind a sync. Returns the record as it was.
  Future<AllergyRecord> _save(
    AppLocalizations l,
    AllergySave Function(AllergyWriter writer, AllergyRecord record) change,
  ) async {
    final store = ref.read(fhirStoreProvider);
    final person = ref.read(noteAuthorProvider);
    final patient = ref.read(chartPatientProvider(_pid)).value;
    if (person == null || patient == null) {
      throw StateError('nobody signed in, or no patient');
    }
    return writeAllergies(
      store: store,
      patient: patient,
      person: person,
      noneKnownNote: l.allergyNoteNoneEnded,
      change: change,
    );
  }

  /// The record of [id] among [records] as read now; refused when it is
  /// no longer there.
  static AllergyIntolerance _held(
    Iterable<AllergyIntolerance> records,
    String id,
  ) => records.firstWhere(
    (a) => a.id?.valueString == id,
    orElse: () => throw const AllergyRefused(AllergyRefusal.notNow),
  );

  Future<void> _confirm() async {
    final l = context.l10n;
    final now = DateTime.now();
    if (await _guard(() => _save(l, (w, _) => w.confirm(now))) && mounted) {
      _say(l.allergyMsgConfirmed(dayAndTime(l, now)));
    }
  }

  Future<void> _noneKnown() async {
    final l = context.l10n;
    final now = DateTime.now();
    if (await _guard(() => _save(l, (w, _) => w.noneKnown(now))) && mounted) {
      setState(() => _asking = false);
      _say(l.allergyMsgNone);
      _focus(_statusFocus);
    }
  }

  /// Marks every no-known-allergy record in force entered in error, one
  /// save each: this app writes one, and more come only from elsewhere.
  Future<void> _noneKnownError() async {
    final l = context.l10n;
    final went = await _guard(() async {
      final store = ref.read(fhirStoreProvider);
      final first = await readAllergyRecord(store, _pid);
      if (first.noneKnown.isEmpty) {
        throw const AllergyRefused(AllergyRefusal.notNow);
      }
      for (final a in first.noneKnown) {
        final id = a.id?.valueString ?? '';
        await _save(
          l,
          (w, r) => w.enteredInError(
            DateTime.now(),
            _held(r.noneKnown, id),
            l.allergyNoteNoneError,
          ),
        );
      }
    });
    if (went && mounted) {
      _say(l.allergyMsgNoneError);
      _focus(_statusFocus);
    }
  }

  Future<void> _couldNotAsk(String why) async {
    final l = context.l10n;
    final words = why.trim();
    if (words.isEmpty) return;
    final now = DateTime.now();
    if (await _guard(() => _save(l, (w, _) => w.couldNotAsk(now, words))) &&
        mounted) {
      _cantOther.clear();
      setState(() => _asking = false);
      _say(l.allergyMsgCant);
      _focus(_statusFocus);
    }
  }

  void _ask(String id, {required bool error}) {
    final l = context.l10n;
    if (_desk?.holds(id, l.allergyFormFirst) ?? false) return;
    // A reason half typed for another entry is not thrown away; one typed
    // for an entry that is gone (a sync, or another save) has no question
    // left to finish.
    final record = ref.read(allergyPageProvider(_pid)).value?.record;
    final open =
        _q != null &&
        [
          ...?record?.active,
          ...?record?.oneKind,
        ].any((a) => a.id?.valueString == _q!.id);
    if (open && _q!.id != id && _qOther.text.trim().isNotEmpty) {
      _say(l.allergyMsgFinishFirst);
      return;
    }
    _qOther.clear();
    setState(() {
      _msg = '';
      _qReason = '';
      _q = (id: id, error: error);
    });
  }

  void _cancelAsk() {
    final id = _q?.id;
    _qOther.clear();
    setState(() {
      _q = null;
      _msg = '';
    });
    _focus(_rowFocus[id]);
  }

  /// The reason as saved: the one picked, then what was typed.
  String get _reason => [
    _qReason,
    _qOther.text.trim(),
  ].where((s) => s.isNotEmpty).join(': ');

  Future<void> _end(String name) async {
    final l = context.l10n;
    final q = _q;
    final why = _reason;
    if (q == null || why.isEmpty) return;
    if (_desk?.holds(q.id, l.allergyFormFirst) ?? false) return;
    final now = DateTime.now();
    AllergyRecord? before;
    final went = await _guard(() async {
      before = await _save(l, (w, r) {
        final held = _held([...r.active, ...r.oneKind], q.id);
        return q.error
            ? w.enteredInError(now, held, l.allergyNoteError(why))
            : w.noLongerActive(now, held, l.allergyNoteInactive(why));
      });
    });
    if (!went || !mounted) return;
    // The last allergy retired: the record no longer says anybody asked.
    final last =
        before != null &&
        before!.active.length == 1 &&
        before!.active.single.id?.valueString == q.id;
    _qOther.clear();
    setState(() => _q = null);
    _say(
      [
        if (q.error) l.allergyMsgError(name) else l.allergyMsgInactive(name),
        if (last) l.allergyMsgNowNotAsked,
      ].join(' '),
    );
    _focus(_statusFocus);
  }

  Future<void> _revive(String id, String name) async {
    final l = context.l10n;
    final now = DateTime.now();
    AllergyRecord? before;
    final went = await _guard(
      () async {
        before = await _save(
          l,
          (w, r) => w.activeAgain(
            now,
            _held(r.notActive, id),
            note: l.allergyNoteActiveAgain,
          ),
        );
      },
      already: l.allergyMsgAlready(name),
    );
    if (!went || !mounted) return;
    _say(
      [
        l.allergyMsgActiveAgain(name),
        if (before?.noneKnown.isNotEmpty ?? false) l.allergyMsgNoneGone,
      ].join(' '),
    );
    _focus(_statusFocus);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final page = ref.watch(allergyPageProvider(_pid));
    final store = ref.watch(fhirStoreProvider);
    // Only a person who may write both records gets the buttons: an
    // allergy's own record, and the list beside it (access.dart: of the
    // roles, the clinician).
    final writes =
        ref.watch(noteAuthorProvider) != null &&
        [
          for (final type in const ['AllergyIntolerance', 'List'])
            for (final i in const [Interaction.create, Interaction.update])
              store.allows(i, type),
        ].every((ok) => ok);
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: Semantics(
            header: true,
            child: Text(
              l.sectionAllergies,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
        ),
        // A read that failed says so, and is not left looking as if it
        // were still being read: a failed read is tried again, and stays
        // marked as loading meanwhile.
        if (page.hasError)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(l.loadFailed('${page.error}')),
          )
        else if (page.value case final p?)
          ..._cards(context, p, writes: writes)
        else
          const LinearProgressIndicator(),
      ],
    );
  }

  List<Widget> _cards(
    BuildContext context,
    AllergyPage page, {
    required bool writes,
  }) {
    final l = context.l10n;
    final record = page.record;
    final off = record.notActive;
    // The question's entry is gone (a sync, or another save): so is the
    // question.
    final q = _q;
    final rows = [...record.active, ...record.oneKind];
    // The record that says none is known, as recorded: who recorded it,
    // when, and what was written on it. What can be done to it is on the
    // status card.
    final none = record.noneKnown;
    final asked = q != null && rows.any((a) => a.id?.valueString == q.id)
        ? q
        : null;

    Widget row(AllergyIntolerance a) {
      final id = a.id?.valueString ?? '';
      final name = allergyName(l, a);
      return _AllergyTile(
        allergy: a,
        name: name,
        page: page,
        writes: writes && !isNoKnownAllergy(a),
        busy: _busy,
        focus: _rowFocus.putIfAbsent(id, FocusNode.new),
        onChange: _desk == null ? null : () => _desk!.open(a),
        onInactive: () => _ask(id, error: false),
        onError: () => _ask(id, error: true),
        onRevive: () => _revive(id, name),
        question: asked?.id != id
            ? null
            : _Question(
                key: ValueKey('ask-$id-${asked!.error}'),
                label: asked.error
                    ? l.allergyEnteredInError
                    : l.allergyNoLongerActive,
                question: asked.error
                    ? l.allergyWhyError(name)
                    : l.allergyWhyInactive(name),
                reasons: asked.error
                    ? [l.allergyWhyWrongPatient, l.allergyWhyWrongSubstance]
                    : [l.allergyWhyTolerated, l.allergyWhyTested],
                picked: _qReason,
                onPick: (w) =>
                    setState(() => _qReason = _qReason == w ? '' : w),
                other: _qOther,
                onTyped: () => setState(() {}),
                onCancel: _cancelAsk,
                ok: asked.error ? l.allergyMarkError : l.allergyMarkInactive,
                onOk: _reason.isEmpty || _busy ? null : () => _end(name),
              ),
      );
    }

    return [
      Semantics(
        container: true,
        label: l.allergyStatusLabel,
        child: Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Status(
                record: record,
                writes: writes,
                busy: _busy,
                focus: _statusFocus,
                onAdd: _desk?.open,
                onConfirm: _confirm,
                onNone: _noneKnown,
                onNoneError: _noneKnownError,
                onCant: () => setState(() {
                  _asking = true;
                  _msg = '';
                }),
              ),
              if (_asking && writes)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: _Question(
                    key: const ValueKey('ask-cant'),
                    label: l.allergiesCouldNot,
                    question: l.allergyWhyCant,
                    reasons: [
                      l.allergyCantUnconscious,
                      l.allergyCantLanguage,
                      l.allergyCantTime,
                    ],
                    // A reason picked here is the whole answer: it saves.
                    onPick: _busy ? null : _couldNotAsk,
                    other: _cantOther,
                    onTyped: () => setState(() {}),
                    onCancel: () {
                      _cantOther.clear();
                      setState(() => _asking = false);
                      _focus(_statusFocus);
                    },
                    ok: l.allergySave,
                    onOk: _cantOther.text.trim().isEmpty || _busy
                        ? null
                        : () => _couldNotAsk(_cantOther.text),
                  ),
                ),
              // Said to a screen reader as it changes.
              Semantics(
                liveRegion: true,
                child: _msg.isEmpty
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        child: Text(
                          _msg,
                          key: const ValueKey('allergy-msg'),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
      ChartCard(
        title: record.active.isEmpty
            ? l.allergiesActive
            : l.allergiesActiveCount(record.active.length),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (record.active.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Text(
                  switch (record.state) {
                    AllergyState.noneKnown => l.allergiesEmptyNone,
                    AllergyState.couldNotAsk => l.allergiesEmptyCant,
                    _ => l.allergiesEmptyNotAsked,
                  },
                  style: chartMuted(context),
                ),
              ),
            // "No known food allergy" and its like follow the allergies:
            // shown as recorded, never counted as an allergy.
            for (final a in [...rows, ...none]) row(a),
            if (off.isNotEmpty) ...[
              Semantics(
                button: true,
                expanded: _open,
                child: Material(
                  color: chartBand(context),
                  child: InkWell(
                    onTap: () => setState(() => _open = !_open),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                l.allergiesNotActive(off.length),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              _open ? Icons.expand_less : Icons.expand_more,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (_open)
                for (final a in off) row(a),
            ],
          ],
        ),
      ),
    ];
  }
}

/// What the record says, who last confirmed it, and what can be recorded
/// about the asking.
class _Status extends StatelessWidget {
  const _Status({
    required this.record,
    required this.writes,
    required this.busy,
    required this.focus,
    required this.onAdd,
    required this.onConfirm,
    required this.onNone,
    required this.onNoneError,
    required this.onCant,
  });

  final AllergyRecord record;
  final bool writes;
  final bool busy;
  final FocusNode focus;
  final VoidCallback? onAdd;
  final VoidCallback onConfirm;
  final VoidCallback onNone;
  final VoidCallback onNoneError;
  final VoidCallback onCant;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final why = record.couldNotAskWhy?.trim() ?? '';
    final asked = allergyAskedWords(l, record);
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          switch (record.state) {
            AllergyState.listed => l.allergyCount(record.active.length),
            AllergyState.noneKnown => l.allergiesNoneKnown,
            AllergyState.couldNotAsk =>
              why.isEmpty
                  ? l.allergiesCouldNot
                  : l.allergiesCouldNotAskWhy(why),
            AllergyState.notAsked => l.allergiesNotAskedYet,
          },
          key: const ValueKey('allergy-state'),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        if (asked != null)
          Text(
            asked,
            key: const ValueKey('allergy-asked'),
            style: chartMuted(context).copyWith(fontSize: 14),
          ),
      ],
    );
    // With an allergy or none known on record there is something to
    // confirm; with neither, the asking itself is what is recorded.
    final held = record.active.isNotEmpty || record.noneKnown.isNotEmpty;
    final buttons = !writes
        ? null
        : Wrap(
            spacing: 8,
            runSpacing: 8,
            children: held
                ? [
                    FilledButton(
                      focusNode: focus,
                      onPressed: busy ? null : onConfirm,
                      child: Text(l.allergiesConfirmNothingNew),
                    ),
                    OutlinedButton(
                      onPressed: busy ? null : onAdd,
                      child: Text(l.allergyAdd),
                    ),
                    if (record.active.isEmpty)
                      OutlinedButton(
                        onPressed: busy ? null : onNoneError,
                        child: Text(l.allergyEnteredInError),
                      ),
                  ]
                : [
                    FilledButton(
                      focusNode: focus,
                      onPressed: busy ? null : onAdd,
                      child: Text(l.allergyAdd),
                    ),
                    OutlinedButton(
                      onPressed: busy ? null : onNone,
                      child: Text(l.allergiesNoneKnown),
                    ),
                    // A list from elsewhere that says none are known
                    // is not written over with "could not ask".
                    if (record.state != AllergyState.noneKnown)
                      OutlinedButton(
                        onPressed: busy ? null : onCant,
                        child: Text(l.allergiesCouldNot),
                      ),
                  ],
          );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: LayoutBuilder(
        builder: (context, box) => box.maxWidth >= _wide
            ? Row(
                children: [
                  Expanded(child: words),
                  if (buttons != null) ...[
                    const SizedBox(width: 16),
                    Flexible(child: buttons),
                  ],
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  words,
                  if (buttons != null) ...[
                    const SizedBox(height: 8),
                    buttons,
                  ],
                ],
              ),
      ),
    );
  }
}

/// A question asked before a change is saved: reasons to pick from, a box
/// for another, Cancel and the button that saves.
class _Question extends StatelessWidget {
  const _Question({
    required this.label,
    required this.question,
    required this.reasons,
    required this.onPick,
    required this.other,
    required this.onTyped,
    required this.onCancel,
    required this.ok,
    required this.onOk,
    this.picked,
    super.key,
  });

  final String label;
  final String question;
  final List<String> reasons;

  /// The reason picked, where one stays picked until the save; null where
  /// picking a reason saves it.
  final String? picked;
  final ValueChanged<String>? onPick;
  final TextEditingController other;
  final VoidCallback onTyped;
  final VoidCallback onCancel;
  final String ok;
  final VoidCallback? onOk;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    return _ShownWhole(
      child: Semantics(
        container: true,
        label: label,
        child: Container(
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                question,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final (i, r) in reasons.indexed)
                    if (picked == null)
                      ActionChip(
                        autofocus: i == 0,
                        label: Text(r),
                        onPressed: onPick == null ? null : () => onPick!(r),
                      )
                    else
                      FilterChip(
                        autofocus: i == 0,
                        label: Text(r),
                        selected: picked == r,
                        onSelected: onPick == null ? null : (_) => onPick!(r),
                      ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: other,
                autofillHints: null,
                contextMenuBuilder: scarabTextMenu,
                onChanged: (_) => onTyped(),
                onSubmitted: (_) => onOk?.call(),
                minLines: 1,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: l.allergyOtherReason,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.end,
                  children: [
                    OutlinedButton(onPressed: onCancel, child: Text(l.cancel)),
                    FilledButton(onPressed: onOk, child: Text(ok)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Scrolls the page, when [child] opens, until all of [child] is on the
/// screen; where it is taller than the screen, its top. On a phone the
/// question under an allergy otherwise opens below the screen's edge.
class _ShownWhole extends StatefulWidget {
  const _ShownWhole({required this.child});

  final Widget child;

  @override
  State<_ShownWhole> createState() => _ShownWholeState();
}

class _ShownWholeState extends State<_ShownWhole> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      for (final policy in [
        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ]) {
        if (!mounted) return;
        await Scrollable.ensureVisible(context, alignmentPolicy: policy);
      }
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// One entry: the substance, what can be done to it, the notes written on
/// it, its facts, and the question when it is being retired.
class _AllergyTile extends StatelessWidget {
  const _AllergyTile({
    required this.allergy,
    required this.name,
    required this.page,
    required this.writes,
    required this.busy,
    required this.focus,
    required this.onChange,
    required this.onInactive,
    required this.onError,
    required this.onRevive,
    required this.question,
  });

  final AllergyIntolerance allergy;
  final String name;
  final AllergyPage page;
  final bool writes;

  /// A save is under way: the buttons stay, and wait.
  final bool busy;
  final FocusNode focus;

  /// Opens the form with this allergy.
  final VoidCallback? onChange;
  final VoidCallback onInactive;
  final VoidCallback onError;
  final VoidCallback onRevive;
  final Widget? question;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final a = allergy;
    final inForce = allergyInForce(a);
    final muted = chartMuted(context);

    Widget action(
      String words,
      String spoken,
      VoidCallback onTap, {
      FocusNode? node,
    }) => Semantics(
      label: spoken,
      excludeSemantics: true,
      button: true,
      enabled: !busy,
      onTap: busy ? null : onTap,
      child: TextButton(
        focusNode: node,
        onPressed: busy ? null : onTap,
        child: Text(words),
      ),
    );

    // "No known food allergy" is not an allergy with a reaction to change.
    final allergyInIt = inForce && !isNoKnownOfOneKind(a);
    final changes = allergyInIt && canChangeAllergy(a);
    final actions = !writes
        ? const <Widget>[]
        : inForce
        ? [
            if (changes && onChange != null)
              action(l.allergyChange, l.allergyChangeFor(name), onChange!),
            action(
              l.allergyNoLongerActive,
              l.allergyInactiveFor(name),
              onInactive,
              node: focus,
            ),
            action(l.allergyEnteredInError, l.allergyErrorFor(name), onError),
          ]
        : canReviveAllergy(a)
        ? [
            action(
              l.allergyMakeActiveAgain,
              l.allergyActiveAgainFor(name),
              onRevive,
              node: focus,
            ),
          ]
        : const <Widget>[];

    final tag = inForce
        ? null
        : _verified(a, const {'entered-in-error'})
        ? l.allergyEnteredInError
        : _verified(a, const {'refuted'})
        ? l.allergyTagRefuted
        : (a.clinicalStatus?.coding ?? []).any(
            (c) => c.code?.valueString == 'resolved',
          )
        ? l.allergyTagResolved
        : l.allergyNoLongerActive;

    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Semantics(
                header: true,
                child: Text(
                  name,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: inForce ? null : scheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (actions.isNotEmpty) Wrap(children: actions),
            ],
          ),
          if (tag != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Container(
                margin: const EdgeInsets.only(top: 2, bottom: 4),
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(
                  border: Border.all(color: scheme.onSurface, width: 1.5),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  tag,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          // Every note on the record, as written: why it was retired, who
          // made it active again, and what came with a record from
          // elsewhere.
          for (final n in a.note ?? <Annotation>[])
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                _noteWords(l, n),
                style: muted.copyWith(fontSize: 14),
              ),
            ),
          _Facts(allergy: a, page: page),
          if (writes && allergyInIt && !changes)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(l.allergyCannotChange, style: muted),
            ),
          ?question,
        ],
      ),
    );
  }

  /// A note with when it was written and by whom, where recorded.
  String _noteWords(AppLocalizations l, Annotation n) {
    final when = writtenTime(l, n.time);
    final who =
        n.authorString?.valueString?.trim().nonEmpty ??
        _name(page, n.authorReference);
    return [
      n.text.valueString?.trim() ?? '',
      if (when.isNotEmpty && who != null)
        l.allergyByWho(when, who)
      else if (when.isNotEmpty)
        when
      else
        ?who,
    ].where((s) => s.isNotEmpty).join(' · ');
  }
}

extension on String {
  String? get nonEmpty => isEmpty ? null : this;
}

/// The name [r] gives, else the name read for the record it points to.
String? _name(AllergyPage page, Reference? r) =>
    r?.display?.valueString?.trim().nonEmpty ??
    page.names[refKey(r?.reference?.valueString)];

/// What a reaction holds beyond its signs, severity, onset and
/// description (a record from elsewhere): the substance that caused it,
/// how the patient met it, and each note, as written.
List<String> _reactionMore(
  AppLocalizations l,
  AllergyIntoleranceReaction r,
) => [
  if (r.substance case final s? when reactionWords(s).isNotEmpty)
    l.allergyReactionTo(reactionWords(s)),
  if (r.exposureRoute case final s? when reactionWords(s).isNotEmpty)
    l.allergyReactionRoute(reactionWords(s)),
  for (final n in r.note ?? <Annotation>[]) n.text.valueString?.trim() ?? '',
].where((s) => s.isNotEmpty).toList();

/// The facts of one entry, name beside value; five across where the card
/// is wide, with who recorded it on a line of its own.
class _Facts extends StatelessWidget {
  const _Facts({required this.allergy, required this.page});

  final AllergyIntolerance allergy;
  final AllergyPage page;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final a = allergy;
    final muted = chartMuted(context);
    final none = Text(
      l.allergyNotRecorded,
      style: muted.copyWith(fontSize: 14.5, fontStyle: FontStyle.italic),
    );
    // Null when nobody recorded it: the caller says so in words.
    Widget? value(String? words, {bool strong = false}) =>
        words == null || words.isEmpty
        ? null
        : Text(
            words,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: strong ? FontWeight.w700 : null,
            ),
          );
    Widget label(String words) => Text(
      words,
      style: muted.copyWith(fontSize: 12.5, fontWeight: FontWeight.w600),
    );

    // Who recorded it and when; then its last change.
    final at = a.recordedDate?.valueDateTime == null
        ? ''
        : writtenTime(l, a.recordedDate);
    final by = _name(page, a.recorder);
    final change = page.changed[a.id?.valueString];
    final changedAt = change?.at == null ? '' : dayAndTime(l, change!.at!);
    final recorded = [
      if (at.isNotEmpty && by != null)
        l.allergyByWho(at, by)
      else if (at.isNotEmpty)
        at
      else
        ?by,
      if (changedAt.isNotEmpty && change?.who == null)
        l.allergyChangedAt(changedAt)
      else if (changedAt.isNotEmpty)
        l.allergyChangedBy(changedAt, change!.who!),
    ].join('; ');

    // A record that none is known has no reaction to tell of.
    final plain = isNoKnownAllergy(a) || isNoKnownOfOneKind(a);
    final reactions = a.reaction ?? <AllergyIntoleranceReaction>[];
    // One reaction: its signs, and its severity beside them. Several (a
    // record from elsewhere): each on its own line with its own severity.
    final one = reactions.length == 1 ? reactions.single : null;
    // Several reactions with no words in any of them say nothing: the
    // reaction is then not recorded, like one that is absent.
    final each = [
      for (final r in reactions)
        for (final line in [
          ...allergyReactionLines(l, r),
          ..._reactionMore(l, r),
        ])
          ?value(line),
    ];
    final severity = one?.severity?.valueString?.trim() ?? '';
    final sure = [
      for (final c in a.verificationStatus?.coding ?? <Coding>[])
        ?c.code?.valueString,
    ].firstOrNull;
    final who = whoSaidOf(a.asserter);
    final said = _name(page, a.asserter) ?? '';
    final kind = [
      for (final c in a.category ?? <AllergyIntoleranceCategory>[])
        ?c.valueString,
    ];
    final type = a.type?.valueString?.trim() ?? '';
    final risk = a.criticality?.valueString?.trim() ?? '';
    final last = writtenTime(l, a.lastOccurrence);

    final main = plain
        ? const <(String, Widget?)>[]
        : <(String, Widget?)>[
            (
              l.allergyFactReaction,
              reactions.length > 1
                  ? each.isEmpty
                        ? null
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: each,
                          )
                  : value(
                      one == null
                          ? null
                          : [
                              one.manifestation
                                  .map(reactionWords)
                                  .where((w) => w.isNotEmpty)
                                  .join(l.listComma),
                              one.description?.valueString?.trim() ?? '',
                              writtenTime(l, one.onset),
                              ..._reactionMore(l, one),
                            ].where((s) => s.isNotEmpty).join(' · '),
                    ),
            ),
            if (reactions.length <= 1)
              (
                l.allergyFactSeverity,
                value(
                  severity.isEmpty
                      ? null
                      : l.allergySeverityName(severity).nonEmpty ?? severity,
                  strong: true,
                ),
              ),
            (l.allergyFactWhen, value(allergyWhenWords(l, a))),
            (
              l.allergyFactWho,
              value(
                who == null
                    ? said
                    // The words on the record, or the name read for
                    // the person it points to, beside which kind of
                    // person: never the kind alone when more is held.
                    : who != WhoSaid.patient &&
                          said.isNotEmpty &&
                          said != l.allergyWhoName(who.name)
                    ? '${l.allergyWhoName(who.name)} · $said'
                    : l.allergyWhoName(who.name),
              ),
            ),
            (
              l.allergyFactSure,
              value(
                sure == null
                    ? null
                    : l.allergySureName(sure.replaceAll('-', '_')).nonEmpty ??
                          sure,
              ),
            ),
          ];
    // Shown when recorded: this app does not ask for them, and a record
    // from elsewhere may carry them.
    final more = <(String, Widget?)>[
      if (risk.isNotEmpty)
        (
          l.allergyFactCriticality,
          value(
            l.allergyCriticalityName(risk.replaceAll('-', '_')).nonEmpty ??
                risk,
            strong: risk == 'high',
          ),
        ),
      if (last.isNotEmpty) (l.allergyFactLast, value(last)),
      if (kind.isNotEmpty)
        (
          l.allergyFactKind,
          value(
            kind
                .map((k) => l.allergyKindName(k).nonEmpty ?? k)
                .join(l.listComma),
          ),
        ),
      if (type.isNotEmpty)
        (l.allergyFactType, value(l.allergyTypeName(type).nonEmpty ?? type)),
      (l.allergyFactRecorded, value(recorded)),
    ];

    Widget beside((String, Widget?) f) => Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: _labelWidth, child: label(f.$1)),
          const SizedBox(width: 10),
          Expanded(child: f.$2 ?? none),
        ],
      ),
    );
    // Down a narrow screen every fact is a row of its own, so the facts
    // nobody recorded are named together on one line: each is still said
    // to be not recorded (allergies-v1), in a line and not a row apiece.
    Widget rows(List<(String, Widget?)> facts) {
      final blank = [
        for (final f in facts)
          // "Not recorded: Recorded" would say nothing.
          if (f.$2 == null && f.$1 == l.allergyFactRecorded)
            l.allergyFactRecordedBy
          else if (f.$2 == null)
            f.$1,
      ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final f in facts)
            if (f.$2 != null) beside(f),
          if (blank.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                l.allergyNotRecordedOf(blank.join(l.listComma)),
                style: muted.copyWith(
                  fontSize: 14.5,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: LayoutBuilder(
        builder: (context, box) => box.maxWidth < _wide
            ? rows([...main, ...more])
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (main.isNotEmpty)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final (i, f) in main.indexed) ...[
                          if (i > 0) const SizedBox(width: 16),
                          Expanded(
                            // allergies-v1: 2fr 1fr 1.3fr 1.2fr 1.6fr, the
                            // reaction widest.
                            flex: main.length == 5
                                ? const [20, 10, 13, 12, 16][i]
                                : const [20, 13, 12, 16][i],
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [label(f.$1), f.$2 ?? none],
                            ),
                          ),
                        ],
                      ],
                    ),
                  for (final f in more) beside(f),
                ],
              ),
      ),
    );
  }
}
