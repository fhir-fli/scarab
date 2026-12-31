import 'dart:async';
import 'dart:convert' show jsonEncode;

import 'package:fhir_r4/fhir_r4.dart' show DocumentReference, Patient, Resource;
import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:flutter_quill/flutter_quill.dart'
    show
        Attribute,
        ChangeSource,
        Document,
        FlutterQuillLocalizations,
        QuillController,
        QuillEditor,
        QuillEditorConfig,
        QuillSimpleToolbar,
        QuillSimpleToolbarButtonOptions,
        QuillSimpleToolbarConfig,
        QuillToolbarFontFamilyButtonOptions,
        QuillToolbarLinkStyleButtonOptions;
import 'package:flutter_quill/quill_delta.dart' show Delta, Operation;
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/fhir/note_xhtml.dart'
    show
        noteCopiedKey,
        noteFormatKept,
        noteLinkAllowed,
        noteOpsKept,
        notePlainText,
        noteTextAllowed,
        noteWebLink;
import 'package:scarab/core/security/sign_in_audit.dart';
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/features/chart/draft_rebuild.dart'
    show DraftClash, DraftClashes, draftParts, noteLanguage;
import 'package:scarab/features/chart/note_copy.dart';
import 'package:scarab/features/chart/note_writer.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/widgets/text_menu.dart' show scarabNoteMenu;
import 'package:url_launcher/url_launcher.dart' show LaunchMode, launchUrl;

enum _NoteType { progress, procedure, criticalCare }

/// The parts' words, plain and as the editor keeps them.
typedef _Words = ({
  List<String> plain,
  List<List<Map<String, dynamic>>> formatted,
});

/// What the note's foot says.
enum NoteState { empty, saving, saved, asking, signing, signed, failed }

/// The note being written. Held by the chart, not the pane, so hiding the
/// pane ("Hide note", the close button) keeps what was typed (visit-v48),
/// and a save still due when the pane closes is still made.
///
/// Saving and signing follow the-tinkering visit-v50 (accepted
/// 2026-12-12): the words are saved on the phone a moment after typing
/// stops, as a draft (docStatus preliminary) that Notes shows marked;
/// signing asks first, then makes it final and empties the pane. Typing
/// while the question shows takes the question back: what is signed is
/// what was asked about. Words that are only spaces are no draft; typing
/// then deleting removes the draft.
///
/// The same draft can be open on another device, and its saves arrive
/// here by sync. A save is made against the version the pane's words are
/// from and is refused against an older one (FhirStore.update
/// `ifVersion`); the pane then takes in what changed, losing nothing typed
/// ([_catchUp]), and saves again. A pane with nothing unsaved shows the
/// stored draft's new words as they arrive ([_watchStore]). Grey
/// 2026-12-30; HIPAA item 17.
class NoteDraft extends ChangeNotifier {
  NoteDraft({
    required this.patientId,
    required this.store,
    required this.writer,
    required this.onSaved,
    this.clashes,
    this.clock = DateTime.now,
    this.pause = const Duration(milliseconds: 800),
  }) {
    for (var i = 0; i < _parts.length; i++) {
      _watch(i);
    }
  }

  /// Each part as the editor keeps it, so its formatting is saved with it
  /// (note_xhtml.dart).
  final List<QuillController> _parts = List.generate(
    3,
    (_) => QuillController.basic(),
  );
  final List<StreamSubscription<Object?>?> _edits = List.filled(3, null);

  /// Saves after an edit the writer made: words or formatting, not a
  /// move of the cursor.
  void _watch(int i) {
    unawaited(_edits[i]?.cancel());
    if (_disposed) return;
    _edits[i] = _parts[i].changes.listen((change) {
      // Every edit, the writer's or ours, moves what is waiting to be
      // unmarked along with the words.
      final waiting = _unmarkWaiting[i];
      if (waiting != null) {
        _unmarkWaiting[i] = change.change.transform(waiting, true);
      }
      if (change.source != ChangeSource.local) {
        _unmarkWhenCaughtUp(i, change.before, change.change);
        return;
      }
      // Nothing changes words being signed (the pane is read-only then;
      // a format applied anyway would start a second draft of them).
      if (state == NoteState.signing) return;
      // The mark first: its places are those of the edit just made, before
      // anything is taken out to keep the note writable.
      _unmarkEdited(i, change.before, change.change);
      if (change.change.operations.any(_mayNeedKeeping)) _keepWritable(i);
      _edited();
    });
  }

  /// The unmarking still to do in each part, in the places of the last
  /// edit this listener has seen; null when none.
  final List<Delta?> _unmarkWaiting = List.filled(3, null);

  /// Takes the copied mark off what the writer's edit made their own
  /// (copiedToUnmark): typed words, and a copied run whose words changed.
  ///
  /// Edits reach this listener after they are made (flutter_quill 11.6.0's
  /// Document.changes is an asynchronous stream), and one keystroke can be
  /// two edits (replaceText puts the new words in, then takes the old
  /// out). So the document may already hold edits not yet seen here: the
  /// unmarking waits, moved along by each edit as it arrives, until the
  /// document is the one this edit left.
  void _unmarkEdited(int i, Delta before, Delta change) {
    List<Map<String, dynamic>> json(Delta d) =>
        d.toJson().cast<Map<String, dynamic>>();
    final ranges = copiedToUnmark(json(before), json(change));
    if (ranges.isNotEmpty) {
      final unmark = Delta();
      var at = 0;
      for (final (start, length) in ranges) {
        unmark
          ..retain(start - at)
          ..retain(length, {noteCopiedKey: null});
        at = start + length;
      }
      final waiting = _unmarkWaiting[i];
      _unmarkWaiting[i] = waiting == null ? unmark : waiting.compose(unmark);
    }
    _unmarkWhenCaughtUp(i, before, change);
  }

  /// Does the unmarking waiting in part [i] once the document is the one
  /// the edit [change] to [before] left: no edit is still to come here.
  void _unmarkWhenCaughtUp(int i, Delta before, Delta change) {
    final c = _parts[i];
    final waiting = _unmarkWaiting[i];
    if (waiting == null) return;
    if (before.compose(change) != c.document.toDelta()) return;
    _unmarkWaiting[i] = null;
    // Silent: the edit that led here is already being saved.
    c.compose(waiting, c.selection, ChangeSource.silent);
  }

