import 'dart:async';
import 'dart:convert';

import 'package:fhir_r4/fhir_r4.dart'
    show AllergyIntolerance, CodeableConcept, Coding;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/security/access.dart';
import 'package:scarab/features/chart/allergy_record.dart';
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/features/chart/note_writer.dart';
import 'package:scarab/features/chart/widgets/chart_card.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/providers/store_provider.dart';
import 'package:scarab/shared/widgets/text_menu.dart';

/// The reactions suggested as one is typed, with their SNOMED CT codes:
/// the 31 the International Patient Summary names (hl7.fhir.uv.ips 2.0.1
/// ValueSet-allergy-reaction-uv-ips.json), in its order; names in English
/// from SNOMED CT (tx.fhir.org, 2026-12-28; the-tinkering EVIDENCE.md).
/// Anything else can be typed.
const allergyReactionCodes = {
  'Bronchospasm': '4386001',
  'Conjunctivitis': '9826008',
  'Tight chest': '23924001',
  'Atopic dermatitis': '24079001',
  'Vasculitis': '31996006',
  'Anaphylaxis': '39579001',
  'Angioedema': '41291007',
  'Eczema': '43116000',
  'Cough': '49727002',
  'Edema of larynx': '51599000',
  'Diarrhea': '62315008',
  'Rhinitis': '70076002',
  'Stevens-Johnson syndrome': '73442001',
  'Sneezing': '76067001',
  'Seizure': '91175000',
  'Urticaria': '126485001',
  'Dry eyes': '162290004',
  'Asthma': '195967001',
  'Wheal': '247472004',
  'Dyspnea': '267036007',
  'Papular eruption': '271757001',
  'Bullous eruption': '271759003',
  'Eruption': '271807003',
  'Cardiorespiratory arrest': '410430005',
  'Itching of skin': '418363000',
  'Vomiting': '422400008',
  'Nausea': '422587007',
  'Cardiac arrhythmia': '698247007',
  'Drug reaction with eosinophilia and systemic symptoms': '702809001',
  'Lyell syndrome': '768962006',
  'Hyperemia of eye': '781682005',
};

/// [words] with Arabic digits, both sets, written 0 to 9.
String _latinDigits(String words) => String.fromCharCodes([
  for (final c in words.runes)
    if (c >= 0x660 && c <= 0x669)
      c - 0x660 + 0x30
    else if (c >= 0x6F0 && c <= 0x6F9)
      c - 0x6F0 + 0x30
    else
      c,
]);

/// A reaction suggested, and what was typed before it in the box.
typedef _Suggestion = ({String lead, String name});

/// Where a half-filled allergy form is kept between sign-ins: on this
/// device only, for one patient and the person signed in, never among the
/// records. A phone that locks (its screen turned off is enough) closes the
/// chart, and what was typed went with it.
///
/// Calls land in the order they are made, so a form deleted is not written
/// again by a write made before.
abstract interface class AllergyKeep {
  Future<void> write(String json);

  /// What was kept and when it was last typed; null when nothing is.
  Future<({String json, DateTime typedAt})?> read();
  Future<void> delete();
}

/// The allergy form's name among the store's unsaved forms.
const allergyFormKind = 'allergy';

/// [AllergyKeep] in the store: encrypted, this person's alone, never synced
/// ([FhirStore.saveUnsaved]).
class _StoreKeep implements AllergyKeep {
  const _StoreKeep(this.store, this.patientId);

  final FhirStore store;
  final String patientId;

  static const String _kind = allergyFormKind;
  static const _type = 'AllergyIntolerance';

  @override
  Future<void> write(String json) => store.saveUnsaved(
    patientId: patientId,
    kind: _kind,
    resourceType: _type,
    json: jsonDecode(json) as Map<String, dynamic>,
  );

  @override
  Future<({String json, DateTime typedAt})?> read() async {
    final kept = await store.readUnsaved(
      patientId: patientId,
      kind: _kind,
      resourceType: _type,
    );
    return kept == null
        ? null
        : (json: jsonEncode(kept.json), typedAt: kept.typedAt);
  }

  @override
  Future<void> delete() =>
      store.deleteUnsaved(patientId: patientId, kind: _kind);
}

