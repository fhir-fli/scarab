import 'package:fhir_r4/fhir_r4.dart' show FhirXhtml;
import 'package:xml/xml.dart';

/// A note's formatted text as FHIR XHTML, and back to the editor's form.
///
/// The editor (flutter_quill) keeps a note as a list of Quill Delta
/// operations. A note is saved as XHTML that a FHIR narrative may hold:
/// R4B narrative.html allows "bold, italic, underline, strikethrough, font
/// color, family and size, background color, text alignment" as inline
/// `style` attributes, and txt-1 limits the elements (R4B
/// `profiles-types.json`, Narrative.div). Every format the note editor
/// offers maps to one element or one style property here, so a note comes
/// back exactly as it was written (note_xhtml_test.dart).
///
/// Nothing is dropped or changed on the way: a value this file cannot write
/// safely is refused with a [NoteXhtmlRefusal], never cleaned, because a
/// note quietly changed is a changed record. Pictures are not taken yet:
/// a photo will be its own Media record that a note links to (Grey
/// 2026-12-26), and how a restricted photo shows in a note waits on the
/// photo review work.

/// Why a note could not be turned into XHTML, or XHTML into a note.
class NoteXhtmlRefusal implements Exception {
  const NoteXhtmlRefusal(this.reason);

  final String reason;

  @override
  String toString() => 'NoteXhtmlRefusal: $reason';
}

const _xhtmlNamespace = 'http://www.w3.org/1999/xhtml';

/// Quill's named sizes as Quill.js's own stylesheet sets them
/// (quill.snow.css: .ql-size-small 0.75em, -large 1.5em, -huge 2.5em).
const _namedSizes = {'small': '0.75em', 'large': '1.5em', 'huge': '2.5em'};

/// Quill.js indents a line 3em a step (quill.snow.css .ql-indent-N).
const _indentStep = 3;

/// The deepest indent the editor makes: flutter_quill 11.6.0 indents only
/// while the level is below 5 (quill_controller.dart, indentSelection).
const _deepest = 5;

/// The item around a list for a level the note skips: no bullet of its own.
const _wrapperStyle = 'list-style-type: none';

/// Sizes a number may take, in px (flutter_quill stores a picked number
/// size as a double, font_size_button.dart and common/utils/font.dart).
const _largestSize = 200;
final _px = RegExp(r'^(\d{1,3}(\.\d{1,2})?)px$');

/// Font names: words joined by single spaces, hyphens or ", ", nothing
/// that could end the CSS value or start another.
final _fontFamily = RegExp(r'^[A-Za-z0-9]+(?:(?:, | |-)[A-Za-z0-9]+){0,15}$');

/// The only colour form the editor writes: flutter_colorpicker's
/// colorToHex, `#AARRGGBB` upper case.
final _quillHex = RegExp(r'^#[0-9A-F]{8}$');
final _cssHex = RegExp(r'^#([0-9a-f]{6})$');
final _cssRgba = RegExp(
  r'^rgba\((\d{1,3}), (\d{1,3}), (\d{1,3}), (0\.\d{4}|0|1)\)$',
);
final _indentStyle = RegExp(r'^(\d{1,2})em$');
final _characterReference = RegExp('&#(x?)([0-9A-Fa-f]+);');
final _foreignEntity = RegExp(
  r'&(?!(?:amp|lt|gt|quot|apos|#[0-9]{1,7}|#x[0-9A-Fa-f]{1,6});)[^;\s]*;?',
);

/// Links a note may hold: a web page, or a record on our own server by
/// its relative reference (R4B references.html, "Type/id").
final _webLink = RegExp(r'^https?://[^\s<>"]+$');
final _recordLink = RegExp(r'^[A-Z][A-Za-z]{1,63}/[A-Za-z0-9\-.]{1,64}$');

const _inlineKeys = <String>{
  'bold',
  'italic',
  'underline',
  'strike',
  'color',
  'background',
  'size',
  'font',
  'link',
  noteCopiedKey,
};

/// The format marking words copied from another note into this one. Its
/// value is the copy's key, the id of the note copied from, then the
/// label of where the words came from, a space between each
/// ("k3f9a2c1zz 1a2b-3c Copied from Progress note, Dr. B. Osei, Dec 7,
/// 2026, 08:15"): the key keeps one copy apart from the next, even two
/// from the same note that touch, or one copy over several lines, so an
/// edit takes the mark off its own copy only (visit-v55: a span a copy).
/// The note's id is what the record made at signing names as the source
/// (Provenance.entity.what; Tsou 2017 recommendation 2, provenance
/// readily available). Written as
/// `<span class="copied key from-id" title="label">`, one span a line
/// of the copy: `class` and `title` are allowed
/// on any narrative element (R4B txt-1; fhir_r4 FhirXhtml, from the Java
/// XhtmlValidator's HTML_ATTRIBUTES). Copied text stays marked once signed
/// (Grey 2026-12-27; Epic marks copied text the same way, and the
/// copy-paste task force asks that copied material be identifiable,
/// Tsou 2017, PMID 28074211).
const noteCopiedKey = 'copied';

/// The class a copied run's span carries, before its key.
const _copiedClass = 'copied';

/// A copy's key: letters and digits, made by noteCopyKey.
final _copyKey = RegExp(r'^[a-z0-9]{6,16}$');