  /// Puts [ops], copied from another note, into the part in sight,
  /// marked with where they came from: the note whose id is [from], said
  /// as noteSource says it, [source].
  /// At the writer's cursor (over the words selected there); at the end of
  /// the part's words when the writer never put the cursor in the part (a
  /// new or reopened part keeps it at the start). The cursor then sits
  /// after them.
  ///
  /// Waits for a draft left earlier to be back first, so a note the pane
  /// was never opened for takes the words too (the pane opens with them).
  /// False when nothing went in: no words, or the note is being signed.
  Future<bool> copyInto(
    List<Map<String, dynamic>> ops,
    String source, {
    required String from,
  }) async {
    if (ops.isEmpty) return false;
    if (!ready) await _readyNow.future;
    if (_disposed || !editable) return false;
    final c = _parts[_tab];
    final marked = markedCopied(
      ops,
      source,
      key: noteCopyKey(),
      source: from,
    );
    final length = c.document.length;
    final sel = c.selection;
    final placed = _placed[_tab] && sel.isValid && sel.end < length;
    final at = placed ? sel.start : length - 1;
    final delta = Delta()..retain(at);
    if (placed && !sel.isCollapsed) delta.delete(sel.end - sel.start);
    var n = 0;
    for (final op in marked) {
      final insert = op['insert'] as String;
      delta.insert(insert, (op['attributes'] as Map?)?.cast<String, dynamic>());
      n += insert.length;
    }
    // Silent, so the edit listener leaves the mark on; saved as typing is.
    // compose works out its own cursor (flutter_quill 11.6.0
    // quill_controller.dart), so the cursor is put after the words here.
    c
      ..compose(delta, c.selection, ChangeSource.silent)
      ..updateSelection(
        TextSelection.collapsed(offset: at + n),
        ChangeSource.silent,
      );
    _edited();
    // The pane hears of words it did not type: Sign note can sign them
    // now, not only once they are saved.
    notifyListeners();
    return true;
  }

  /// Whether the writer has put the cursor in each part (it had focus)
  /// since its words were last loaded.
  final List<bool> _placed = List.filled(3, false);

  /// The writer is in part [i]: its cursor is theirs.
  void placedIn(int i) => _placed[i] = true;

  /// Done once [restore] has looked for a draft ([ready]).
  final Completer<void> _readyNow = Completer<void>();

  /// Whether an edit can bring in what a note cannot keep: a picture, a
  /// character XML cannot hold, or a format or value it does not write.
  /// Typing, plain or inside kept formats, cannot (and so costs nothing).
  static bool _mayNeedKeeping(Operation op) {
    if (op.isInsert &&
        (op.data is! String || !noteTextAllowed(op.data! as String))) {
      return true;
    }
    final formats = op.attributes;
    return formats != null &&
        formats.entries.any((e) => !noteFormatKept(e.key, e.value));
  }

  /// Takes out of part [i], on screen, whatever note XHTML does not keep
  /// (noteOpsKept): formats from a pasted web page, a keyboard shortcut
  /// or the editor's own link-making, so what is seen is what is saved.
  void _keepWritable(int i) {
    final c = _parts[i];
    final now = c.document.toDelta();
    final kept = Delta();
    for (final op in noteOpsKept(now.toJson().cast<Map<String, dynamic>>())) {
      kept.insert(
        op['insert'],
        (op['attributes'] as Map?)?.cast<String, dynamic>(),
      );
    }
    if (kept == now) return;
    c.compose(now.diff(kept), c.selection, ChangeSource.silent);
  }

  /// Puts [ops] in part [i] without saving it again.
  void _load(int i, List<Map<String, dynamic>> ops) {
    _parts[i].document = ops.isEmpty ? Document() : Document.fromJson(ops);
    _placed[i] = false;
    _unmarkWaiting[i] = null;
    _watch(i);
  }

  final String patientId;
  final FhirStore store;

  /// The sync clashes waiting on the draft ([_catchUp]).
  final DraftClashes? clashes;

  /// Who is signed in, read when a note is saved; null (the chart is not
  /// open then) saves nothing.
  final AuditPerson? Function() writer;

  /// Read once, while the chart is open: a save made as it closes still
  /// knows who wrote.
  AuditPerson? get author {
    if (!_known) {
      _me = writer();
      _known = true;
    }
    return _me;
  }

  AuditPerson? _me;
  bool _known = false;

  /// Called after each save or signing, so Notes shows it.
  final VoidCallback onSaved;
  final DateTime Function() clock;

  /// How long typing must stop before the words are saved.
  final Duration pause;

  /// The parts' names and the writer's language, set by the pane from
  /// the app's language.
  List<String> names = const ['', '', ''];
  String language = 'en';

  _NoteType _type = _NoteType.progress;

  /// The part last shown, so the note reopens where it was left.
  int _tab = 0;

  NoteState state = NoteState.empty;

  /// When the words were last saved, or signed.
  DateTime? at;

  String? _id;
  String? _encounter;
  bool? _test;
  bool _restored = false;
  bool _disposed = false;
  Timer? _timer;
  Future<void> _last = Future.value();

  /// A part's words with no formatting: the editor ends every document
  /// with a line break, which is not a word.
  static String _plain(QuillController c) {
    final text = c.document.toPlainText();
    return text.endsWith('\n') ? text.substring(0, text.length - 1) : text;
  }

  _Words get _words => (
    // The plain copy keeps what the formatting says: list marks, indents,
    // struck words (notePlainText).
    plain: [
      for (final c in _parts)
        notePlainText(
          c.document.toDelta().toJson().cast<Map<String, dynamic>>(),
        ),
    ],
    formatted: [
      for (final c in _parts)
        c.document.toDelta().toJson().cast<Map<String, dynamic>>(),
    ],
  );

  ProgressNote _note(_Words words, {String? id}) => ProgressNote(
    id: id ?? _id,
    patientId: patientId,
    author: author!,
    names: names,
    parts: words.plain,
    formatted: words.formatted,
    language: language,
    encounter: _encounter,
    test: _test ?? false,
  );

  bool get hasWords => _parts.any((c) => _plain(c).trim().isNotEmpty);

  void _set(NoteState s, [DateTime? when]) {
    state = s;
    at = when ?? at;
    if (!_disposed) notifyListeners();
  }

  void _edited() {
    _timer?.cancel();
    if (state == NoteState.asking || state == NoteState.signed) {
      _set(_id == null ? NoteState.empty : NoteState.saved);
    }
    _timer = Timer(pause, save);
  }