/// Where the chart of one patient keeps a half-filled allergy form; null
/// for a person who may not record one. Asking the store for them would be
/// refused, and logged, each time they opened a chart.
// The family's type is not exported by Riverpod 3.
// ignore: specify_nonobvious_property_types
final allergyKeepProvider = Provider.family<AllergyKeep?, String>(
  (ref, patientId) {
    final store = ref.watch(fhirStoreProvider);
    return store.allows(Interaction.create, 'AllergyIntolerance')
        ? _StoreKeep(store, patientId)
        : null;
  },
);

/// What is typed in the allergy form, kept while the form is hidden.
class AllergyDraft extends ChangeNotifier {
  AllergyDraft({
    this.held,
    this.status = '',
    this.clock = DateTime.now,
  }) {
    final a = held;
    if (a != null) {
      substance.text = allergySubstance(a);
      final reaction = a.reaction?.firstOrNull;
      reactions.addAll([
        for (final m in reaction?.manifestation ?? <CodeableConcept>[])
          reactionWords(m),
      ]);
      if (reaction != null && reactionHoldsMore(reaction)) {
        staying.addAll(reactions);
      }
      severity = reaction?.severity?.valueString;
      when.text = allergyWhen(a)?.trim() ?? '';
      who = whoSaidOf(a.asserter);
      final sure = {
        for (final c in a.verificationStatus?.coding ?? <Coding>[])
          c.code?.valueString,
      };
      // Another status ("presumed"), or none, is neither of the two.
      confirmed = sure.contains('confirmed')
          ? true
          : sure.contains('unconfirmed')
          ? false
          : null;
    }
    _start = _snapshot;
    _had = hasReaction;
    _name = substance.text;
    _whenWas = when.text.trim();
    reaction.addListener(_typed);
    substance.addListener(_named);
    when.addListener(_whenTyped);
  }

  /// The form as [toJson] wrote it, last typed at [typedAt]; null when it
  /// cannot be read.
  ///
  /// The allergy being changed comes back as it was when the form opened,
  /// so a change made since by somebody else still refuses the save.
  ///
  /// Words for when typed on an earlier day come back with that day beside
  /// them, as a save then would have written them ("yesterday (entered Dec
  /// 30, 2026)"): whoever types on sees what they are counted from.
  static AllergyDraft? restored(
    String json,
    DateTime typedAt,
    AppLocalizations l, {
    DateTime Function() clock = DateTime.now,
  }) {
    AllergyDraft? d;
    try {
      final kept = jsonDecode(json) as Map<String, dynamic>;
      final held = kept['held'] as Map<String, dynamic>?;
      final made = d = AllergyDraft(
        held: held == null ? null : AllergyIntolerance.fromJson(held),
        clock: clock,
      );
      made
        ..reactions.clear()
        ..reactions.addAll((kept['reactions'] as List).cast<String>())
        ..severity = kept['severity'] as String?
        ..who = WhoSaid.values.asNameMap()[kept['who']]
        ..confirmed = kept['confirmed'] as bool?
        ..substance.text = kept['substance'] as String
        ..reaction.text = kept['reaction'] as String
        ..when.text = kept['when'] as String
        .._had = made.hasReaction
        ..restoredAt = typedAt;
      final at = switch (kept['whenAt']) {
        final String at => DateTime.parse(at).toLocal(),
        _ => null,
      };
      if (at != null && !DateUtils.isSameDay(at, clock())) {
        made.when.text = made._whenSaved(l, at) ?? '';
      }
      made.whenAt = at;
      return made;
    } on Object {
      d?.dispose();
      return null;
    }
  }

  /// The form as typed, for [restored].
  String toJson() => jsonEncode({
    'held': held?.toJson(),
    'substance': substance.text,
    'reactions': reactions,
    'reaction': reaction.text,
    'severity': severity,
    'when': when.text,
    'whenAt': whenAt?.toIso8601String(),
    'who': who?.name,
    'confirmed': confirmed,
  });

  final DateTime Function() clock;

  /// When a form brought back was last typed in; null for one begun since
  /// the chart was opened, and once it is typed in again.
  DateTime? restoredAt;

  /// When the words for when were typed: "yesterday" is counted from then,
  /// not from a save days later.
  DateTime? whenAt;
  String _whenWas = '';