/// A FHIR id (R4B datatypes, id: `[A-Za-z0-9\-\.]{1,64}`), the note
/// copied from.
final _sourceId = RegExp(r'^[A-Za-z0-9\-.]{1,64}$');

/// A copied span's class: "copied", the copy's key, then "from-" and the
/// id of the note copied from.
final _copiedSpanClass = RegExp(
  r'^copied ([a-z0-9]{6,16}) from-([A-Za-z0-9\-.]{1,64})$',
);

/// The longest label a copied run may carry.
const _longestLabel = 300;

const _blockKeys = {'header', 'list', 'indent', 'align', 'direction'};

/// [ops], a Quill Delta's operations, as one XHTML `div`.
///
/// Throws a [NoteXhtmlRefusal] for any insert, format or value this file
/// does not write, and if the result is not a legal narrative.
String deltaToXhtml(List<Map<String, dynamic>> ops) {
  final out = StringBuffer('<div xmlns="$_xhtmlNamespace">');
  _writeBlocks(ops, out);
  out.write('</div>');
  return _legal(out.toString());
}

/// A note in named parts (a progress note's Interval history, Physical
/// exam, Assessment and plan) as one XHTML div: each part a div of its
/// own, its name the first line as an h2, then its words. A part with no
/// words is left out, as the plain-text copy leaves it out.
String notePartsToXhtml(
  List<({String name, List<Map<String, dynamic>> ops})> parts,
) {
  final out = StringBuffer('<div xmlns="$_xhtmlNamespace">');
  for (final part in parts) {
    if (_plain(part.ops).trim().isEmpty) continue;
    out.write('<div><h2>${_escape(_checked(part.name))}</h2>');
    _writeBlocks(part.ops, out);
    out.write('</div>');
  }
  out.write('</div>');
  return _legal(out.toString());
}

/// The parts of a note [notePartsToXhtml] wrote, each name with its words
/// in the editor's form. Refused, like [xhtmlToDelta], when anything in
/// it is not what [notePartsToXhtml] writes.
List<({String name, List<Map<String, dynamic>> ops})> xhtmlToNoteParts(
  String xhtml,
) {
  final div = _rootDiv(xhtml);
  final parts = <({String name, List<Map<String, dynamic>> ops})>[];
  for (final node in div.children) {
    if (node is XmlText && node.value.trim().isEmpty) continue;
    if (node is! XmlElement ||
        node.name.local != 'div' ||
        node.attributes.isNotEmpty) {
      throw const NoteXhtmlRefusal('a part that is not a plain div');
    }
    final kids = [
      for (final k in node.children)
        if (!(k is XmlText && k.value.trim().isEmpty)) k,
    ];
    final head = kids.firstOrNull;
    if (head is! XmlElement ||
        head.name.local != 'h2' ||
        head.attributes.isNotEmpty ||
        head.children.any((c) => c is! XmlText)) {
      throw const NoteXhtmlRefusal('a part without its name first');
    }
    final ops = <Map<String, dynamic>>[];
    _readBlocks(kids.skip(1), ops);
    parts.add((name: head.innerText, ops: _merged(ops)));
  }
  return parts;
}

/// The words of [ops] with no formatting.
String _plain(List<Map<String, dynamic>> ops) => [
  for (final op in ops)
    if (op['insert'] case final String text) text,
].join();

String _legal(String xhtml) {
  final problems = FhirXhtml.narrativeProblems(xhtml, requireContent: false);
  if (problems.isNotEmpty) {
    throw NoteXhtmlRefusal('not a legal narrative: ${problems.join('; ')}');
  }
  return xhtml;
}

void _writeBlocks(List<Map<String, dynamic>> ops, StringBuffer out) {
  final lines = _lines(ops);
  final open = <({String tag, int indent})>[];

  void closeListsAbove(int indent) {
    while (open.isNotEmpty && open.last.indent > indent) {
      out.write('</li></${open.removeLast().tag}>');
    }
  }

  for (final line in lines) {
    final list = line.block['list'] as String?;
    final indent = (line.block['indent'] as int?) ?? 0;
    if (list == null) {
      closeListsAbove(-1);
      final header = line.block['header'] as int?;
      final tag = header == null ? 'p' : 'h$header';
      out
        ..write('<$tag${_blockAttributes(line.block, paddedBy: indent)}>')
        ..write(_inline(line.runs))
        ..write('</$tag>');
      continue;
    }
    final tag = list == 'ordered' ? 'ol' : 'ul';
    closeListsAbove(indent);
    if (open.isNotEmpty && open.last.indent == indent) {
      if (open.last.tag == tag) {
        out.write('</li>');
      } else {
        out.write('</li></${open.removeLast().tag}>');
      }
    }
    // Opens the list at [indent], and one around it for each level the
    // line skips: a level with no line of its own is an item marked with
    // no bullet that holds only the inner list, which reads back as no
    // line (see _readList). An empty item of the note's own has no mark.
    while (open.isEmpty || open.last.indent < indent) {
      final level = open.isEmpty ? 0 : open.last.indent + 1;
      final levelTag = level == indent ? tag : 'ul';
      out.write('<$levelTag>');
      open.add((tag: levelTag, indent: level));
      if (level < indent) out.write('<li style="$_wrapperStyle">');
    }
    out
      ..write('<li${_blockAttributes(line.block, paddedBy: 0)}>')
      ..write(_inline(line.runs));
  }
  closeListsAbove(-1);
}

