import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/features/chart/widgets/chart_card.dart';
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
                  if (list.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(l.notesNone, style: chartMuted(context)),
                    );
                  }
                  return LayoutBuilder(
                    builder: (context, size) {
                      final wide = size.maxWidth >= _wide;
                      final open = list
                          .where((n) => n.id?.valueString == _open)
                          .firstOrNull;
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
    final day = DateFormat.MMMd(l.formatLocale);
    final hm = DateFormat.Hm(l.formatLocale);
    final rows = <Widget>[];
    String? last;
    for (final n in notes) {
      final at = noteTime(n).toLocal();
      final d = day.format(at);
      if (d != last) {
        rows.add(GroupBand(d));
        last = d;
      }
      final first =
          (noteText(n) ?? '')
              .split('\n')
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .firstOrNull ??
          '';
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
                      hm.format(at),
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
                        Text(
                          n.type?.display ?? '',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        if (_author(n) case final a? when a.isNotEmpty)
                          Text(a, style: muted),
                        if (first.isNotEmpty)
                          Text(
                            first,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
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
    return ListView(children: rows);
  }
}

/// Who wrote a note: each author's name as given.
String? _author(DocumentReference n) => [
  for (final a in n.author ?? <Reference>[])
    if (a.display?.valueString case final d? when d.isNotEmpty) d,
].join('; ');

/// One note in full: its type, author and time, then its words as written.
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
    final at = noteTime(note).toLocal();
    final when =
        '${DateFormat.MMMd(l.formatLocale).format(at)}, '
        '${DateFormat.Hm(l.formatLocale).format(at)}';
    final text = noteText(note);
    return ListView(
      children: [
        if (onBack != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: onBack,
              icon: const BackButtonIcon(),
              label: Text(l.notesAll),
            ),
          ),
        Container(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
          decoration: BoxDecoration(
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
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                [?_author(note), when].where((s) => s.isNotEmpty).join(' · '),
                style: muted,
              ),
            ],
          ),
        ),
        Align(
          alignment: AlignmentDirectional.topStart,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _measure),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
              child: SelectableText(
                text ?? l.notesNoText,
                style: text == null
                    ? muted
                    : const TextStyle(fontSize: 15, height: 1.55),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
