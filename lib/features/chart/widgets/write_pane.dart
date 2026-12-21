import 'dart:async';

import 'package:fhir_r4/fhir_r4.dart' show DocumentReference, Patient;
import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/security/sign_in_audit.dart';
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/features/chart/note_writer.dart';
import 'package:scarab/l10n/l10n.dart';

enum _NoteType { progress, procedure, criticalCare }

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
class NoteDraft extends ChangeNotifier {
  NoteDraft({
    required this.patientId,
    required this.store,
    required this.writer,
    required this.onSaved,
    this.clock = DateTime.now,
    this.pause = const Duration(milliseconds: 800),
  }) {
    for (final c in _parts) {
      c.addListener(_edited);
    }
  }

  final String patientId;
  final FhirStore store;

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
  final List<TextEditingController> _parts = List.generate(
    3,
    (_) => TextEditingController(),
  );

  NoteState state = NoteState.empty;

  /// When the words were last saved, or signed.
  DateTime? at;

  String? _id;
  String? _encounter;
  bool? _test;
  bool _quiet = false;
  bool _restored = false;
  bool _disposed = false;
  Timer? _timer;
  Future<void> _last = Future.value();

  List<String> get _words => [for (final c in _parts) c.text];

  ProgressNote _note(List<String> parts) => ProgressNote(
    id: _id,
    patientId: patientId,
    author: author!,
    names: names,
    parts: parts,
    language: language,
    encounter: _encounter,
    test: _test ?? false,
  );

  bool get hasWords => _words.any((w) => w.trim().isNotEmpty);

  void _set(NoteState s, [DateTime? when]) {
    state = s;
    at = when ?? at;
    if (!_disposed) notifyListeners();
  }

  void _edited() {
    if (_quiet) return;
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
    if (_disposed) return;
    if (draft == null) {
      notifyListeners();
      return;
    }
    _id = draft.id?.valueString;
    _encounter = draft.context?.encounter?.firstOrNull?.reference?.valueString;
    final words = noteText(draft);
    if (words?.language case final lang? when lang.isNotEmpty) {
      _draftLanguage = lang;
      language = lang;
      names = namesIn(lang);
    }
    final parts = ProgressNote.partsOf(words?.text ?? '', names);
    _quiet = true;
    for (final (i, c) in _parts.indexed) {
      c.text = parts[i];
    }
    _quiet = false;
    _set(NoteState.saved, draft.date?.valueDateTime);
  }

  /// Saves the words now (a pending save included), one save at a time.
  Future<void> save() {
    _timer?.cancel();
    _timer = null;
    final words = _words;
    return _last = _last.then((_) => _write(words));
  }

  Future<void> _write(List<String> words) async {
    if (author == null) return;
    try {
      _test ??= isTestRecord(
        await store.read(resourceType: 'Patient', id: patientId) ?? Patient(),
      );
      if (_note(words).isEmpty) {
        // Nothing written: no draft (typed, then deleted: the draft goes).
        if (_id != null) {
          await store.delete(resourceType: 'DocumentReference', id: _id!);
          _id = null;
          onSaved();
        }
        if (state != NoteState.signed) _set(NoteState.empty);
        return;
      }
      _encounter ??= await stayEncounter(store, patientId);
      final now = clock();
      final note = _note(words);
      final saved = _id == null
          ? await store.create(note.record(now))
          : await store.update(note.record(now));
      _id = saved.id?.valueString;
      if (state != NoteState.asking) _set(NoteState.saved, now);
      onSaved();
    } on Object {
      _set(NoteState.failed);
    }
  }

  void ask() {
    if (!hasWords) return;
    _set(NoteState.asking);
  }

  void cancel() => _set(_id == null ? NoteState.empty : NoteState.saved);

  /// Signs the words shown: saved final, signer and time; the pane
  /// empties. Signed words are not changed again here.
  Future<void> sign() async {
    if (author == null || !hasWords) return;
    final words = _words;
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
        _encounter ??= await stayEncounter(store, patientId);
        final now = clock();
        final note = _note(words);
        await (_id == null
            ? store.create(note.record(now, signed: true))
            : store.update(note.record(now, signed: true)));
        _id = null;
        _encounter = null;
        _draftLanguage = null;
        if (_namesIn != null) useLanguage(appLanguage, _namesIn!);
        _quiet = true;
        for (final c in _parts) {
          c.clear();
        }
        _quiet = false;
        _set(NoteState.signed, now);
        onSaved();
      } on Object {
        _set(NoteState.failed);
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
    final due = _timer != null;
    _timer?.cancel();
    _timer = null;
    if (due) unawaited(save());
    _disposed = true;
    final parts = [..._parts];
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
  late final TabController _tabs = TabController(
    length: 3,
    initialIndex: widget.draft._tab,
    vsync: this,
  )..addListener(() => widget.draft._tab = _tabs.index);
  final _first = FocusNode();
  final _signNote = FocusNode();
  final _yes = FocusNode();

  @override
  void initState() {
    super.initState();
    widget.draft.addListener(_changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final l = context.l10n;
    final app = l.localeName.replaceAll('_', '-');
    widget.draft
      ..appLanguage = app
      ..useLanguage(app, _namesIn);
    unawaited(widget.draft.restore(_namesIn));
  }

  /// The parts' names in [code]'s language, else in the app's.
  List<String> _namesIn(String code) {
    final base = code.split('-').first;
    final l =
        AppLocalizations.supportedLocales.any((x) => x.languageCode == base)
        ? lookupAppLocalizations(Locale(base))
        : context.l10n;
    return [l.tabIntervalHistory, l.tabExam, l.tabAssessmentPlan];
  }

  NoteState? _was;
  void _changed() {
    if (!mounted) return;
    final now = widget.draft.state;
    final before = _was;
    // Typing, not Cancel, took the question back.
    final typing = _typing;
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
            _signNote.requestFocus();
          case _:
        }
      });
    }
    _was = now;
  }

  /// Whether a part has focus.
  bool get _typing =>
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<TextField>() !=
      null;

  @override
  void dispose() {
    widget.draft.removeListener(_changed);
    _tabs.dispose();
    _first.dispose();
    _signNote.dispose();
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
    final foot = Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 12, 0),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: [
          Semantics(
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
                    FilledButton.tonal(
                      focusNode: _signNote,
                      onPressed: draft.hasWords && draft.editable
                          ? draft.ask
                          : null,
                      child: Text(l.noteSign),
                    ),
                  ],
          ),
        ],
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
                                            child: TextField(
                                              focusNode: i == 0 ? _first : null,
                                              controller: draft._parts[i],
                                              readOnly: !draft.editable,
                                              expands: true,
                                              maxLines: null,
                                              textAlignVertical:
                                                  TextAlignVertical.top,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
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