typedef _Run = ({String text, Map<String, dynamic> attributes});
typedef _Line = ({List<_Run> runs, Map<String, dynamic> block});

List<_Line> _lines(List<Map<String, dynamic>> ops) {
  final lines = <_Line>[];
  var runs = <_Run>[];
  for (final op in ops) {
    if (op.keys.any((k) => k != 'insert' && k != 'attributes')) {
      throw NoteXhtmlRefusal('not an insert: $op');
    }
    final insert = op['insert'];
    if (insert is! String) {
      throw NoteXhtmlRefusal('only text is written, not $insert');
    }
    final attributes = Map<String, dynamic>.of(
      (op['attributes'] as Map?)?.cast<String, dynamic>() ?? const {},
    );
    final unknown = attributes.keys.where(
      (k) => !_inlineKeys.contains(k) && !_blockKeys.contains(k),
    );
    if (unknown.isNotEmpty) {
      throw NoteXhtmlRefusal('format not written: ${unknown.join(', ')}');
    }
    final parts = insert.split('\n');
    for (var i = 0; i < parts.length; i++) {
      _checked(parts[i]);
      if (parts[i].isNotEmpty) {
        final inline = {
          for (final e in attributes.entries)
            if (_inlineKeys.contains(e.key)) e.key: e.value,
        };
        if (attributes.keys.any(_blockKeys.contains)) {
          throw NoteXhtmlRefusal('a line format on text: $attributes');
        }
        runs.add((text: parts[i], attributes: inline));
      }
      if (i < parts.length - 1) {
        // flutter_quill keeps text formats off line ends (formatting a
        // whole line leaves its "\n" plain); one there has no place in
        // XHTML, so it is refused rather than lost.
        if (attributes.keys.any(_inlineKeys.contains)) {
          throw NoteXhtmlRefusal('a text format on a line end: $attributes');
        }
        lines.add((runs: runs, block: _block(attributes)));
        runs = <_Run>[];
      }
    }
  }
  if (runs.isNotEmpty) {
    throw const NoteXhtmlRefusal('the last line has no line end');
  }
  return lines;
}

Map<String, dynamic> _block(Map<String, dynamic> attributes) {
  final block = <String, dynamic>{};
  for (final e in attributes.entries) {
    if (!_blockKeys.contains(e.key)) continue;
    final ok = switch (e.key) {
      'header' => _intIn(e.value, 1, 6),
      'list' => e.value == 'bullet' || e.value == 'ordered',
      'indent' => _intIn(e.value, 1, _deepest),
      'align' => const {'center', 'right', 'justify'}.contains(e.value),
      'direction' => e.value == 'rtl',
      _ => false,
    };
    if (!ok) throw NoteXhtmlRefusal('line format ${e.key}: ${e.value}');
    block[e.key] = e.value;
  }
  if (block.containsKey('header') && block.containsKey('list')) {
    throw const NoteXhtmlRefusal('a heading in a list');
  }
  return block;
}

bool _intIn(Object? v, int low, int high) => v is int && v >= low && v <= high;

String _blockAttributes(Map<String, dynamic> block, {required int paddedBy}) {
  final style = [
    if (block['align'] != null) 'text-align: ${block['align']}',
    if (paddedBy > 0) 'padding-left: ${paddedBy * _indentStep}em',
  ];
  return [
    if (block['direction'] == 'rtl') ' dir="rtl"',
    if (style.isNotEmpty) ' style="${style.join('; ')}"',
  ].join();
}

String _inline(List<_Run> runs) {
  final out = StringBuffer();
  for (final run in runs) {
    final a = run.attributes;
    var html = _escape(run.text);
    final decoration = [
      if (a['underline'] == true) 'underline',
      if (a['strike'] == true) 'line-through',
    ];
    final style = <String>[
      if (decoration.isNotEmpty) 'text-decoration: ${decoration.join(' ')}',
      if (a['color'] != null) 'color: ${_cssColor(a['color'])}',
      if (a['background'] != null)
        'background-color: ${_cssColor(a['background'])}',
      if (a['size'] != null) 'font-size: ${_cssSize(a['size'])}',
      if (a['font'] != null) 'font-family: ${_cssFont(a['font'])}',
    ];
    for (final key in const ['underline', 'strike', 'bold', 'italic']) {
      final v = a[key];
      if (v != null && v != true) throw NoteXhtmlRefusal('$key: $v');
    }
    if (style.isNotEmpty) {
      html = '<span style="${style.join('; ')}">$html</span>';
    }
    if (a['italic'] == true) html = '<i>$html</i>';
    if (a['bold'] == true) html = '<b>$html</b>';
    if (a['link'] != null) {
      html = '<a href="${_escape(_link(a['link']))}">$html</a>';
    }
    if (a[noteCopiedKey] != null) {
      final (key, source, label) = _copied(a[noteCopiedKey]);
      html =
          '<span class="$_copiedClass $key from-$source" '
          'title="${_escape(label)}">$html</span>';
    }
    out.write(html);
  }
  return out.toString();
}