  void _whenTyped() {
    // A space at the end, which keyboards add, is no new word.
    final words = when.text.trim();
    if (words == _whenWas) return;
    _whenWas = words;
    whenAt = clock();
  }

  /// The allergy being changed, as it was when the form opened; null for a
  /// new one.
  final AllergyIntolerance? held;

  String? get heldId => held?.id?.valueString;

  final substance = TextEditingController();
  final reaction = TextEditingController();
  final when = TextEditingController();
  final reactions = <String>[];

  /// The recorded signs that cannot be removed here ([reactionHoldsMore]).
  final staying = <String>{};

  /// As last picked; it counts only while there is a reaction
  /// ([severityNow]).
  String? severity;
  WhoSaid? who;
  bool? confirmed = false;

  /// Said beside the buttons.
  String status;

  /// Said under the substance; null when nothing is wrong with it.
  String? substanceError;

  /// Whether "Discard this allergy?" is asked.
  bool asking = false;
  bool busy = false;

  late final String _start;

  String get _snapshot => jsonEncode([
    substance.text.trim(),
    reactions,
    reaction.text.trim(),
    severityNow,
    when.text.trim(),
    who?.name,
    confirmed,
  ]);

  /// Whether anything was entered or changed.
  bool get dirty => _snapshot != _start;

  /// Whether there is a reaction for a severity to belong to: one added,
  /// or one typed, which a save adds.
  bool get hasReaction =>
      reactions.isNotEmpty || _parts(reaction.text).isNotEmpty;

  /// The severity, while there is a reaction for it to belong to. One
  /// typed, cleared and typed again keeps it.
  String? get severityNow => hasReaction ? severity : null;

  bool _had = false;

  /// The substance as last heard: the box also tells of a moved cursor.
  String _name = '';

  void _typed() {
    // Rebuilt only when it changes what can be picked.
    if (hasReaction == _had) return;
    _had = hasReaction;
    notifyListeners();
  }

  void _named() {
    if (substance.text == _name) return;
    _name = substance.text;
    if (substanceError == null && status.isEmpty) return;
    // "Egg saved." is not said of the next one being typed.
    substanceError = null;
    status = '';
    notifyListeners();
  }

  void set(void Function() change) {
    change();
    notifyListeners();
  }

  static Iterable<String> _parts(String typed) =>
      typed.split(RegExp('[,،]')).map((s) => s.trim()).where((s) => s != '');

  /// Adds what is typed in the reactions box, several apart by commas.
  void addTyped() {
    for (final typed in _parts(reaction.text)) {
      final name =
          allergyReactionCodes.keys
              .where((r) => r.toLowerCase() == typed.toLowerCase())
              .firstOrNull ??
          typed;
      if (!reactions.any((r) => r.toLowerCase() == name.toLowerCase())) {
        reactions.add(name);
      }
    }
    reaction.clear();
    _had = hasReaction;
    notifyListeners();
  }

  void remove(String name) {
    reactions.remove(name);
    _had = hasReaction;
    // A severity is the reaction's: without one it has nothing to say.
    if (!hasReaction) severity = null;
    notifyListeners();
  }

  /// The entry as saved. Words for when with no year in them are given
  /// the day they were written: "8 years ago" says nothing later without
  /// it.
  AllergyEntry entry(AppLocalizations l, DateTime now) => AllergyEntry(
    substance: substance.text.trim(),
    reactions: [
      for (final r in reactions) (text: r, snomed: allergyReactionCodes[r]),
    ],
    severity: severityNow,
    when: _whenSaved(l, whenAt ?? now),
    who: who,
    whoWords: who == null ? null : l.allergyWhoName(who!.name),
    confirmed: confirmed,
  );

  /// The words for when as saved, typed on the day of [at].
  String? _whenSaved(AppLocalizations l, DateTime at) {
    final written = when.text.trim();
    // A year in Arabic digits is a year: a date in them alone is saved as
    // a date.
    final plain = _latinDigits(written);
    final typed = RegExp(r'^\d{4}(-\d{2}(-\d{2})?)?$').hasMatch(plain)
        ? plain
        : written;
    // Compared as written: words left alone are saved as recorded.
    final kept = held != null && written == (allergyWhen(held!)?.trim() ?? '');
    return typed.isEmpty
        ? null
        : kept
        ? written
        : RegExp(r'(19|20)\d\d').hasMatch(plain)
        ? typed
        : l.allergyWhenEntered(typed, clinicalDay(l).format(at));
  }