  /// Whether the parts can be typed in: not before a draft left earlier
  /// is back (typing then would start a second draft beside it), and not
  /// while a signature is being written (words typed then would be
  /// wiped with the signed ones).
  bool get editable => ready && state != NoteState.signing;

  /// Set once [restore] has looked for a draft.
  bool ready = false;

  /// The language a reopened draft was written in: its part names and
  /// language stay that draft's until it is signed, whatever the app's
  /// language is now.
  String? _draftLanguage;

  /// Sets the parts' names and the writer's language from the app's
  /// language, unless a reopened draft keeps its own.
  void useLanguage(String code, List<String> Function(String) namesIn) {
    final lang = _draftLanguage ?? code;
    language = lang;
    names = namesIn(lang);
  }

  List<String> Function(String)? _namesIn;

  /// Reopens this person's unsigned note about this patient, once.
  Future<void> restore(List<String> Function(String) namesIn) async {
    _namesIn = namesIn;
    final me = author;
    if (_restored) return;
    _restored = true;
    if (me == null) {
      ready = true;
      _readyNow.complete();
      if (!_disposed) notifyListeners();
      return;
    }
    DocumentReference? draft;
    try {
      draft = await findDraft(store, patientId, me);
    } on Object {
      draft = null;
    }
    ready = true;
    if (!_readyNow.isCompleted) _readyNow.complete();
    if (_disposed) return;
    if (draft == null) {
      notifyListeners();
      _watchStore();
      return;
    }
    _show(draft);
    _watchStore();
  }

  /// Puts the stored [draft] in the pane: its words, its language, and
  /// its version as the one the pane's words are from.
  void _show(DocumentReference draft) {
    _id = draft.id?.valueString;
    _encounter = draft.context?.encounter?.firstOrNull?.reference?.valueString;
    final written = noteXhtml(draft)?.language ?? noteText(draft)?.language;
    if (written case final lang? when lang.isNotEmpty) {
      _draftLanguage = lang;
      language = lang;
      names = (_namesIn ?? (_) => names)(lang);
    }
    final parts = _partsIn(draft);
    for (var i = 0; i < _parts.length; i++) {
      _load(i, parts[i]);
      _shown[i] = _key(_ops(i));
      _stored[i] = _key(parts[i]);
    }
    _version = draft.meta?.versionId?.valueString;
    _set(NoteState.saved, draft.date?.valueDateTime);
  }

  /// Each part of a stored draft, as the editor keeps it: the formatted
  /// copy if this app can read it, else the plain words.
  ///
  /// Read under the part names of the language the draft was written in,
  /// which may not be the pane's (the other device's app in another
  /// language): the parts are the same three, in the same order.
  List<List<Map<String, dynamic>>> _partsIn(DocumentReference draft) {
    final written = noteLanguage(draft);
    return draftParts(
      draft,
      written != null && _namesIn != null ? _namesIn!(written) : names,
    );
  }

  /// The version of the stored draft the pane's words are from: the one
  /// it loaded or last saved. A save is made against it
  /// (FhirStore.update `ifVersion`), so words saved on another device
  /// since are never written over unread (HIPAA item 17, 164.312(c)(1);
  /// measured 2026-12-29: with the pane open, words a sync brought in
  /// were gone after the pane's next save).
  String? _version;

  /// Each part as the pane held it at [_version], and as the stored
  /// draft told it then: what each side has changed since is told
  /// against these ([_catchUp]). Empty when the pane's words are not the
  /// stored ones' whatever they become (a part merged, not yet saved).
  final List<String> _shown = List.filled(3, _noWords);
  final List<String> _stored = List.filled(3, _key(const []));

  static String _key(List<Map<String, dynamic>> ops) => jsonEncode(ops);
  static final String _noWords = _key(
    Document().toDelta().toJson().cast<Map<String, dynamic>>(),
  );

  List<Map<String, dynamic>> _ops(int i) =>
      _parts[i].document.toDelta().toJson().cast<Map<String, dynamic>>();

  /// Whether the pane holds nothing the store does not: no part changed
  /// since [_version], no save due, no signature being written.
  bool get _clean => _timer == null && state != NoteState.signing && !_unsaved;

  /// Whether a part is not as it was at [_version]: words the store does
  /// not hold, whatever the foot says.
  bool get _unsaved => [for (var i = 0; i < _parts.length; i++) i].any(
    (i) => _key(_ops(i)) != _shown[i],
  );

  static bool _isDraft(DocumentReference d) =>
      d.status.valueString == 'current' &&
      d.docStatus?.valueString == 'preliminary';

  /// Brings the pane up to the draft as stored now, when it is no longer
  /// at [_version]: another device's save came in by sync, or the draft
  /// was signed or deleted there. Nothing typed is lost (Grey
  /// 2026-12-30). Part by part, against the words both sides started
  /// from: changed only there, the pane takes the stored words; changed
  /// only here, the pane's stay; changed on both, both stay, this
  /// phone's first. A draft that is gone or signed counts as stored with
  /// no words, and the pane's words, if any are left, become a new
  /// draft.
  ///
  /// Gives the stored draft ([_version] is its version now; null when
  /// the next save makes a new record), and whether the words in the
  /// pane changed. No await between reading the pane's words and
  /// changing them: what is typed while the store answers is merged too.
  Future<({DocumentReference? held, bool changed})> _catchUp() async {
    final id = _id;
    if (id == null) return (held: null, changed: false);
    final r = await store.read(resourceType: 'DocumentReference', id: id);
    final held = r is DocumentReference && _isDraft(r) ? r : null;
    final version = held?.meta?.versionId?.valueString;
    if (held != null && version == _version) {
      return (held: held, changed: false);
    }
    // The stored words may have replaced, whole, words saved in this pane
    // (a sync clash). What each side changed is then told against the
    // version both devices last had: against the pane's own last save, a
    // part saved here and not typed in since would read as unchanged and
    // go. Once for each clash: after it, the pane's words hold both.
    final clash = held == null ? null : await clashes?.waiting(id);
    final theirs = held == null
        ? List.filled(3, const <Map<String, dynamic>>[])
        : _partsIn(held);
    if (clash != null && clash.id != _clash?.id) {
      _clash = clash;
      final shared = clash.shared;
      final base = shared == null
          ? List.filled(3, const <Map<String, dynamic>>[])
          : _partsIn(shared);
      for (var i = 0; i < _parts.length; i++) {
        _shown[i] = _asShown(base[i]);
        _stored[i] = _key(base[i]);
      }
    }
    if (held == null) _gone++;
    var changed = false;
    for (var i = 0; i < _parts.length; i++) {
      final mine = _ops(i);
      final mineChanged = _key(mine) != _shown[i];
      final theirsChanged = _key(theirs[i]) != _stored[i];
      _stored[i] = _key(theirs[i]);
      if (!theirsChanged) continue;
      final theirWords = notePlainText(theirs[i]).trim();
      final myWords = notePlainText(mine).trim();
      if (!mineChanged) {
        _put(i, theirs[i]);
        _shown[i] = _key(_ops(i));
        changed = true;
      } else if (theirWords.isNotEmpty && theirWords != myWords) {
        _put(i, myWords.isEmpty ? theirs[i] : [...mine, ...theirs[i]]);
        _shown[i] = '';
        changed = true;
      }
    }
    if (held == null) {
      // What is left in the pane starts a new draft, in the stay under
      // way now.
      _id = null;
      _version = null;
      _encounter = null;
    } else {
      _version = version;
    }
    if (changed) _merges++;
    // What is signed is what was asked about: words the question never
    // covered take it back, and so does a draft found signed or deleted
    // elsewhere, whose words here would be signed as a second note
    // (second review of #119).
    if ((changed || held == null) && state == NoteState.asking) {
      takenBack = true;
      _set(_id == null ? NoteState.empty : NoteState.saved);
    }
    return (held: held, changed: changed);
  }