/// XML's own escapes only: XHTML in FHIR is plain XML, so HTML's named
/// entities such as &nbsp; are not allowed (R4B narrative.html).
String _escape(String text) =>
    _checked(text)
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;');

/// Whether [link] is a web address (http or https), the only kind a
/// tapped note link opens; a record link ("Patient/123") has no screen
/// to open yet.
bool noteWebLink(String link) => _webLink.hasMatch(link);

/// Whether every character of [text] may stand in a note (XML 1.0's Char
/// production, carriage return excepted; see [noteOpsKept]).
bool noteTextAllowed(String text) => text.runes.every(_allowed);

/// Whether a note may link to [link]: a web address (http or https) or a
/// record here ("Patient/123"); nothing else is written (note_xhtml.dart).
bool noteLinkAllowed(String link) {
  try {
    return _link(link) == link;
  } on NoteXhtmlRefusal {
    return false;
  }
}

String _link(Object? value) {
  if (value is String &&
      _checked(value) == value &&
      (_webLink.hasMatch(value) || _recordLink.hasMatch(value))) {
    return value;
  }
  throw NoteXhtmlRefusal('link not allowed: $value');
}

/// [_quillHex] as CSS: opaque colours as `#rrggbb`, others as `rgba(...)`
/// with the alpha to 4 places, which reads back to the same byte.
String _cssColor(Object? value) {
  if (value is! String || !_quillHex.hasMatch(value)) {
    throw NoteXhtmlRefusal('colour: $value');
  }
  final hex = value.substring(1).toLowerCase();
  final alpha = int.parse(hex.substring(0, 2), radix: 16);
  final rgb = hex.substring(2);
  if (alpha == 255) return '#$rgb';
  int channel(int i) => int.parse(rgb.substring(i, i + 2), radix: 16);
  final a = alpha == 0 ? '0' : (alpha / 255).toStringAsFixed(4);
  return 'rgba(${channel(0)}, ${channel(2)}, ${channel(4)}, $a)';
}

String _cssSize(Object? value) {
  final named = _namedSizes[value];
  if (named != null) return named;
  if (value is double && value > 0 && value <= _largestSize) {
    final px = value == value.truncateToDouble()
        ? '${value.toInt()}'
        : '$value';
    if (_px.hasMatch('${px}px')) return '${px}px';
  }
  throw NoteXhtmlRefusal('size: $value');
}

/// A copied run's value as its key, the id of the note copied from, and
/// its label.
(String, String, String) _copied(Object? value) {
  if (value is String) {
    final first = value.indexOf(' ');
    final second = first < 0 ? -1 : value.indexOf(' ', first + 1);
    if (second > 0) {
      final key = value.substring(0, first);
      final source = value.substring(first + 1, second);
      if (_copyKey.hasMatch(key) && _sourceId.hasMatch(source)) {
        return (key, source, _label(value.substring(second + 1)));
      }
    }
  }
  throw NoteXhtmlRefusal('copied: $value');
}

/// The label of a copied run's [value] (see [noteCopiedKey]).
String noteCopiedLabel(String value) => _copied(value).$3;

/// The id of the note a copied run's [value] was copied from (see
/// [noteCopiedKey]).
String noteCopiedSource(String value) => _copied(value).$2;

/// A copied run's label: words on one line, not too long.
String _label(Object? value) {
  if (value is String &&
      value.trim().isNotEmpty &&
      value.length <= _longestLabel &&
      !value.contains('\n') &&
      !value.contains('\t') &&
      _checked(value) == value) {
    return value;
  }
  throw NoteXhtmlRefusal('copied label: $value');
}

String _cssFont(Object? value) {
  if (value is String && _fontFamily.hasMatch(value)) return value;
  throw NoteXhtmlRefusal('font: $value');
}

/// [ops] with everything [deltaToXhtml] would refuse taken out: pictures
/// and other embeds, characters XML cannot hold, and each format or value
/// it does not write (a size pasted as the text "16" is kept as 16).
///
/// The editor applies this to what is on screen, so what a writer sees is
/// what is saved: formats arrive from pasted web pages, keyboard
/// shortcuts and the editor's own link-making, not only from the
/// formatting row.
List<Map<String, dynamic>> noteOpsKept(List<Map<String, dynamic>> ops) {
  final kept = <Map<String, dynamic>>[];
  for (final op in ops) {
    final insert = op['insert'];
    if (insert is! String) continue;
    final text = String.fromCharCodes(
      insert.runes.where(_allowed),
    );
    if (text.isEmpty) continue;
    final attributes =
        (op['attributes'] as Map?)?.cast<String, dynamic>() ?? const {};
    // A line end carries line formats, text carries text formats
    // (_lines); an op holding both is split so each keeps its own.
    final pieces = RegExp('\n|[^\n]+').allMatches(text).map((m) => m[0]!);
    for (final piece in pieces) {
      final line = piece == '\n';
      final formats = <String, dynamic>{};
      for (final e in attributes.entries) {
        final value = _keptValue(e.key, e.value, line: line);
        if (value != null) formats[e.key] = value;
      }
      if (line &&
          formats.containsKey('header') &&
          formats.containsKey('list')) {
        formats.remove('header');
      }
      final last = kept.lastOrNull;
      if (last != null &&
          !line &&
          last['insert'] != '\n' &&
          _sameFormats(last['attributes'] as Map?, formats)) {
        last['insert'] = '${last['insert']}$piece';
        continue;
      }
      kept.add({
        'insert': piece,
        if (formats.isNotEmpty) 'attributes': formats,
      });
    }
  }
  if (kept.isEmpty || kept.last['insert'] != '\n') kept.add({'insert': '\n'});
  return kept;
}