  @override
  void dispose() {
    substance.dispose();
    reaction.dispose();
    when.dispose();
    super.dispose();
  }
}

/// The chart's one allergy form: whether one is started, whether it is
/// shown in the dock, and what the last save came to.
class AllergyDesk extends ChangeNotifier {
  AllergyDesk({this.keep, this.pause = const Duration(milliseconds: 800)});

  /// Keeps what is typed, as it is typed; null keeps nothing.
  final AllergyKeep? keep;

  /// How long typing must stop before it is kept: the note's own pause.
  final Duration pause;

  AllergyDraft? draft;
  bool shown = false;

  /// What the last save came to, for the page to say; [saves] counts them.
  String said = '';
  int saves = 0;
  var _gone = false;

  /// Started and put aside.
  bool get held => draft != null && !shown;

  /// Whether the chart can be left without asking: nothing is started, or
  /// only a form brought back and not touched since, which stays kept.
  bool get mayLeave {
    final now = draft;
    return now == null || (now.restoredAt != null && !now.asking && !now.busy);
  }

  Timer? _due;

  /// The form as last handed to [keep], and the draft it is of.
  String? _keptJson;
  AllergyDraft? _keptOf;

  /// What to do once the form kept has been looked for: a form opened
  /// before that would be taken from under the person typing in it, or
  /// would take the place of the one kept.
  void Function()? _next;
  var _looking = false;

  /// Brings back the form this person left half-filled in this chart, put
  /// aside: the strip under the banner says so. [words] gives the app's
  /// language once it is back.
  Future<void> restore(AppLocalizations Function() words) async {
    final keep = this.keep;
    if (keep == null) return;
    _looking = true;
    ({String json, DateTime typedAt})? kept;
    try {
      kept = await keep.read();
    } on Object {
      kept = null;
    }
    _looking = false;
    if (_gone) return;
    final back = kept == null
        ? null
        : AllergyDraft.restored(kept.json, kept.typedAt, words());
    if (back != null) {
      _keptOf = back;
      _keptJson = back.toJson();
      _put(back);
      shown = false;
      notifyListeners();
    }
    _next?.call();
    _next = null;
  }

  void _typed() {
    final now = draft;
    // Being saved: a write now could land after the save and bring the
    // form back.
    if (now == null || keep == null || now.busy) return;
    // Told of a moved cursor, or of a question asked, too.
    if (_keptOf == now ? now.toJson() == _keptJson : !now.dirty) return;
    if (now.restoredAt != null) {
      now.restoredAt = null;
      notifyListeners();
    }
    _due?.cancel();
    _due = Timer(pause, _keepNow);
  }

  /// Keeps now what was typed a moment ago: the app is leaving the screen,
  /// which locks it, and the store may be closed before the chart is.
  void keepNow() {
    if (_due != null) _keepNow();
  }

  /// Keeps what is typed, unless it is kept already.
  void keepLatest() {
    final now = draft;
    if (now == null || keep == null) return;
    final behind = now.dirty && (_keptOf != now || now.toJson() != _keptJson);
    if (_due != null || behind) _keepNow();
  }

  void _keepNow() {
    _due?.cancel();
    _due = null;
    final now = draft;
    final keep = this.keep;
    if (now == null || keep == null) return;
    if (!now.dirty) return _drop();
    final json = now.toJson();
    _keptOf = now;
    _keptJson = json;
    unawaited(
      keep.write(json).catchError((Object _) {
        // Not held: the next change, or closing the chart, tries again.
        if (_keptJson == json) _keptJson = null;
      }),
    );
  }

  /// Forgets the form kept, if one is.
  void _drop() {
    _due?.cancel();
    _due = null;
    if (_keptOf == null) return;
    _keptOf = null;
    _keptJson = null;
    // One that fails leaves the form kept: it is offered again.
    unawaited(keep!.delete().catchError((Object _) {}));
  }

  /// [from] is in the record: what was kept of it is not wanted again, even
  /// with the chart closed while it was being saved.
  void recorded(AllergyDraft from) {
    if (_keptOf == from) _drop();
  }

