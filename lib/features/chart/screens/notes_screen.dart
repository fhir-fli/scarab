import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_quill/flutter_quill.dart'
    show Document, QuillController, QuillEditor, QuillEditorConfig;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show Bidi, DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/core/fhir/note_xhtml.dart' show noteChunks;
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/features/chart/widgets/chart_card.dart';
import 'package:scarab/features/chart/widgets/write_pane.dart'
    show keepNoteLink, openNoteLink;
import 'package:scarab/l10n/l10n.dart';

/// The Notes page (the-tinkering visit-v41): the notes as a list beside a
/// reader. Wide (the card at least 720 px), the list sits on the left and
/// the chosen note, the newest at first, fills the right, each scrolling
/// on its own. Narrower, the list fills the card and a note opens in its
/// place with an "All notes" button. Reading only: notes are written in
/// the writing pane.
@RoutePage()
class NotesScreen extends ConsumerStatefulWidget {
  const NotesScreen({
    @PathParam.inherit('patientId') required this.patientId,
    @QueryParam('note') this.noteId,
    super.key,
  });

  final String patientId;

  /// A note to open at once (from a procedure's note link).
  final String? noteId;

  @override
  ConsumerState<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends ConsumerState<NotesScreen> {
  late String? _open = widget.noteId;

  /// The list-detail breakpoint of the prototype.
  static const _wide = 720.0;

  /// The list's width beside a note.
  static const _list = 280.0;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final notes = ref.watch(notesProvider(widget.patientId));
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
            child: Text(
              l.menuNotes,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          Expanded(
            child: Card(
              clipBehavior: Clip.antiAlias,
              child: notes.when(
                loading: () => const Align(
                  alignment: Alignment.topCenter,
                  child: LinearProgressIndicator(),
                ),
                error: (e, _) => Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(l.loadFailed('$e')),
                ),
                data: (list) {
                  // A note asked for by a link but not in this stay's list
                  // (a procedure's note from another stay): shown too.
                  final asked = _open;
                  final linked =
                      asked == null ||
                          list.any((n) => n.id?.valueString == asked)
                      ? null
                      : ref.watch(noteProvider(asked)).value;
                  if (list.isEmpty && linked == null) {
                    return Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(l.notesNone, style: chartMuted(context)),
                    );
                  }
                  return LayoutBuilder(
                    builder: (context, size) {
                      final wide = size.maxWidth >= _wide;
                      final open =
                          list
                              .where((n) => n.id?.valueString == _open)
                              .firstOrNull ??
                          linked;
                      final shown = open ?? (wide ? list.first : null);
                      final picker = _List(
                        list,
                        selected: shown,
                        onPick: (n) =>
                            setState(() => _open = n.id?.valueString),
                      );
                      if (wide) {
                        final line = Theme.of(context)
                            .colorScheme
                            .outlineVariant;
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(
                              width: _list,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  border: BorderDirectional(
                                    end: BorderSide(color: line),
                                  ),
                                ),
                                child: picker,
                              ),
                            ),
                            Expanded(
                              child: _Reader(shown!, key: ValueKey(shown.id)),
                            ),
                          ],
                        );
                      }
                      if (shown == null) return picker;
                      return _Reader(
                        shown,
                        key: ValueKey(shown.id),
                        onBack: () => setState(() => _open = null),
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The day a note belongs under, as precise as it was written and with
/// its year ([writtenDay]): "Dec 8, 2026", "Dec 2026"; "Date not
/// recorded" for none.
String _day(AppLocalizations l, ({DateTime at, FhirDateTimeBase written})? t) =>
    t == null ? l.notesNoDate : writtenDay(l, t.written);

/// The time of day a note was written; none when only the day is known.
String _time(
  AppLocalizations l,
  ({DateTime at, FhirDateTimeBase written})? t,
) => t == null || (t.written.valueString?.length ?? 0) <= 10
    ? ''
    : DateFormat.Hm(l.formatLocale).format(t.at.toLocal());

/// Not yet signed, or changed after it was: said beside the note's type
/// (composition-status).
String? _docStatus(AppLocalizations l, DocumentReference n) =>
    switch (n.docStatus?.valueString) {
      'preliminary' => l.notesPreliminary,
      'amended' => l.notesAmended,
      _ => null,
    };

/// A note's status beside its type. A draft is marked so it is not read
/// as signed (the-tinkering visit-v50: amber "Draft, not signed").
InlineSpan _badge(
  BuildContext context,
  DocumentReference n,
  String status,
  TextStyle muted,
) => n.docStatus?.valueString == 'preliminary'
    ? WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          decoration: BoxDecoration(
            color: _draftFill,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            status,
            style: const TextStyle(
              color: _draftInk,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      )
    : TextSpan(text: '· $status', style: muted);

/// visit-v50's draft mark: #fbe9c6 under #7a4b00.
const _draftFill = Color(0xFFFBE9C6);
const _draftInk = Color(0xFF7A4B00);

/// The part names a note written in the note pane starts each part with,
/// in the note's language (else the app's): the list's preview skips them.
Set<String> _partNames(({String text, String? language}) words) {
  final code = (words.language ?? '').split('-').first;
  final l = AppLocalizations.supportedLocales.any((x) => x.languageCode == code)
      ? lookupAppLocalizations(Locale(code))
      : null;
  return {
    if (l != null) ...[l.tabIntervalHistory, l.tabExam, l.tabAssessmentPlan],
  };
}

/// A note's words in the direction they are written: by the attachment's
/// language, else by the words themselves, not by the app's language.
TextDirection _direction(({String text, String? language}) t) =>
    (t.language != null
        ? Bidi.isRtlLanguage(t.language)
        : Bidi.detectRtlDirectionality(t.text))
    ? TextDirection.rtl
    : TextDirection.ltr;

/// The notes grouped by day, newest first. A row: the time; the note type
/// in bold and the author; then the note's first line, at most two lines.
class _List extends StatelessWidget {
  const _List(this.notes, {required this.selected, required this.onPick});

  final List<DocumentReference> notes;
  final DocumentReference? selected;
  final ValueChanged<DocumentReference> onPick;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final muted = chartMuted(context);
    // A band per day, pinned at the top while its notes scroll under it,
    // so a note's time is never on screen without its day.
    final days = <(String, List<Widget>)>[];
    for (final n in notes) {
      final t = noteTime(n);
      final d = _day(l, t);
      if (days.lastOrNull?.$1 != d) days.add((d, []));
      final rows = days.last.$2;
      final words = noteText(n, language: l.localeName);
      final first =
          words?.text
              .split('\n')
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty && !_partNames(words).contains(s))
              .firstOrNull ??
          '';
      final status = _docStatus(l, n);
      final current = identical(n, selected);
      rows.add(
        Material(
          color: current ? scheme.secondaryContainer : Colors.transparent,
          child: InkWell(
            onTap: () => onPick(n),
            child: Container(
              decoration: BoxDecoration(
                border: BorderDirectional(
                  start: BorderSide(
                    color: current ? scheme.primary : Colors.transparent,
                    width: 3,
                  ),
                  bottom: BorderSide(color: scheme.outlineVariant),
                ),
              ),
              padding: const EdgeInsetsDirectional.fromSTEB(11, 8, 14, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 44,
                    child: Text(
                      _time(l, t),
                      style: muted.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: n.type?.display ?? '',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (status != null) ...[
                                const TextSpan(text: ' '),
                                _badge(context, n, status, muted),
                              ],
                            ],
                          ),
                        ),
                        if (_author(n) case final a? when a.isNotEmpty)
                          Text(a, style: muted),
                        if (first.isNotEmpty)
                          Text(
                            first,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textDirection: _direction(words!),
                            style: muted,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return CustomScrollView(
      slivers: [
        for (final (day, rows) in days)
          SliverMainAxisGroup(
            slivers: [
              PinnedHeaderSliver(child: GroupBand(day)),
              SliverList.list(children: rows),
            ],
          ),
      ],
    );
  }
}

/// Who wrote a note: each author's name as given.
String? _author(DocumentReference n) => [
  for (final a in n.author ?? <Reference>[])
    if (a.display?.valueString case final d? when d.isNotEmpty) d,
].join('; ');

/// One note in full: its type, author and time, then its words as written.
/// Beside the list its heading stays put while the words scroll; in the
/// list's place, everything scrolls together.
class _Reader extends StatelessWidget {
  const _Reader(this.note, {this.onBack, super.key});

  final DocumentReference note;

  /// Back to the list, where the list is not beside the note.
  final VoidCallback? onBack;

  /// About 72 characters a line: a comfortable reading measure.
  static const _measure = 640.0;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = chartMuted(context).copyWith(fontSize: 13.5);
    final t = noteTime(note);
    final when = [_day(l, t), _time(l, t)].where((s) => s.isNotEmpty);
    final status = _docStatus(l, note);
    final words = noteText(note, language: l.localeName);
    // The writer's formatting where the note has XHTML this app reads;
    // else its plain text.
    final formatted = noteXhtml(note, language: l.localeName);
    final heading = Container(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          bottom: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.end,
        children: [
          Text(
            note.type?.display ?? '',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
          Text(
            [
              ?_author(note),
              when.join(', '),
            ].where((s) => s.isNotEmpty).join(' · '),
            style: muted,
          ),
          if (status != null && note.docStatus?.valueString == 'preliminary')
            Text.rich(_badge(context, note, status, muted))
          else if (status != null)
            Text(status, style: muted),
        ],
      ),
    );
    // The words as rows of a lazy list: a long note draws only the rows in
    // sight (a 350-line note laid out at once held a frame 163 ms on a
    // Pixel 7, 2026-12-26). Each row keeps the reading measure.
    Widget measured(Widget child, {double top = 0, double bottom = 0}) => Align(
      alignment: AlignmentDirectional.topStart,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _measure),
        child: Padding(
          padding: EdgeInsets.fromLTRB(18, top, 18, bottom),
          child: child,
        ),
      ),
    );
    final rows = <Widget Function()>[];
    if (formatted != null) {
      final direction = _direction((
        text: words?.text ?? '',
        language: formatted.language,
      ));
      for (final (i, p) in formatted.parts.indexed) {
        final name = p.name;
        rows.add(
          () => Text(
            name,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
        );
        final chunks = p.ops.isEmpty
            ? [<Map<String, dynamic>>[]]
            : noteChunks(p.ops);
        for (final (k, c) in chunks.indexed) {
          rows.add(
            () => _NoteChunk(
              key: ValueKey((note, i, k)),
              ops: c,
              direction: direction,
              first: k == 0,
            ),
          );
        }
      }
    } else if (words == null) {
      rows.add(() => Text(l.notesNoText, style: muted));
    } else {
      rows.add(
        () => SelectableText(
          words.text,
          textDirection: _direction(words),
          style: const TextStyle(fontSize: 15, height: 1.55),
        ),
      );
    }
    Widget row(int i) => measured(
      rows[i](),
      top: i == 0 ? 12 : 0,
      bottom: i == rows.length - 1 ? 20 : 0,
    );
    if (onBack == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          heading,
          Expanded(
            child: ListView.builder(
              itemCount: rows.length,
              itemBuilder: (_, i) => row(i),
            ),
          ),
        ],
      );
    }
    return ListView.builder(
      itemCount: rows.length + 2,
      itemBuilder: (_, i) => switch (i) {
        0 => Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: onBack,
            icon: const BackButtonIcon(),
            label: Text(l.notesAll),
          ),
        ),
        1 => heading,
        _ => row(i - 2),
      },
    );
  }
}

/// A piece of one part of a note, as written: its lines with their
/// formatting, read only, in the same editor that wrote them, so nothing
/// is drawn differently from how it was typed. A part is cut into pieces
/// only where the cut changes nothing on screen (noteChunks). The first
/// piece of a part sits just under the part's name; parts are 12 apart.
class _NoteChunk extends StatefulWidget {
  const _NoteChunk({
    required this.ops,
    required this.direction,
    required this.first,
    super.key,
  });

  final List<Map<String, dynamic>> ops;
  final TextDirection direction;
  final bool first;

  @override
  State<_NoteChunk> createState() => _NoteChunkState();
}

class _NoteChunkState extends State<_NoteChunk> {
  late final QuillController _controller = QuillController(
    // A part with a name and no words (another writer's) is an empty
    // document: flutter_quill refuses an empty one from JSON.
    document: widget.ops.isEmpty ? Document() : Document.fromJson(widget.ops),
    selection: const TextSelection.collapsed(offset: 0),
    readOnly: true,
  );
  final _focus = FocusNode();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: widget.first ? 2 : 0),
    child: Directionality(
      textDirection: widget.direction,
      child: QuillEditor(
        controller: _controller,
        focusNode: _focus,
        scrollController: _scroll,
        config: const QuillEditorConfig(
          scrollable: false,
          transformLink: keepNoteLink,
          onLaunchUrl: openNoteLink,
        ),
      ),
    ),
  );
}
