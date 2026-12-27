import 'package:flutter/widgets.dart';
import 'package:flutter_quill/flutter_quill.dart'
    show Document, QuillController, QuillEditor, QuillEditorConfig;
import 'package:scarab/features/chart/widgets/write_pane.dart'
    show keepNoteLink, openNoteLink;

/// A piece of one part of a note, as written: its lines with their
/// formatting, read only, in the same editor that wrote them, so nothing
/// is drawn differently from how it was typed. A part is cut into pieces
/// only where the cut changes nothing on screen (noteChunks).
class NotePiece extends StatefulWidget {
  /// One piece ([ops]) of a note part, in the note's [direction].
  const NotePiece({
    required this.ops,
    required this.direction,
    super.key,
  });

  /// The lines to show.
  final List<Map<String, dynamic>> ops;

  /// Which way the note's words run.
  final TextDirection direction;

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
  Widget build(BuildContext context) => Directionality(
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
  );
}