  void _listen(AllergyDraft d, {required bool on}) {
    for (final part in <Listenable>[d, d.substance, d.reaction, d.when]) {
      on ? part.addListener(_typed) : part.removeListener(_typed);
    }
  }

  /// Opens the form for [allergy], or for a new one. One already started
  /// is never dropped without asking.
  void open([AllergyIntolerance? allergy]) {
    if (_looking) {
      _next = () => open(allergy);
      return;
    }
    final now = draft;
    if (now != null) {
      shown = true;
      final same = now.heldId == allergy?.id?.valueString;
      if (now.busy || (same && now.dirty)) {
        notifyListeners();
        return;
      }
      // With nothing typed it opens anew, from the record as it is now.
      if (now.dirty) {
        now.set(() => now.asking = true);
        notifyListeners();
        return;
      }
    }
    _put(AllergyDraft(held: allergy));
  }

  /// Whether the form is changing the allergy [id], which is then not
  /// retired under it: the form is shown and says to finish first.
  bool holds(String id, String finishFirst) {
    final now = draft;
    if (now == null || now.heldId != id) return false;
    if (!now.dirty && !now.busy) {
      close();
      return false;
    }
    shown = true;
    now.set(() => now.status = finishFirst);
    notifyListeners();
    return true;
  }

  /// The note takes the dock. What was typed here is kept; a form with
  /// nothing typed is closed.
  void toNote() {
    final now = draft;
    if (now == null) return;
    if (now.dirty || now.busy) {
      shown = false;
      notifyListeners();
    } else {
      close();
    }
  }

  void resume() {
    shown = draft != null;
    notifyListeners();
  }

  /// Closes the form, or asks first when something was typed.
  void cancel() {
    final now = draft;
    if (now == null || now.busy) return;
    if (!now.dirty) return close();
    shown = true;
    now.set(() => now.asking = true);
    notifyListeners();
  }

  void close() => _put(null);

  /// [from] was saved: [words] say so. With [again], the form opens empty.
  void saved(AllergyDraft from, String words, {required bool again}) {
    if (_gone || draft != from) return;
    said = words;
    saves++;
    final wasShown = shown;
    _put(again ? AllergyDraft(status: words) : null);
    if (again && !wasShown) close();
  }

  void _put(AllergyDraft? next) {
    final old = draft;
    if (old != null) _listen(old, on: false);
    if (_keptOf != next) _drop();
    draft = next;
    if (next != null) _listen(next, on: true);
    shown = next != null;
    notifyListeners();
    // The form showing it is still built until the next frame.
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
  }

  @override
  void notifyListeners() {
    if (!_gone) super.notifyListeners();
  }

  @override
  void dispose() {
    // A lock closes the chart: what is typed and not yet kept is kept now.
    final now = draft;
    if (now != null && !now.busy) keepLatest();
    _due?.cancel();
    _gone = true;
    if (now != null) _listen(now, on: false);
    now?.dispose();
    draft = null;
    super.dispose();
  }
}

/// The form that adds an allergy or changes one (the-tinkering
/// allergies-v1), docked where the note is. Only the substance is asked
/// for: a patient often cannot say the reaction, how bad it was or when,
/// and the page then says each is not recorded.
class AllergyForm extends ConsumerStatefulWidget {
  const AllergyForm({
    required this.patientId,
    required this.desk,
    required this.draft,
    required this.onNote,
    super.key,
  });

  final String patientId;
  final AllergyDesk desk;
  final AllergyDraft draft;

  /// Shows the note in this form's place.
  final VoidCallback onNote;

  @override
  ConsumerState<AllergyForm> createState() => _AllergyFormState();
}

class _AllergyFormState extends ConsumerState<AllergyForm> {
  final _substance = FocusNode();
  final _reaction = FocusNode();
  final _when = FocusNode();
  final _keep = FocusNode();

  /// Carries the fields between the form's two layouts: built anew, the
  /// box being typed in would lose the keyboard as the keyboard, coming
  /// up, changes the layout.
  final GlobalKey _fields = GlobalKey();

  AllergyDraft get _d => widget.draft;