bool _sameFormats(Map<dynamic, dynamic>? a, Map<String, dynamic> b) {
  final x = a ?? const {};
  return x.length == b.length && b.entries.every((e) => x[e.key] == e.value);
}

/// Whether [deltaToXhtml] writes format [key] with [value] as it is, on
/// text or on a line end: an edit bringing only such formats needs no
/// keeping (noteOpsKept).
bool noteFormatKept(String key, Object? value) =>
    _keptValue(key, value, line: false) == value ||
    _keptValue(key, value, line: true) == value;

const _tryText = 'x';

/// [css] ("#rgb", "#rrggbb", any case) as Quill's "#AARRGGBB", opaque.
String? _quillColour(String css) {
  final short = RegExp(r'^#([0-9a-fA-F]{3})$').firstMatch(css);
  if (short != null) {
    return '#FF${short[1]!.split('').map((c) => '$c$c').join()}'.toUpperCase();
  }
  final long = RegExp(r'^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$').firstMatch(css);
  if (long == null) return null;
  final hex = long[1]!.toUpperCase();
  return hex.length == 6 ? '#FF$hex' : '#$hex';
}

/// Keyed by the value's type as well: 16 and 16.0 are equal in Dart, but
/// only the double is a size the writer keeps.
final _keptCache = <String, Object?>{};

/// [value] if [deltaToXhtml] writes format [key] with it on a line end
/// ([line]) or on text, else null.
Object? _keptValue(String key, Object? value, {required bool line}) {
  if (value is Map || value is List) return _keptValueOf(key, value, line);
  return _keptCache.putIfAbsent(
    '$key\u0000${value.runtimeType}\u0000$value\u0000$line',
    () => _keptValueOf(key, value, line),
  );
}

Object? _keptValueOf(String key, Object? value, bool line) {
  final candidates = [
    value,
    if (key == 'size' && value is String) ?double.tryParse(value),
    // A pasted colour as CSS writes it, "#c00000" (flutter_quill keeps
    // it as given), is the same colour as Quill's own "#FFC00000".
    if ((key == 'color' || key == 'background') && value is String)
      ?_quillColour(value),
  ];
  for (final v in candidates) {
    try {
      if (line) {
        if (!_blockKeys.contains(key)) continue;
        _block({key: v});
      } else {
        if (!_inlineKeys.contains(key)) continue;
        // One letter of text, only to try the format on.
        _inline([
          (text: _tryText, attributes: {key: v}),
        ]);
      }
      return v;
    } on NoteXhtmlRefusal {
      continue;
    }
  }
  return null;
}

/// [ops] as plain text that keeps what the formatting says, for the
/// note's text/plain copy: list marks ("• ", "1. "), indents (two spaces
/// a level) and struck words between "~~" (Markdown's mark), so a
/// crossed-out drug never reads as an ordered one.
String notePlainText(List<Map<String, dynamic>> ops) {
  final out = StringBuffer();
  final numbers = <int, int>{};
  final line = StringBuffer();
  var struck = false;
  for (final op in ops) {
    final insert = op['insert'];
    if (insert is! String) continue;
    final attributes =
        (op['attributes'] as Map?)?.cast<String, dynamic>() ?? const {};
    final pieces = insert.split('\n');
    for (var i = 0; i < pieces.length; i++) {
      final piece = pieces[i];
      if (piece.isNotEmpty) {
        // One pair of marks around struck words however many formats
        // they hold ("~~Heparin~~", not "~~Hep~~~~arin~~").
        final strike = attributes['strike'] == true;
        if (strike != struck) line.write('~~');
        struck = strike;
        line.write(piece);
      }
      if (i == pieces.length - 1) break;
      if (struck) line.write('~~');
      struck = false;
      final list = attributes['list'];
      final indent = attributes['indent'] is int
          ? attributes['indent'] as int
          : 0;
      numbers.removeWhere((level, _) => level > indent);
      final String mark;
      if (line.isEmpty) {
        // An empty line is not an item: no mark, no number used.
        mark = '';
      } else if (list == 'ordered') {
        final n = (numbers[indent] ?? 0) + 1;
        numbers[indent] = n;
        mark = '$n. ';
      } else {
        numbers.remove(indent);
        mark = list == 'bullet' ? '• ' : '';
      }
      if (list == null) numbers.clear();
      out
        ..write('  ' * indent)
        ..write(mark)
        ..write(line)
        ..write('\n');
      line.clear();
    }
  }
  if (struck) line.write('~~');
  out.write(line);
  final text = out.toString();
  return text.endsWith('\n') ? text.substring(0, text.length - 1) : text;
}

/// [xhtml], a `div` [deltaToXhtml] wrote, as Quill Delta operations.
///
/// Reads the elements and styles [deltaToXhtml] writes, plus `strong`,
/// `em` and `br`. Anything else is refused: the note is then shown from
/// its plain-text copy, never with parts silently missing.
List<Map<String, dynamic>> xhtmlToDelta(String xhtml) {
  final ops = <Map<String, dynamic>>[];
  _readBlocks(_rootDiv(xhtml).children, ops);
  return _merged(ops);
}