  /// The clash whose words are in the pane, until a save holds them.
  DraftClash? _clash;

  /// The store holds the pane's words, a clash's among them.
  Future<void> _clashSaved() async {
    final clash = _clash;
    if (clash == null) return;
    await clashes?.handled(clash);
    _clash = null;
  }

  /// [ops] as the editor tells them once they are loaded.
  static String _asShown(List<Map<String, dynamic>> ops) => _key(
    (ops.isEmpty ? Document() : Document.fromJson(ops))
        .toDelta()
        .toJson()
        .cast<Map<String, dynamic>>(),
  );

  /// How many times the stored draft was found gone (signed or deleted
  /// elsewhere), and how many times the pane's words were changed to take
  /// in the stored ones: a signature asked for before either does not go
  /// through ([sign]).
  int _gone = 0;
  int _merges = 0;

  /// Puts [ops] in part [i] with the writer's cursor left where it was.
  void _put(int i, List<Map<String, dynamic>> ops) {
    final c = _parts[i];
    final cursor = c.selection;
    final placed = _placed[i];
    _load(i, ops);
    if (placed && cursor.isValid && cursor.end < c.document.length) {
      c.updateSelection(cursor, ChangeSource.silent);
      _placed[i] = true;
    }
  }

  StreamSubscription<Set<String>>? _storeChanges;

  /// Reloads the pane when the stored draft changes and the pane holds
  /// nothing unsaved (a pane with unsaved words catches up at its next
  /// save). The store tells of types, not records (FhirStore.changes),
  /// so each change to a note is looked at, after any save under way.
  void _watchStore() {
    if (_disposed || _storeChanges != null) return;
    _storeChanges = store.changes.listen((types) {
      if (_disposed || !types.contains('DocumentReference')) return;
      _last = _last.then((_) => _reload());
    });
  }

  Future<void> _reload() async {
    final me = author;
    if (_disposed || me == null || !_clean) return;
    try {
      if (_id == null) {
        // A draft of this person's that a sync brought in.
        final draft = await findDraft(store, patientId, me);
        if (draft == null || _disposed || !_clean || _id != null) return;
        if (hasWords) return;
        _show(draft);
        return;
      }
      final now = await _catchUp();
      // The same words (the draft changed in what the pane does not
      // write, or not at all): the pane, and a question it is asking,
      // stay as they are.
      // Words of the pane's the store no longer holds (a clash) are saved
      // though none of them changed.
      if (_disposed || (!now.changed && !_unsaved)) return;
      if (_timer != null) return;
      if (_id == null) {
        if (_clean && !hasWords) {
          _set(NoteState.empty);
        } else {
          // Words typed while the store answered: saved as typing is.
          _edited();
        }
        return;
      }
      if (_clean) {
        _set(NoteState.saved, now.held?.date?.valueDateTime);
      } else {
        _edited();
      }
    } on Object {
      // The next save reads the draft again.
    }
  }

  /// Saves the words now (a pending save included), one save at a time.
  /// The words to save or sign. A format the edit check let by that the
  /// writer still refuses (two line formats it writes alone but not
  /// together) is taken off on screen first, so it is saved as shown,
  /// rather than the formatting saved not at all.
  _Words _writable() {
    final words = _words;
    if (author == null || _note(words).xhtml != null) return words;
    for (var i = 0; i < _parts.length; i++) {
      _keepWritable(i);
    }
    return _words;
  }

  ///
  /// The words saved are the pane's when its turn comes, not when it was
  /// asked for: a save or reload ahead of it may have taken in another
  /// device's words ([_catchUp]), and words read before that would be
  /// written over them (review of #119).
  Future<void> save() {
    _timer?.cancel();
    _timer = null;
    return _last = _last.then((_) => _write());
  }

  /// The pane's words are the stored draft [saved]'s, as [words].
  void _kept(Resource saved, _Words words) {
    _id = saved.id?.valueString;
    _version = saved.meta?.versionId?.valueString;
    final parts = saved is DocumentReference
        ? _partsIn(saved)
        : words.formatted;
    for (var i = 0; i < _parts.length; i++) {
      _shown[i] = _key(words.formatted[i]);
      _stored[i] = _key(parts[i]);
    }
  }

  /// The pane has no stored draft: its words are [words].
  void _forgot(_Words words) {
    _id = null;
    _version = null;
    for (var i = 0; i < _parts.length; i++) {
      _shown[i] = _key(words.formatted[i]);
      _stored[i] = _key(const []);
    }
  }

  /// Whether the write [refused] was refused because the draft was signed
  /// or deleted elsewhere between the read and the write
  /// (signed_note_rule.dart refuses a change to a signed note before the
  /// version is looked at): the stored draft is read again, and if it is
  /// gone the pane has caught up and the write is made again. Any other
  /// refusal stands, and is logged once.
  Future<bool> _signedSince(AccessRefused refused) async {
    if (refused.reason == null || _id == null) return false;
    await _catchUp();
    return _id == null;
  }