  @override
  void initState() {
    super.initState();
    _d.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_d.asking) {
        _keep.requestFocus();
      } else {
        (_d.held == null ? _substance : _reaction).requestFocus();
      }
    });
  }

  var _asked = false;

  void _changed() {
    if (!mounted) return;
    setState(() {});
    if (_d.asking && !_asked) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _keep.requestFocus();
      });
    }
    _asked = _d.asking;
  }

  @override
  void dispose() {
    _d.removeListener(_changed);
    for (final f in [_substance, _reaction, _when, _keep]) {
      f.dispose();
    }
    super.dispose();
  }

  Future<void> _save({bool again = false}) async {
    final l = context.l10n;
    final d = _d;
    final desk = widget.desk;
    if (d.busy) return;
    d.addTyped();
    if (d.substance.text.trim().isEmpty) {
      d.set(() {
        d
          ..substanceError = l.allergyNeedSubstance
          ..status = '';
      });
      _substance.requestFocus();
      return;
    }
    final now = DateTime.now();
    final entry = d.entry(l, now);
    final name = entry.substance;
    // Kept before the save, which forgets it if it goes through.
    desk.keepLatest();
    d.set(() {
      d
        ..busy = true
        ..status = '';
    });
    AllergyRecord? before;
    var wrong = '';
    try {
      final store = ref.read(fhirStoreProvider);
      final person = ref.read(noteAuthorProvider);
      final patient = ref.read(chartPatientProvider(widget.patientId)).value;
      if (person == null || patient == null) {
        throw StateError('nobody signed in, or no patient');
      }
      before = await writeAllergies(
        store: store,
        patient: patient,
        person: person,
        noneKnownNote: l.allergyNoteNoneEnded,
        form: (patientId: widget.patientId, kind: allergyFormKind),
        // The allergy as it was opened, not as read now: a change made
        // since by somebody else refuses the save (AllergySave.readAt).
        change: (w, _) =>
            d.held == null ? w.add(now, entry) : w.change(now, d.held!, entry),
      );
    } on AllergyRefused catch (e) {
      wrong = switch (e.why) {
        AllergyRefusal.alreadyListed => l.allergyAlreadyForm(name),
        _ when d.held != null => l.allergyFormChanged,
        _ => l.allergyMsgChanged,
      };
      if (e.why == AllergyRefusal.alreadyListed) {
        // Only while the form is there to show it.
        if (desk.draft == d) d.substanceError = wrong;
        wrong = '';
      }
    } on Object {
      wrong = l.allergyMsgNotSaved;
    }
    if (before != null) desk.recorded(d);
    if (desk.draft != d) return;
    d.set(() {
      d
        ..busy = false
        ..status = wrong;
    });
    if (before == null) {
      if (mounted && d.substanceError != null) _substance.requestFocus();
      return;
    }
    desk.saved(
      d,
      [
        if (d.held == null)
          l.allergyMsgSaved(name)
        else
          l.allergyMsgEdited(name),
        if (before.noneKnown.isNotEmpty) l.allergyMsgNoneGone,
      ].join(' '),
      again: again,
    );
  }

  void _today() {
    if (_d.when.text.trim().isNotEmpty) {
      // Not written over: it is chosen, to type over.
      _when.requestFocus();
      _d.when.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _d.when.text.length,
      );
      return;
    }
    final n = DateTime.now();
    String two(int x) => x.toString().padLeft(2, '0');
    _d.when.text = '${n.year}-${two(n.month)}-${two(n.day)}';
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final d = _d;
    final adding = d.held == null;
    final open = !d.busy;
    // The substance of an entry stays as recorded. An entry from elsewhere
    // with none recorded can be given one.
    final named = !adding && allergySubstance(d.held!).trim().isNotEmpty;

    Widget field(String label, Widget child, {String? hint}) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Semantics(
        container: true,
        label: label,
        explicitChildNodes: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Text(
                label,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 4),
            child,
            if (hint != null) Text(hint, style: chartMuted(context)),
          ],
        ),
      ),
    );

    // A box with its button beside it, or under it at large text, where
    // "Aujourd'hui" would leave the box no room on a phone.
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    Widget beside(Widget box, Widget button) => large
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [box, const SizedBox(height: 4), button],
          )
        : Row(
            children: [
              Expanded(child: box),
              const SizedBox(width: 8),
              button,
            ],
          );

    Widget chips<T>(
      Map<T, String> options,
      T? picked,
      ValueChanged<T?>? onPick, {
      bool clears = true,
    }) => Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final MapEntry(:key, :value) in options.entries)
          ChoiceChip(
            label: Text(value),
            selected: picked == key,
            onSelected: onPick == null
                ? null
                : (on) {
                    if (on || clears) onPick(on ? key : null);
                  },
          ),
      ],
    );

    final head = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 8, 0),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                adding ? l.allergyAdd : l.allergyChangeTitle,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ),
          Flexible(
            child: TextButton.icon(
              onPressed: widget.onNote,
              icon: const Icon(Icons.edit),
              label: Text(l.writeNote),
            ),
          ),
        ],
      ),
    );

    final fields = Padding(
      key: _fields,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('allergy-substance'),
            autofillHints: null,
            contextMenuBuilder: scarabTextMenu,
            controller: d.substance,
            focusNode: _substance,
            enabled: open,
            readOnly: named,
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => _reaction.requestFocus(),
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: l.allergySubstanceLabel,
              helperText: named
                  ? l.allergySubstanceWrong
                  : l.allergySubstanceHint,
              helperMaxLines: 4,
              errorText: d.substanceError,
              errorMaxLines: 4,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (d.reactions.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final r in d.reactions)
                          InputChip(
                            label: Text(r),
                            deleteButtonTooltipMessage: l.allergyReactionRemove(
                              r,
                            ),
                            onDeleted: open && !d.staying.contains(r)
                                ? () {
                                    d.remove(r);
                                    _reaction.requestFocus();
                                  }
                                : null,
                          ),
                      ],
                    ),
                  ),
                if (d.staying.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      l.allergyReactionsStay,
                      style: chartMuted(context),
                    ),
                  ),
                beside(
                  _reactionBox(l, open),
                  Semantics(
                    label: l.allergyReactionAddLabel,
                    excludeSemantics: true,
                    button: true,
                    enabled: open,
                    onTap: open ? _addReaction : null,
                    child: OutlinedButton(
                      onPressed: open ? _addReaction : null,
                      child: Text(l.allergyReactionAdd),
                    ),
                  ),
                ),
              ],
            ),
          ),
          field(
            l.allergySeverityLabel,
            chips<String>(
              {
                for (final s in allergySeverities) s: l.allergySeverityName(s),
              },
              d.severityNow,
              open && d.hasReaction ? (v) => d.set(() => d.severity = v) : null,
            ),
            hint: d.hasReaction ? null : l.allergySeverityNeeds,
          ),
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: beside(
              TextField(
                key: const ValueKey('allergy-when'),
                autofillHints: null,
                contextMenuBuilder: scarabTextMenu,
                controller: d.when,
                focusNode: _when,
                enabled: open,
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  labelText: l.allergyFactWhen,
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  hintText: l.allergyWhenExamples,
                ),
              ),
              OutlinedButton(
                onPressed: open ? _today : null,
                child: Text(l.allergyToday),
              ),
            ),
          ),
          field(
            l.allergyFactWho,
            chips<WhoSaid>(
              {for (final w in WhoSaid.values) w: l.allergyWhoName(w.name)},
              d.who,
              open ? (v) => d.set(() => d.who = v) : null,
            ),
          ),
          field(
            l.allergyFactSure,
            chips<bool>(
              {
                false: l.allergySureName('unconfirmed'),
                true: l.allergySureName('confirmed'),
              },
              d.confirmed,
              open ? (v) => d.set(() => d.confirmed = v) : null,
              // One of the two always stays.
              clears: false,
            ),
          ),
        ],
      ),
    );

    final words = d.asking
        ? l.allergyDiscardAsk
        : d.status.isEmpty && d.restoredAt != null
        ? l.allergyRestored(dayAndTime(l, d.restoredAt!))
        : d.status;
    final foot = Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            liveRegion: true,
            child: words.isEmpty
                ? const SizedBox.shrink()
                : Text(
                    words,
                    key: const ValueKey('allergy-form-status'),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
          ),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 4,
            children: d.asking
                ? [
                    OutlinedButton(
                      focusNode: _keep,
                      onPressed: () => d.set(() => d.asking = false),
                      child: Text(l.allergyKeepEditing),
                    ),
                    FilledButton(
                      onPressed: widget.desk.close,
                      child: Text(l.allergyDiscard),
                    ),
                  ]
                : [
                    OutlinedButton(
                      onPressed: open ? widget.desk.cancel : null,
                      child: Text(l.cancel),
                    ),
                    if (adding)
                      OutlinedButton(
                        onPressed: open
                            ? () => unawaited(_save(again: true))
                            : null,
                        child: Text(l.allergySaveAgain),
                      ),
                    FilledButton(
                      onPressed: open ? () => unawaited(_save()) : null,
                      child: Text(l.allergySave),
                    ),
                  ],
          ),
        ],
      ),
    );

    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: l.allergyFormLabel,
      child: Material(
        color: scheme.surfaceContainerLow,
        child: LayoutBuilder(
          // Where the title and the buttons would leave the fields little
          // room (large text, or the keyboard up on a phone), all of it
          // scrolls together.
          builder: (context, box) =>
              box.maxHeight < MediaQuery.textScalerOf(context).scale(340)
              ? SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [head, fields, foot],
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    head,
                    Expanded(child: SingleChildScrollView(child: fields)),
                    const Divider(height: 1),
                    foot,
                  ],
                ),
        ),
      ),
    );
  }

  /// The keys that move through the suggestions (RawAutocomplete's
  /// shortcuts).
  static final Set<LogicalKeyboardKey> _moves = {
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.pageDown,
    LogicalKeyboardKey.pageUp,
  };

  /// Whether a suggestion was moved to with the arrow keys since the last
  /// typing: Enter then picks it.
  var _arrowed = false;

  KeyEventResult _reactionKey(FocusNode _, KeyEvent event) {
    if (_moves.contains(event.logicalKey)) _arrowed = true;
    return KeyEventResult.ignored;
  }

  void _addReaction() {
    _arrowed = false;
    _d.addTyped();
    _reaction.requestFocus();
  }

  Widget _reactionBox(
    AppLocalizations l,
    bool open,
  ) => Autocomplete<_Suggestion>(
    textEditingController: _d.reaction,
    focusNode: _reaction,
    optionsViewOpenDirection: OptionsViewOpenDirection.mostSpace,
    optionsBuilder: (typed) {
      final at = typed.text.lastIndexOf(RegExp('[,،]')) + 1;
      final lead = typed.text.substring(0, at);
      final want = typed.text.substring(at).trim().toLowerCase();
      if (want.isEmpty) return const [];
      final left = allergyReactionCodes.keys.where(
        (r) => !_d.reactions.contains(r) && r.toLowerCase().contains(want),
      );
      // Names that start with what is typed come first.
      return [
        for (final starts in [true, false])
          for (final name in left)
            if (name.toLowerCase().startsWith(want) == starts)
              (lead: lead, name: name),
      ];
    },
    displayStringForOption: (s) => s.name,
    // Picking one adds it at once, with what was typed before it: the
    // picked name has just taken the box's place for all of it.
    onSelected: (s) {
      final d = _d;
      d.reaction.text = '${s.lead}${s.name}';
      // Once the picking is over: until then the box does not look for
      // suggestions again (RawAutocomplete _selecting), and the old ones
      // would come back over the emptied box.
      scheduleMicrotask(() {
        if (mounted && _d == d) _addReaction();
      });
    },
    fieldViewBuilder: (context, controller, focus, pick) => Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _reactionKey,
      child: TextField(
        key: const ValueKey('allergy-reaction'),
        autofillHints: null,
        contextMenuBuilder: scarabTextMenu,
        controller: controller,
        focusNode: focus,
        enabled: open,
        onChanged: (_) => _arrowed = false,
        // Enter adds the words typed, never the first suggestion, unless the
        // arrow keys chose one: "eruption" must not become "Bullous
        // eruption".
        onSubmitted: (_) {
          if (_arrowed) pick();
          if (_d.reaction.text.trim().isNotEmpty) _addReaction();
        },
        decoration: InputDecoration(
          border: const OutlineInputBorder(),
          labelText: l.allergyReactionsLabel,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          hintText: l.allergyReactionsHint,
        ),
      ),
    ),
  );
}