/// The note's root div, once everything around and in it is checked.
XmlElement _rootDiv(String xhtml) {
  // Only XML's own five entities and character references: HTML's named
  // entities such as &nbsp; are not allowed in FHIR XHTML.
  final entity = _foreignEntity.firstMatch(xhtml);
  if (entity != null) {
    throw NoteXhtmlRefusal('entity ${entity.group(0)}');
  }
  // A character reference must name a character XML allows: the xml
  // package leaves one past U+10FFFF as plain text, so it is checked here.
  for (final m in _characterReference.allMatches(xhtml)) {
    final hex = m.group(1)!.isNotEmpty;
    final code = int.parse(m.group(2)!, radix: hex ? 16 : 10);
    if (!_allowed(code)) throw NoteXhtmlRefusal('reference ${m.group(0)}');
  }
  final XmlDocument document;
  try {
    document = XmlDocument.parse(xhtml);
  } on XmlException catch (e) {
    throw NoteXhtmlRefusal('not XML: ${e.message}');
  }
  // Nothing beside the div but an XML declaration: no DOCTYPE (txt-1),
  // no stylesheet instruction, no comment that would be lost.
  for (final node in document.children) {
    final ok =
        node is XmlElement ||
        node is XmlDeclaration ||
        (node is XmlText && node.value.trim().isEmpty);
    if (!ok) {
      throw NoteXhtmlRefusal('${node.nodeType.name} outside the note');
    }
  }
  final div = document.rootElement;
  if (div.name.local != 'div' || div.namespaceUri != _xhtmlNamespace) {
    throw const NoteXhtmlRefusal('not an XHTML div');
  }
  for (final a in div.attributes) {
    if (a.name.qualified != 'xmlns') {
      throw NoteXhtmlRefusal('attribute ${a.name.qualified} on the div');
    }
  }
  // Characters a reference spelled out that XML does not allow (&#x1;).
  for (final node in div.descendants) {
    if (node is XmlText) _checked(node.value);
    for (final a in node.attributes) {
      _checked(a.value);
    }
  }
  return div;
}

void _readBlocks(Iterable<XmlNode> nodes, List<Map<String, dynamic>> ops) {
  for (final node in nodes) {
    if (node is XmlText && node.value.trim().isEmpty) continue;
    if (node is! XmlElement) {
      throw NoteXhtmlRefusal('unexpected ${node.nodeType.name} in the note');
    }
    final tag = node.name.local;
    if (tag == 'ul' || tag == 'ol') {
      _readList(node, 0, ops);
    } else if (tag == 'p' || RegExp(r'^h[1-6]$').hasMatch(tag)) {
      final block = _readBlockAttributes(node, allowIndent: true);
      if (tag != 'p') block['header'] = int.parse(tag.substring(1));
      _readInline(node.children, const {}, ops, block);
      _lineEnd(ops, block);
    } else {
      throw NoteXhtmlRefusal('element <$tag> is not read');
    }
  }
}

void _readList(XmlElement list, int indent, List<Map<String, dynamic>> ops) {
  if (indent > _deepest) throw NoteXhtmlRefusal('a list $indent deep');
  if (list.attributes.isNotEmpty) {
    throw NoteXhtmlRefusal('attribute on <${list.name.local}>');
  }
  final kind = list.name.local == 'ol' ? 'ordered' : 'bullet';
  for (final item in list.children) {
    if (item is XmlText && item.value.trim().isEmpty) continue;
    if (item is! XmlElement || item.name.local != 'li') {
      throw const NoteXhtmlRefusal('a list holds only <li>');
    }
    bool isList(XmlNode n) =>
        n is XmlElement && (n.name.local == 'ul' || n.name.local == 'ol');
    final children = item.children.toList();
    final firstList = children.indexWhere(isList);
    final own = firstList < 0 ? children : children.sublist(0, firstList);
    final inner = firstList < 0 ? <XmlNode>[] : children.sublist(firstList);
    // After the first inner list only more lists: a line's words come
    // before its sub-items, as deltaToXhtml writes them.
    if (inner.any((n) => !isList(n) && !(n is XmlText && n.value.isEmpty))) {
      throw const NoteXhtmlRefusal('words after a sub-list in one item');
    }
    final wrapper = item.getAttribute('style') == _wrapperStyle;
    if (wrapper) {
      if (item.attributes.length != 1 ||
          inner.isEmpty ||
          own.isNotEmpty ||
          kind != 'bullet') {
        throw const NoteXhtmlRefusal('an unmarked item that is not a level');
      }
    } else {
      final block = _readBlockAttributes(item, allowIndent: false)
        ..['list'] = kind;
      if (indent > 0) block['indent'] = indent;
      _readInline(own, const {}, ops, block);
      _lineEnd(ops, block);
    }
    for (final sub in inner) {
      _readList(sub as XmlElement, indent + 1, ops);
    }
  }
}

