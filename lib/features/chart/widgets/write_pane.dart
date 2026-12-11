import 'package:material_ui/material_ui.dart';
import 'package:scarab/l10n/l10n.dart';

enum _NoteType { progress, procedure, criticalCare }

/// The note being written. Held by the chart, not the pane, so hiding the
/// pane ("Hide note", the close button) keeps what was typed (visit-v48);
/// saving a note is a later step.
class NoteDraft {
  _NoteType _type = _NoteType.progress;

  /// The part last shown, so the note reopens where it was left.
  int _tab = 0;
  final List<TextEditingController> _parts = List.generate(
    3,
    (_) => TextEditingController(),
  );

  void dispose() {
    for (final c in _parts) {
      c.dispose();
    }
  }
}

/// The note being written, docked beside or under the chart (never over
/// it). A progress note has three parts, one tab each; the other note
/// types only show where they will be written.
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

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  String _name(AppLocalizations l, _NoteType t) => switch (t) {
    _NoteType.progress => l.noteProgress,
    _NoteType.procedure => l.noteProcedure,
    _NoteType.criticalCare => l.noteCriticalCare,
  };

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final tabs = [l.tabIntervalHistory, l.tabExam, l.tabAssessmentPlan];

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
                value: widget.draft._type,
                isExpanded: true,
                onChanged: (t) => setState(() => widget.draft._type = t!),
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

    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: BorderDirectional(
          start: BorderSide(color: scheme.outlineVariant),
          top: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      child: widget.draft._type != _NoteType.progress
          ? ListView(
              children: [
                head,
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(l.noteTypeNotBuilt),
                ),
              ],
            )
          : Column(
              children: [
                head,
                TabBar(
                  controller: _tabs,
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  tabs: [for (final t in tabs) Tab(text: t)],
                ),
                Expanded(
                  child: TabBarView(
                    controller: _tabs,
                    children: [
                      for (final (i, t) in tabs.indexed)
                        Padding(
                          padding: const EdgeInsets.all(12),
                          // The tab names the box (visit-v44); a screen
                          // reader is told it too.
                          child: Semantics(
                            label: t,
                            child: TextField(
                              controller: widget.draft._parts[i],
                              expands: true,
                              maxLines: null,
                              textAlignVertical: TextAlignVertical.top,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