  /// How many times a save is made again after the draft changed between
  /// reading it and writing it.
  static const int _tries = 4;

  Future<void> _write() async {
    if (author == null) return;
    try {
      _test ??= isTestRecord(
        await store.read(resourceType: 'Patient', id: patientId) ?? Patient(),
      );
      for (var tries = 1; ; tries++) {
        // The draft as stored now: a save keeps what it carries that the
        // pane does not write (ProgressNote.record), and its words if
        // they changed since the pane read them.
        final stored = await _catchUp();
        // Read here, after the last await before the write: typing and
        // merging up to now are in them.
        final words = _writable();
        try {
          if (_note(words).isEmpty) {
            // Nothing written: no draft (typed, then deleted: the draft
            // goes).
            if (_id != null) {
              await store.delete(
                resourceType: 'DocumentReference',
                id: _id!,
                ifVersion: _version,
              );
              onSaved();
            }
            _forgot(words);
            if (state != NoteState.signed && state != NoteState.signing) {
              _set(NoteState.empty);
            }
            return;
          }
          if (_id != null && !_unsaved) {
            // The store holds these words at this version (a save asked
            // for twice, or one asked for as the chart closes with none
            // owed): no new version.
            if (state != NoteState.asking && state != NoteState.signing) {
              _set(NoteState.saved);
            }
            await _clashSaved();
            return;
          }
          _encounter ??= await stayEncounter(store, patientId);
          final now = clock();
          final note = _note(words);
          final saved = _id == null
              ? await store.create(note.record(now))
              : await store.update(
                  note.record(now, held: stored.held),
                  ifVersion: _version,
                );
          _kept(saved, words);
          await _clashSaved();
          // A signature waiting behind this save keeps the pane closed
          // to typing: words typed then would be signed unasked, or
          // wiped with the signed ones.
          if (state != NoteState.asking && state != NoteState.signing) {
            _set(NoteState.saved, now);
          }
          onSaved();
          return;
        } on VersionConflict {
          // Changed again between the read and the write: read again.
          if (tries >= _tries) rethrow;
        } on AccessRefused catch (refused) {
          if (!await _signedSince(refused)) rethrow;
        }
      }
    } on Object {
      // The signature waiting behind a save that failed says how it went.
      if (state != NoteState.signing) _set(NoteState.failed);
    }
  }

  void ask() {
    if (!hasWords) return;
    _asked = (gone: _gone, merges: _merges);
    takenBack = false;
    _set(NoteState.asking);
  }

  /// Whether the question was last taken back by the stored draft
  /// changing ([_catchUp]), not by the writer: the pane then keeps
  /// focus off Sign note, where a second Enter would sign words that had
  /// only just arrived (third review of #119).
  bool takenBack = false;

  /// [_gone] and [_merges] when the question was put.
  ({int gone, int merges}) _asked = (gone: 0, merges: 0);

  void cancel() {
    takenBack = false;
    _set(_id == null ? NoteState.empty : NoteState.saved);
    // Words a failed save left unsaved are tried again, so the foot does
    // not go on saying saved over words the store does not hold.
    if (_unsaved && _timer == null) _timer = Timer(pause, save);
  }

  /// Signs the words shown: saved final, signer and time; the pane
  /// empties. Signed words are not changed again here.
  Future<void> sign() async {
    // Only the question's own button signs: taking the question back
    // shows on the next frame, and a tap that lands before it signs
    // nothing.
    if (author == null || !hasWords || state != NoteState.asking) return;
    // What the writer was asked about: a save or reload still ahead of
    // the signature may change it.
    final asked = _asked;
    // The pending save is the signature now: nothing saves these words
    // again as a draft once they are signed.
    _timer?.cancel();
    _timer = null;
    _set(NoteState.signing);
    final done = _last.then((_) async {
      try {
        _test ??= isTestRecord(
          await store.read(resourceType: 'Patient', id: patientId) ?? Patient(),
        );
        final now = clock();
        for (var tries = 1; ; tries++) {
          // What is signed is what was asked about: if the stored draft
          // changed since the pane read it, its words come into the pane
          // (_catchUp) and are saved as a draft, unsigned, for the writer
          // to read and sign.
          // A draft signed or deleted elsewhere is not signed again here
          // either: what the pane still holds is saved as a new draft.
          final stored = await _catchUp();
          if (_gone != asked.gone || _merges != asked.merges) {
            state = _id == null ? NoteState.empty : NoteState.saved;
            await _write();
            return;
          }
          final held = stored.held;
          // The pane cannot be typed in while this is written (editable).
          final words = _writable();
          _encounter ??= await stayEncounter(store, patientId);
          // Words still marked copied: the record of where they came from
          // is saved with the signature, both or neither (Grey 2026-12-27;
          // FhirStore.writeTogether). A note never saved yet is named here,
          // so the record can name it.
          // A note copied from that is no longer on the phone (deleted
          // since, here or by sync) cannot be named: the rule refuses a
          // source it cannot read, and the signature would then never go
          // through. Its words keep their mark and label in the note.
          final sources = [
            for (final s in {
              for (final ops in words.formatted) ...copiedSourceIds(ops),
            })
              if (await store.read(resourceType: 'DocumentReference', id: s) !=
                  null)
                s,
          ];
          try {
            if (sources.isEmpty) {
              final note = _note(words);
              await (_id == null
                  ? store.create(note.record(now, signed: true))
                  : store.update(
                      note.record(now, signed: true, held: held),
                      ifVersion: _version,
                    ));
            } else {
              final note = _note(words, id: _id ?? newRecordId());
              final signed = note.record(now, signed: true, held: held);
              final record = note.copiedFrom(
                now,
                provenanceId: newRecordId(),
                sources: sources,
              );
              final done = await store.writeTogether(
                update: [if (_id != null) signed],
                create: [if (_id == null) signed, record],
                ifVersions: {
                  if (_id != null && _version != null)
                    'DocumentReference/$_id': _version!,
                },
              );
              if (!done) throw StateError('an id was already held');
            }
            break;
          } on VersionConflict {
            if (tries >= _tries) rethrow;
          } on AccessRefused catch (refused) {
            if (!await _signedSince(refused)) rethrow;
          }
        }
        _id = null;
        _version = null;
        _encounter = null;
        _draftLanguage = null;
        if (_namesIn != null) useLanguage(appLanguage, _namesIn!);
        for (var i = 0; i < _parts.length; i++) {
          _load(i, const []);
          _shown[i] = _key(_ops(i));
          _stored[i] = _key(const []);
        }
        _set(NoteState.signed, now);
        onSaved();
      } on Object {
        _set(NoteState.failed);
        // The chart closed while this was written: nobody is left to
        // save the words again, so they are saved now, as a draft.
        if (_disposed) await _write();
      }
    });
    _last = done;
    await done;
  }