Map<String, dynamic> _readBlockAttributes(
  XmlElement element, {
  required bool allowIndent,
}) {
  final block = <String, dynamic>{};
  for (final attribute in element.attributes) {
    final name = attribute.name.local;
    if (name == 'dir' && attribute.value == 'rtl') {
      block['direction'] = 'rtl';
    } else if (name == 'style') {
      for (final (property, value) in _declarations(attribute.value)) {
        if (property == 'text-align' &&
            const {'center', 'right', 'justify'}.contains(value)) {
          block['align'] = value;
        } else if (property == 'padding-left' && allowIndent) {
          final m = _indentStyle.firstMatch(value);
          final em = m == null ? null : int.parse(m.group(1)!);
          if (em == null ||
              em % _indentStep != 0 ||
              em == 0 ||
              em > _deepest * _indentStep) {
            throw NoteXhtmlRefusal('indent: $value');
          }
          block['indent'] = em ~/ _indentStep;
        } else {
          throw NoteXhtmlRefusal('line style $property: $value');
        }
      }
    } else {
      throw NoteXhtmlRefusal('attribute $name="${attribute.value}"');
    }
  }
  return block;
}

void _readInline(
  Iterable<XmlNode> nodes,
  Map<String, dynamic> attributes,
  List<Map<String, dynamic>> ops,
  Map<String, dynamic> block,
) {
  for (final node in nodes) {
    if (node is XmlText) {
      if (node.value.isNotEmpty) {
        ops.add({
          'insert': node.value,
          if (attributes.isNotEmpty) 'attributes': Map.of(attributes),
        });
      }
      continue;
    }
    if (node is! XmlElement) {
      throw NoteXhtmlRefusal('unexpected ${node.nodeType.name} in a line');
    }
    final next = Map<String, dynamic>.of(attributes);
    switch (node.name.local) {
      case 'b' || 'strong':
        next['bold'] = true;
      case 'i' || 'em':
        next['italic'] = true;
      case 'a':
        next['link'] = _link(node.getAttribute('href'));
      case 'span' when node.getAttribute('class') != null:
        // A copied run: exactly as written, class, key and source, then
        // its label.
        final key = _copiedSpanClass.firstMatch(
          node.getAttribute('class')!,
        );
        if (key == null || node.attributes.length != 2) {
          throw const NoteXhtmlRefusal('a span that is not a copied run');
        }
        next[noteCopiedKey] =
            '${key[1]} ${key[2]} ${_label(node.getAttribute('title'))}';
      case 'span':
        for (final (property, value) in _declarations(
          node.getAttribute('style') ?? '',
        )) {
          _readInlineStyle(property, value, next);
        }
      case 'br':
        if (node.attributes.isNotEmpty || node.children.isNotEmpty) {
          throw const NoteXhtmlRefusal('a <br> with attributes or content');
        }
        _lineEnd(ops, block);
        continue;
      default:
        throw NoteXhtmlRefusal('element <${node.name.local}> is not read');
    }
    final allowed = switch (node.name.local) {
      'a' => const {'href'},
      'span'
          when next.containsKey(noteCopiedKey) &&
              !attributes.containsKey(noteCopiedKey) &&
              node.getAttribute('class') != null =>
        const {'class', 'title'},
      'span' => const {'style'},
      _ => const <String>{},
    };
    for (final a in node.attributes) {
      if (!allowed.contains(a.name.local)) {
        throw NoteXhtmlRefusal(
          'attribute ${a.name.local} on <${node.name.local}>',
        );
      }
    }
    _readInline(node.children, next, ops, block);
  }
}

void _readInlineStyle(String property, String value, Map<String, dynamic> a) {
  switch (property) {
    case 'text-decoration':
      for (final part in value.split(' ')) {
        if (part == 'underline') {
          a['underline'] = true;
        } else if (part == 'line-through') {
          a['strike'] = true;
        } else {
          throw NoteXhtmlRefusal('text-decoration: $value');
        }
      }
    case 'color':
      a['color'] = _quillColor(value);
    case 'background-color':
      a['background'] = _quillColor(value);
    case 'font-size':
      final named = _namedSizes.entries
          .where((e) => e.value == value)
          .map((e) => e.key)
          .firstOrNull;
      final digits = _px.firstMatch(value)?.group(1);
      final px = digits == null ? null : double.parse(digits);
      // Only the form deltaToXhtml writes for that size, so nothing read
      // is quietly tidied (not "18.50px" or "018px").
      if (named == null &&
          (px == null ||
              px <= 0 ||
              px > _largestSize ||
              _cssSize(px) != value)) {
        throw NoteXhtmlRefusal('font-size: $value');
      }
      a['size'] = named ?? px;
    case 'font-family':
      a['font'] = _cssFont(value);
    default:
      throw NoteXhtmlRefusal('style $property: $value');
  }
}

/// The colour as Quill's `#AARRGGBB`, upper case as flutter_colorpicker
/// writes it.
String _quillColor(String css) {
  final hex = _cssHex.firstMatch(css);
  if (hex != null) return '#FF${hex.group(1)!.toUpperCase()}';
  final rgba = _cssRgba.firstMatch(css);
  if (rgba == null) throw NoteXhtmlRefusal('colour: $css');
  String byte(int v) {
    if (v > 255) throw NoteXhtmlRefusal('colour: $css');
    return v.toRadixString(16).padLeft(2, '0').toUpperCase();
  }

  final alpha = (double.parse(rgba.group(4)!) * 255).round();
  return '#${byte(alpha)}${byte(int.parse(rgba.group(1)!))}'
      '${byte(int.parse(rgba.group(2)!))}${byte(int.parse(rgba.group(3)!))}';
}

