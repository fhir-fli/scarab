import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show Bidi, DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/core/fhir/note_xhtml.dart' show noteChunks;
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/features/chart/note_copy.dart';
import 'package:scarab/features/chart/screens/chart_screen.dart' show ChartNav;
import 'package:scarab/features/chart/widgets/chart_card.dart';
import 'package:scarab/features/chart/widgets/note_piece.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/widgets/text_menu.dart';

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
///
/// The heading has Copy (the whole note's words to Scarab's own clipboard,
/// scarab_clipboard.dart, which never reaches the phone's; a whole note as
/// WhatsApp and Google Messages copy a whole message) and, on a signed
/// note, Copy into my note (the-tinkering visit-v55, accepted 2026-12-27):
/// the words selected in the note, or the whole note, go into the note
/// being written, marked with where they came from.
class _Reader extends StatefulWidget {
  const _Reader(this.note, {this.onBack, super.key});

  final DocumentReference note;

  /// Back to the list, where the list is not beside the note.
  final VoidCallback? onBack;

  @override
  State<_Reader> createState() => _ReaderState();
}

class _ReaderState extends State<_Reader> {
  /// About 72 characters a line: a comfortable reading measure.
  static const _measure = 640.0;

  /// How long a button says it did its work (visit-v55: 2 s).
  static const _told = Duration(seconds: 2);

  /// The words selected in the note, if any.
  List<Map<String, dynamic>>? _picked;
  Object? _pickedIn;

  bool _copied = false;
  bool _copiedInto = false;
  Timer? _copiedTimer;
  Timer? _intoTimer;

  @override
  void dispose() {
    _copiedTimer?.cancel();
    _intoTimer?.cancel();
    super.dispose();
  }

  void _copy(String text) {
    unawaited(Clipboard.setData(ClipboardData(text: text)));
    _copiedTimer?.cancel();
    setState(() => _copied = true);
    _copiedTimer = Timer(_told, () {
      if (mounted) setState(() => _copied = false);
    });
  }

  Future<void> _copyInto(AppLocalizations l, ChartNav nav) async {
    final from = widget.note.id?.valueString;
    if (from == null) return;
    final ops = _picked ?? wholeNote(widget.note, language: l.localeName);
    final done = await nav.copyIntoNote!(
      ops,
      l.notesCopiedFrom(noteSource(l, widget.note)),
      from: from,
    );
    if (!done || !mounted) return;
    _intoTimer?.cancel();
    setState(() => _copiedInto = true);
    _intoTimer = Timer(_told, () {
      if (mounted) setState(() => _copiedInto = false);
    });
  }

  void _showSource(String source) {
    // A snack bar shows 4 s, as long as visit-v55 shows a source.
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(source)));
  }

  void _selected(Object piece, List<Map<String, dynamic>>? ops) {
    if (ops != null) {
      _picked = ops;
      _pickedIn = piece;
    } else if (_pickedIn == piece) {
      _picked = null;
      _pickedIn = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final note = widget.note;
    final onBack = widget.onBack;
    final l = context.l10n;
    final nav = ChartNav.maybeOf(context);
    final muted = chartMuted(context).copyWith(fontSize: 13.5);
    final t = noteTime(note);
    final when = [_day(l, t), _time(l, t)].where((s) => s.isNotEmpty);
    final status = _docStatus(l, note);
    final words = noteText(note, language: l.localeName);
    // The writer's formatting where the note has XHTML this app reads;
    // else its plain text.
    final formatted = noteXhtml(note, language: l.localeName);
    final sources = formatted == null
        ? const <String>[]
        : copiedSources([for (final p in formatted.parts) ...p.ops]);
    final signed = const {
      'final',
      'amended',
    }.contains(note.docStatus?.valueString ?? 'final');
    final plain = words?.text ?? '';
    final buttons = [
      if (plain.trim().isNotEmpty)
        TextButton.icon(
          onPressed: () => _copy(plain),
          icon: const Icon(Icons.copy_outlined, size: 20),
          label: Text(_copied ? l.notesCopied : l.notesCopy),
        ),
      // A stored note has an id: the record made at signing names it.
      if (signed &&
          nav?.copyIntoNote != null &&
          note.id?.valueString != null &&
          plain.trim().isNotEmpty)
        TextButton.icon(
          onPressed: () => unawaited(_copyInto(l, nav!)),
          icon: const Icon(Icons.post_add, size: 20),
          label: Text(_copiedInto ? l.notesCopiedInto : l.notesCopyInto),
        ),
    ];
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              Text(
                note.type?.display ?? '',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                [
                  ?_author(note),
                  when.join(', '),
                ].where((s) => s.isNotEmpty).join(' · '),
                style: muted,
              ),
              if (status != null &&
                  note.docStatus?.valueString == 'preliminary')
                Text.rich(_badge(context, note, status, muted))
              else if (status != null)
                Text(status, style: muted),
            ],
          ),
          if (buttons.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Wrap(spacing: 4, runSpacing: 0, children: buttons),
            ),
          if (sources.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(l.notesHasCopied(sources.join('; ')), style: muted),
            ),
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
    // Each row: how to build it, and the room above it.
    final rows = <({Widget Function() build, double top})>[];
    if (formatted != null) {
      final direction = _direction((
        text: words?.text ?? '',
        language: formatted.language,
      ));
      for (final (i, p) in formatted.parts.indexed) {
        final name = p.name;
        // The name runs the way the note's words do: in a right-to-left
        // note it sits at the right, over its words. Parts are 12 apart.
        rows.add((
          build: () => Directionality(
            textDirection: direction,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                name,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          top: 12,
        ));
        final chunks = p.ops.isEmpty
            ? [<Map<String, dynamic>>[]]
            : noteChunks(p.ops);
        for (final (k, c) in chunks.indexed) {
          rows.add((
            build: () => NotePiece(
              key: ValueKey((note, i, k)),
              ops: c,
              direction: direction,
              onSource: _showSource,
              onSelected: (ops) => _selected((i, k), ops),
            ),
            top: k == 0 ? 2 : 0,
          ));
        }
      }
    } else if (words == null) {
      rows.add((build: () => Text(l.notesNoText, style: muted), top: 12));
    } else {
      rows.add((
        build: () => SelectableText(
          contextMenuBuilder: scarabTextMenu,
          words.text,
          textDirection: _direction(words),
          style: const TextStyle(fontSize: 15, height: 1.55),
        ),
        top: 12,
      ));
    }
    Widget row(int i) => measured(
      rows[i].build(),
      top: rows[i].top,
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