  /// The app's language, for the next note once a reopened one is signed.
  String appLanguage = 'en';

  @override
  void dispose() {
    // A save still due is made now: closing the chart loses nothing typed.
    // So is one for words the store does not hold with no save due (a
    // save that failed): nothing else would try. Words being signed are
    // the signature's to save.
    final due = _timer != null || (_unsaved && state != NoteState.signing);
    _timer?.cancel();
    _timer = null;
    if (due) unawaited(save());
    _disposed = true;
    final parts = [..._parts];
    for (final e in _edits) {
      unawaited(e?.cancel());
    }
    unawaited(_storeChanges?.cancel());
    unawaited(
      _last.whenComplete(() {
        for (final c in parts) {
          c.dispose();
        }
      }),
    );
    super.dispose();
  }
}

/// The note being written, docked beside or under the chart (never over
/// it). A progress note has three parts, one tab each, and a foot that
/// says whether it is saved and signs it; the other note types only show
/// where they will be written.
class WritePane extends StatefulWidget {
  const WritePane({required this.draft, required this.onClose, super.key});

  final NoteDraft draft;
  final VoidCallback onClose;

  @override
  State<WritePane> createState() => _WritePaneState();
}

class _WritePaneState extends State<WritePane>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs =
      TabController(
        length: 3,
        initialIndex: widget.draft._tab,
        vsync: this,
      )..addListener(() {
        widget.draft._tab = _tabs.index;
        // The formatting row acts on the part in sight.
        if (_formatting && mounted) setState(() {});
      });
  final _first = FocusNode();
  final _others = [FocusNode(), FocusNode()];

  /// Whether the formatting row is open (the-tinkering visit-v53).
  bool _formatting = false;
  final _signNote = FocusNode();

  /// The foot's line saying whether the note is saved: holds focus when
  /// the stored draft changing took the question back.
  final _foot = FocusNode(skipTraversal: true);
  final _yes = FocusNode();

  @override
  void initState() {
    super.initState();
    widget.draft.addListener(_changed);
    // A part the writer is in keeps its cursor for Copy into my note.
    for (final (i, f) in [_first, ..._others].indexed) {
      f.addListener(() {
        if (f.hasFocus) widget.draft.placedIn(i);
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final l = _app = context.l10n;
    final app = l.localeName.replaceAll('_', '-');
    widget.draft
      ..appLanguage = app
      ..useLanguage(app, _namesIn);
    unawaited(widget.draft.restore(_namesIn));
  }

  /// The app's words, kept for [_namesIn]: the draft asks it for names
  /// after the pane is hidden too (a save made then), when there is no
  /// context to ask.
  AppLocalizations? _app;

  /// The parts' names in [code]'s language, else in the app's.
  List<String> _namesIn(String code) {
    final base = code.split('-').first;
    final l =
        AppLocalizations.supportedLocales.any((x) => x.languageCode == base)
        ? lookupAppLocalizations(Locale(base))
        : _app ?? context.l10n;
    return [l.tabIntervalHistory, l.tabExam, l.tabAssessmentPlan];
  }

  NoteState? _was;
  void _changed() {
    if (!mounted) return;
    final now = widget.draft.state;
    final before = _was;
    // Typing, not Cancel, took the question back.
    final typing = _typing;
    final taken = widget.draft.takenBack;
    setState(() {});
    // Focus follows the question: on Sign when it is asked, back on Sign
    // note after Cancel, on the first part once signed.
    if (now != _was) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        switch (now) {
          case NoteState.asking:
            _yes.requestFocus();
          case NoteState.signed:
            _tabs.index = 0;
            _first.requestFocus();
          case NoteState.saved || NoteState.empty
              when before == NoteState.asking && !typing:
            // Taken back because the words changed: focus on the foot's
            // line, which no key acts on. On Sign note, an Enter already
            // on its way would ask again about words only just arrived;
            // in the words, it would change them, and would count as the
            // writer placing the cursor (fourth review of #119). Left to
            // itself, focus goes back to where it was before the
            // question, which is the words.
            if (taken) {
              _foot.requestFocus();
            } else {
              _signNote.requestFocus();
            }
          case _:
        }
      });
    }
    _was = now;
  }

  /// Whether a part has focus.
  bool get _typing =>
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<QuillEditor>() !=
      null;

  @override
  void dispose() {
    widget.draft.removeListener(_changed);
    _tabs.dispose();
    _first.dispose();
    for (final f in _others) {
      f.dispose();
    }
    _signNote.dispose();
    _foot.dispose();
    _yes.dispose();
    super.dispose();
  }

  String _name(AppLocalizations l, _NoteType t) => switch (t) {
    _NoteType.progress => l.noteProgress,
    _NoteType.procedure => l.noteProcedure,
    _NoteType.criticalCare => l.noteCriticalCare,
  };

  String _status(AppLocalizations l) {
    final d = widget.draft;
    final time = d.at == null
        ? ''
        : DateFormat.Hm(l.formatLocale).format(d.at!.toLocal());
    return switch (d.state) {
      NoteState.empty => l.noteNothingWritten,
      NoteState.saving || NoteState.saved => l.noteDraftSaved(time),
      NoteState.asking => l.noteSignAsk(d.author?.name ?? ''),
      NoteState.signing => l.noteSigning,
      NoteState.signed => l.noteSigned(time),
      NoteState.failed => l.noteNotSaved,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final draft = widget.draft;
    final tabs = [l.tabIntervalHistory, l.tabExam, l.tabAssessmentPlan];
    final labels = [l.tabIntervalHistory, l.tabExam, l.tabAssessmentPlan];

    // One line, so the text has the room on a phone's half screen.
    final head = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 4, 0),
      child: Row(
        children: [
          Flexible(
            child: Text(
              l.writeNote,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Semantics(
              label: l.noteType,
              child: DropdownButton<_NoteType>(
                value: draft._type,
                isExpanded: true,
                onChanged: (t) => setState(() => draft._type = t!),
                items: [
                  for (final t in _NoteType.values)
                    DropdownMenuItem(
                      value: t,
                      child: Text(_name(l, t), overflow: TextOverflow.ellipsis),
                    ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: l.closeNote,
            onPressed: widget.onClose,
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );

    final asking = draft.state == NoteState.asking;
    final status = _status(l);
    // The foot's words are one live region that stays in place, so a
    // screen reader hears each change; the question is also the Sign
    // button's hint.
    // The underlined A opens one row of formatting above the foot
    // (the-tinkering visit-v53, accepted 2026-12-26: Google Keep's text
    // formatting button; Grey found "Aa" and the word "Format" unclear).
    final formatButton = IconButton(
      tooltip: l.textFormatting,
      isSelected: _formatting && draft.editable,
      // Nothing to format while the words cannot be typed in (a draft not
      // back yet, or being signed).
      onPressed: draft.editable
          ? () => setState(() => _formatting = !_formatting)
          : null,
      icon: const Icon(Icons.text_format),
      style: IconButton.styleFrom(
        side: BorderSide(
          color: _formatting ? scheme.primary : scheme.outlineVariant,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
    final statusText = Focus(
      focusNode: _foot,
      child: Semantics(
        liveRegion: true,
        child: Text(
          status,
          style: TextStyle(
            color: draft.state == NoteState.failed
                ? scheme.error
                : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
    final signNoteButton = FilledButton.tonal(
      focusNode: _signNote,
      onPressed: draft.hasWords && draft.editable ? draft.ask : null,
      child: Text(l.noteSign),
    );
    final footWords = Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 4,
      children: [
        statusText,
        Row(
          mainAxisSize: MainAxisSize.min,
          children: asking
              ? [
                  TextButton(
                    onPressed: draft.cancel,
                    child: Text(l.cancel),
                  ),
                  const SizedBox(width: 8),
                  Semantics(
                    hint: status,
                    child: FilledButton.tonal(
                      focusNode: _yes,
                      onPressed: () => unawaited(draft.sign()),
                      child: Text(l.noteSignConfirm),
                    ),
                  ),
                ]
              : [
                  signNoteButton,
                ],
        ),
      ],
    );
    final foot = Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      padding: const EdgeInsetsDirectional.fromSTEB(12, 0, 12, 0),
      // The formatting button at the start of the line (visit-v53), the
      // words beside it, Sign note at the end. The words wrap beside the
      // button (as visit-v52's saved-time text gives way at 360 px) while
      // every one of their words still fits whole; with less room than
      // that (large text) the words take a line of their own above the
      // button and Sign note. While Sign is
      // being asked there is nothing to format: the question and its two
      // buttons have the whole line, as before.
      child: asking
          ? footWords
          : LayoutBuilder(
              builder: (context, box) {
                final besideRoom =
                    box.maxWidth -
                    _formatButtonWidth -
                    16 -
                    _textWidth(context, l.noteSign, _labelStyle(context)) -
                    _filledButtonPadding;
                final longestWord = status
                    .split(RegExp(r'\s+'))
                    .map((w) => _textWidth(context, w, null))
                    .fold<double>(0, (a, b) => b > a ? b : a);
                if (besideRoom >= longestWord) {
                  return Row(
                    children: [
                      formatButton,
                      const SizedBox(width: 8),
                      Expanded(child: statusText),
                      const SizedBox(width: 8),
                      signNoteButton,
                    ],
                  );
                }
                // The words on their own line, then the button and Sign
                // note together: no taller than the foot was before the
                // button (a 200% text phone with the keyboard up has
                // no height to spare).
                return Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    statusText,
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        formatButton,
                        const SizedBox(width: 8),
                        signNoteButton,
                      ],
                    ),
                  ],
                );
              },
            ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: BorderDirectional(
          start: BorderSide(color: scheme.outlineVariant),
          top: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      child: draft._type != _NoteType.progress
          ? ListView(
              children: [
                head,
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(l.noteTypeNotBuilt),
                ),
              ],
            )
          // A phone's half screen is too short for the head, tabs, box and
          // foot together: the part above the foot then scrolls, and the
          // box keeps visit-v50's least height (its textarea's
          // min-height: 200px) rather than shrinking to a line. The foot
          // stays in sight: it says whether the words are saved.
          : Column(
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) => SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: box.maxHeight),
                        child: IntrinsicHeight(
                          child: Column(
                            children: [
                              head,
                              TabBar(
                                controller: _tabs,
                                // The three share the pane's width
                                // (visit-v44: flex tabs) and a long name
                                // wraps onto a second line, so all three
                                // are in sight and whole on a 390-wide
                                // phone in every language. Measured in
                                // Roboto at 390: in one line, five of the
                                // seven languages need 428-472 px, and
                                // the third tab went out of sight.
                                labelPadding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                ),
                                tabs: [
                                  for (final t in tabs)
                                    Tab(
                                      child: Text(
                                        t,
                                        textAlign: TextAlign.center,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                ],
                              ),
                              Expanded(
                                child: _TallAtLeast(
                                  // A short pane (a small phone) keeps
                                  // the tabs in sight: the box then
                                  // shows a few lines, not 200 points.
                                  height: box.maxHeight < _shortPane
                                      ? _boxLeast
                                      : _boxMin,
                                  child: TabBarView(
                                    controller: _tabs,
                                    children: [
                                      for (final (i, t) in labels.indexed)
                                        Padding(
                                          padding: const EdgeInsets.all(12),
                                          // The tab names the box (visit-v44);
                                          // a screen reader is told it too.
                                          child: Semantics(
                                            label: t,
                                            child: _Box(
                                              controller: draft._parts[i]
                                                ..readOnly = !draft.editable,
                                              focusNode: i == 0
                                                  ? _first
                                                  : _others[i - 1],
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              // Right above the foot (visit-v53), and
                              // scrolled with the box where the pane is
                              // too short for both (200% text with the
                              // keyboard up), never pushing Sign note out.
                              if (_formatting && draft.editable)
                                _FormatRow(
                                  key: ValueKey(_tabs.index),
                                  controller: draft._parts[_tabs.index],
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                foot,
              ],
            ),
    );
  }
}

/// One part's box: the words with their formatting, at the box's height.
class _Box extends StatefulWidget {
  const _Box({required this.controller, required this.focusNode});

  final QuillController controller;
  final FocusNode focusNode;

  @override
  State<_Box> createState() => _BoxState();
}

class _BoxState extends State<_Box> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final controller = widget.controller;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border.all(color: scheme.outline),
        borderRadius: BorderRadius.circular(4),
      ),
      // A new editor when it turns typeable or not: flutter_quill 11.6.0
      // listens for focus only if it starts typeable
      // (raw_editor_state.dart initState), so one built read-only, as the
      // box is until a left draft is back, never took typing.
      child: QuillEditor(
        key: ValueKey(controller.readOnly),
        controller: controller,
        focusNode: widget.focusNode,
        scrollController: _scroll,
        config: QuillEditorConfig(
          contextMenuBuilder: scarabNoteMenu,
          expands: true,
          padding: const EdgeInsets.all(12),
          transformLink: keepNoteLink,
          onLaunchUrl: openNoteLink,
          customStyleBuilder: copiedStyle(context),
        ),
      ),
    );
  }
}

/// The formatting row (the-tinkering visit-v53): one line that scrolls
/// sideways where the pane is narrow, with exactly the formats note
/// XHTML keeps: bold, italic, underline, strikethrough, colour,
/// highlight, size, font, bullets, numbers, indent and outdent, a link,
/// and clearing them. Nothing else the editor offers is shown.
class _FormatRow extends StatelessWidget {
  const _FormatRow({required this.controller, super.key});

  final QuillController controller;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = context.l10n;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: QuillSimpleToolbar(
        controller: controller,
        config: QuillSimpleToolbarConfig(
          multiRowsDisplay: false,
          buttonOptions: QuillSimpleToolbarButtonOptions(
            // The three generic families every phone has (the-tinkering
            // visit-v53's list); the editor's default list names fonts
            // the app does not carry.
            fontFamily: QuillToolbarFontFamilyButtonOptions(
              items: {
                l.fontSansSerif: 'sans-serif',
                l.fontSerif: 'serif',
                l.fontMonospace: 'monospace',
                FlutterQuillLocalizations.of(context)!.clear: 'Clear',
              },
            ),
            // Only links a note may keep (noteLinkAllowed): the dialog
            // says no before the note would fail to save.
            linkStyle: const QuillToolbarLinkStyleButtonOptions(
              validateLink: noteLinkAllowed,
            ),
          ),
          showUndo: false,
          showRedo: false,
          showSearchButton: false,
          showSubscript: false,
          showSuperscript: false,
          showInlineCode: false,
          showCodeBlock: false,
          showQuote: false,
          showListCheck: false,
          showHeaderStyle: false,
        ),
      ),
    );
  }
}

/// An icon button's width: Material's 48-point touch target.
const _formatButtonWidth = 48.0;

/// A filled button's padding either side of its label: Material 3's 24.
const _filledButtonPadding = 48.0;

TextStyle? _labelStyle(BuildContext context) =>
    Theme.of(context).textTheme.labelLarge;

/// How wide [text] is drawn in [style] (the body text when null), at the
/// reader's text size.
double _textWidth(BuildContext context, String text, TextStyle? style) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: style ?? DefaultTextStyle.of(context).style,
    ),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// The note box's least height: visit-v50's textarea, `min-height: 200px`.
const _boxMin = 200.0;

/// The box's least height in a short pane: four lines of text.
const _boxLeast = 96.0;

/// A pane shorter than this (above its save line) is short.
const _shortPane = 360.0;

/// Tells [IntrinsicHeight] its child needs [height], without asking the
/// child: a [TabBarView] scrolls sideways and cannot say how tall it is.
class _TallAtLeast extends SingleChildRenderObjectWidget {
  const _TallAtLeast({required this.height, super.child});

  final double height;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderTall(height);

  @override
  void updateRenderObject(BuildContext context, _RenderTall renderObject) =>
      renderObject.height = height;
}

class _RenderTall extends RenderProxyBox {
  _RenderTall(this._height);

  double _height;
  double get height => _height;
  set height(double value) {
    if (value == _height) return;
    _height = value;
    markNeedsLayout();
  }

  @override
  double computeMinIntrinsicHeight(double width) => _height;

  @override
  double computeMaxIntrinsicHeight(double width) => _height;

  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) => 0;
}

/// A note link as written: flutter_quill would put "https://" before a
/// record link ("Patient/123"), sending its id to a web host.
String keepNoteLink(String link) => link;

/// The shade under copied words (the-tinkering visit-v55, #e6ecf5 on a
/// light page), in the note being written and in Notes alike.
TextStyle Function(Attribute<dynamic>) copiedStyle(BuildContext context) {
  final theme = Theme.of(context);
  final shade = theme.brightness == Brightness.light
      ? const Color(0xFFE6ECF5)
      : theme.colorScheme.secondaryContainer;
  return (a) => a.key == noteCopiedKey
      ? TextStyle(backgroundColor: shade)
      : const TextStyle();
}

/// Opens a tapped note link: a web address in another app, the one the
/// phone opens that address with (a browser, or an app that takes such
/// links); a record link opens nothing, there being no screen for it yet.
///
/// Always another app, never a page inside Scarab. On Android the
/// launcher's default opens a web address inside the app
/// (url_launcher_android 6.3.35, lib/url_launcher_android.dart: the
/// default mode calls openUrlInApp), and when the phone's browser cannot
/// show it in a tab that is a window of the launcher's own inside Scarab
/// (UrlLauncher.kt: WebViewActivity on ActivityNotFoundException). That
/// window is not Scarab's view, so it is not kept out of screenshots and
/// its boxes do not ask the keyboard not to learn (ScarabFlutterView).
/// Asked for another app, the launcher sends Android the address to open
/// (UrlLauncher.kt launchUrl: Intent.ACTION_VIEW).
void openNoteLink(
  String link, {
  Future<bool> Function(Uri url, {LaunchMode mode}) launch = launchUrl,
}) {
  if (!noteWebLink(link)) return;
  // A link the writer keeps may still not parse ("http://[x").
  final uri = Uri.tryParse(link);
  if (uri == null) return;
  // No browser, or it refused: the tap does nothing, as on the web.
  unawaited(
    launch(
      uri,
      mode: LaunchMode.externalApplication,
    ).then((_) {}, onError: (Object _) {}),
  );
}