/// `property: value` pairs of a style attribute, in order.
List<(String, String)> _declarations(String style) => [
  for (final d in style.split(';'))
    if (d.trim().isNotEmpty) _declaration(d),
];

(String, String) _declaration(String d) {
  final i = d.indexOf(':');
  if (i < 0) throw NoteXhtmlRefusal('style: $d');
  return (d.substring(0, i).trim(), d.substring(i + 1).trim());
}

void _lineEnd(List<Map<String, dynamic>> ops, Map<String, dynamic> block) {
  ops.add({'insert': '\n', if (block.isNotEmpty) 'attributes': Map.of(block)});
}

/// Joins neighbouring inserts with the same formats, as Quill's own Delta
/// does, so a note read back compares equal to the one written.
List<Map<String, dynamic>> _merged(List<Map<String, dynamic>> ops) {
  final out = <Map<String, dynamic>>[];
  for (final op in ops) {
    final last = out.isEmpty ? null : out.last;
    if (last != null && _sameAttributes(last['attributes'], op['attributes'])) {
      out[out.length - 1] = {
        'insert': '${last['insert']}${op['insert']}',
        if (last['attributes'] != null) 'attributes': last['attributes'],
      };
    } else {
      out.add(op);
    }
  }
  return out;
}

bool _sameAttributes(Object? a, Object? b) {
  final x = (a as Map?) ?? const {};
  final y = (b as Map?) ?? const {};
  return x.length == y.length &&
      x.entries.every((e) => y.containsKey(e.key) && y[e.key] == e.value);
}

/// [text], if every character in it may stand in XML 1.0 (the Char
/// production, section 2.2), else a refusal. A carriage return is refused
/// too: an XML parser turns it into a line feed (section 2.11), so it
/// would not come back as written.
String _checked(String text) {
  for (final r in text.runes) {
    if (!_allowed(r)) {
      throw NoteXhtmlRefusal(
        'character U+${r.toRadixString(16).toUpperCase().padLeft(4, '0')}',
      );
    }
  }
  return text;
}

bool _allowed(int r) =>
    r == 0x9 ||
    r == 0xA ||
    (r >= 0x20 && r <= 0xD7FF) ||
    (r >= 0xE000 && r <= 0xFFFD) ||
    (r >= 0x10000 && r <= 0x10FFFF);

/// Line formats that join neighbouring lines into one block in the
/// editor (flutter_quill's Attribute.blockKeysExceptHeader, as kept here).
const _joiningKeys = {'list', 'align', 'indent', 'direction'};

/// [ops] cut into pieces of about [lines] lines each, so a long note can
/// be drawn a piece at a time. A cut never falls inside a run of joined
/// lines that holds a numbered list item: each piece numbers from 1, so a
/// numbered list cut in two would number again. Inside other runs a cut
/// may fall: pieces stacked are drawn the same as the whole (measured in
/// note_chunks_test.dart: same height, numbers and line places). Each
/// piece ends with a line end; text with no line end at all gets one.
List<List<Map<String, dynamic>>> noteChunks(
  List<Map<String, dynamic>> ops, {
  int lines = 20,
}) {
  // Each line: its ops, the last a line end carrying the line's formats.
  final all = <List<Map<String, dynamic>>>[];
  var current = <Map<String, dynamic>>[];
  for (final op in ops) {
    final insert = op['insert'];
    if (insert is! String) {
      current.add(op);
      continue;
    }
    final attributes = op['attributes'];
    for (final piece in RegExp('\n|[^\n]+').allMatches(insert)) {
      current.add({
        'insert': piece[0],
        'attributes': ?attributes,
      });
      if (piece[0] == '\n') {
        all.add(current);
        current = [];
      }
    }
  }
  if (current.isNotEmpty) {
    all.add([
      ...current,
      {'insert': '\n'},
    ]);
  }
  Map<dynamic, dynamic> formats(int i) =>
      (all[i].last['attributes'] as Map?) ?? const {};
  bool joins(int i) => formats(i).keys.any(_joiningKeys.contains);
  // The run of joined lines each line is in, and whether that run holds a
  // numbered list item.
  final run = List<int>.filled(all.length, -1);
  final numbered = <int, bool>{};
  for (var i = 0, r = -1; i < all.length; i++) {
    if (!joins(i)) continue;
    if (i == 0 || run[i - 1] < 0) r = i;
    run[i] = r;
    numbered[r] = (numbered[r] ?? false) || formats(i)['list'] == 'ordered';
  }

  final chunks = <List<Map<String, dynamic>>>[];
  var chunk = <Map<String, dynamic>>[];
  var count = 0;
  for (var i = 0; i < all.length; i++) {
    chunk.addAll(all[i]);
    count++;
    final last = i == all.length - 1;
    final inside = !last && run[i] >= 0 && run[i] == run[i + 1];
    if (last || (count >= lines && !(inside && numbered[run[i]]!))) {
      chunks.add(chunk);
      chunk = [];
      count = 0;
    }
  }
  return chunks;
}
