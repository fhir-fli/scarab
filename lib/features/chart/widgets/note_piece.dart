import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:flutter/widgets.dart';
import 'package:flutter_quill/flutter_quill.dart'
    show Document, QuillController, QuillEditor, QuillEditorConfig;
import 'package:scarab/core/fhir/note_xhtml.dart'
    show NoteXhtmlRefusal, noteCopiedKey, noteCopiedLabel;
import 'package:scarab/features/chart/widgets/write_pane.dart'
    show copiedStyle, keepNoteLink, openNoteLink;
import 'package:scarab/shared/widgets/text_menu.dart' show scarabNoteMenu;

/// A piece of one part of a note, as written: its lines with their
/// formatting, read only, in the same editor that wrote them, so nothing
/// is drawn differently from how it was typed. A part is cut into pieces
/// only where the cut changes nothing on screen (noteChunks). Copied words
/// are shaded; tapping them tells where they came from.
class NotePiece extends StatefulWidget {
  /// One piece ([ops]) of a note part, in the note's [direction].
  const NotePiece({
    required this.ops,
    required this.direction,
    this.onSource,
    this.onSelected,
    super.key,
  });

  /// The lines to show.
  final List<Map<String, dynamic>> ops;

  /// Which way the note's words run.
  final TextDirection direction;

  /// Called with a copied run's source when it is tapped.
  final ValueChanged<String>? onSource;

  /// Called with the words selected in this piece (as the editor keeps
  /// them), or null when none are.
  final ValueChanged<List<Map<String, dynamic>>?>? onSelected;

  @override
  State<NotePiece> createState() => _NotePieceState();
}

class _NotePieceState extends State<NotePiece> {
  late final QuillController _controller = QuillController(
    // A part with a name and no words (another writer's) is an empty
    // document: flutter_quill refuses an empty one from JSON.
    document: widget.ops.isEmpty ? Document() : Document.fromJson(widget.ops),
    selection: const TextSelection.collapsed(offset: 0),
    readOnly: true,
  )..addListener(_selected);
  final _focus = FocusNode();
  final _scroll = ScrollController();
  bool _had = false;

  void _selected() {
    final s = _controller.selection;
    final has = s.isValid && !s.isCollapsed;
    if (!has && !_had) return;
    _had = has;
    widget.onSelected?.call(
      has
          ? _controller.document
                .toDelta()
                .slice(s.start, s.end)
                .toJson()
                .cast<Map<String, dynamic>>()
          : null,
    );
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_selected)
      ..dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: widget.direction,
    child: QuillEditor(
      controller: _controller,
      focusNode: _focus,
      scrollController: _scroll,
      config: QuillEditorConfig(
        contextMenuBuilder: scarabNoteMenu,
        scrollable: false,
        transformLink: keepNoteLink,
        onLaunchUrl: openNoteLink,
        customStyleBuilder: copiedStyle(context),
        customRecognizerBuilder: (attribute, leaf) {
          // A link inside copied words still opens as a link.
          if (attribute.key != noteCopiedKey ||
              attribute.value is! String ||
              leaf.style.attributes.containsKey('link')) {
            return null;
          }
          final String source;
          try {
            source = noteCopiedLabel(attribute.value as String);
          } on NoteXhtmlRefusal {
            return null;
          }
          return TapGestureRecognizer()
            ..onTap = () => widget.onSource?.call(source);
        },
      ),
    ),
  );
}
