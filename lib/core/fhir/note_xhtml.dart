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

final _number = RegExp(r'^\d{1,3}(\.\d{1,2})?$');
final _px = RegExp(r'^(\d{1,3}(\.\d{1,2})?)px$');
final _fontFamily = RegExp(r'^[A-Za-z0-9][A-Za-z0-9 ,\-]{0,63}$');
final _hex = RegExp(r'^#([0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})$');
final _cssHex = RegExp(r'^#([0-9a-f]{6})$');
final _cssRgba = RegExp(
  r'^rgba\((\d{1,3}), (\d{1,3}), (\d{1,3}), (0\.\d{4}|0|1)\)$',
);
final _indentStyle = RegExp(r'^(\d{1,2})em$');

/// Links a note may hold: a web page, or a record on our own server by
/// its relative reference (R4B references.html, "Type/id").
final _webLink = RegExp(r'^https?://[^\s<>"]+$');
final _recordLink = RegExp(r'^[A-Z][A-Za-z]{1,63}/[A-Za-z0-9\-.]{1,64}$');

const _inlineKeys = {
  'bold',
  'italic',
  'underline',
  'strike',
  'color',
  'background',
  'size',
  'font',
  'link',
};
const _blockKeys = {'header', 'list', 'indent', 'align', 'direction'};

/// [ops], a Quill Delta's operations, as one XHTML `div`.
///
/// Throws a [NoteXhtmlRefusal] for any insert, format or value this file
/// does not write, and if the result is not a legal narrative.
String deltaToXhtml(List<Map<String, dynamic>> ops) {
  final lines = _lines(ops);
  final out = StringBuffer('<div xmlns="$_xhtmlNamespace">');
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
    // line skips: a level with no line of its own is an item holding only
    // the inner list, which reads back as no line (see _readList).
    while (open.isEmpty || open.last.indent < indent) {
      final level = open.isEmpty ? 0 : open.last.indent + 1;
      final levelTag = level == indent ? tag : 'ul';
      out.write('<$levelTag>');
      open.add((tag: levelTag, indent: level));
      if (level < indent) out.write('<li>');
    }
    out
      ..write('<li${_blockAttributes(line.block, paddedBy: 0)}>')
      ..write(_inline(line.runs));
  }
  closeListsAbove(-1);
  out.write('</div>');
  final xhtml = out.toString();
  final problems = FhirXhtml.narrativeProblems(xhtml, requireContent: false);
  if (problems.isNotEmpty) {
    throw NoteXhtmlRefusal('not a legal narrative: ${problems.join('; ')}');
  }
  return xhtml;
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
      'indent' => _intIn(e.value, 1, 8),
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
    out.write(html);
  }
  return out.toString();
}

/// XML's own escapes only: XHTML in FHIR is plain XML, so HTML's named
/// entities such as &nbsp; are not allowed (R4B narrative.html).
String _escape(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String _link(Object? value) {
  if (value is String &&
      (_webLink.hasMatch(value) || _recordLink.hasMatch(value))) {
    return value;
  }
  throw NoteXhtmlRefusal('link not allowed: $value');
}

/// Quill writes a colour as `#AARRGGBB` (flutter_colorpicker colorToHex)
/// or `#RRGGBB`. Opaque colours become `#rrggbb`; others `rgba(...)`,
/// with the alpha to 4 places, which reads back to the same byte.
String _cssColor(Object? value) {
  if (value is! String || !_hex.hasMatch(value)) {
    throw NoteXhtmlRefusal('colour: $value');
  }
  final hex = value.substring(1).toLowerCase();
  final alpha = hex.length == 8
      ? int.parse(hex.substring(0, 2), radix: 16)
      : 255;
  final rgb = hex.length == 8 ? hex.substring(2) : hex;
  if (alpha == 255) return '#$rgb';
  int channel(int i) => int.parse(rgb.substring(i, i + 2), radix: 16);
  final a = alpha == 0 ? '0' : (alpha / 255).toStringAsFixed(4);
  return 'rgba(${channel(0)}, ${channel(2)}, ${channel(4)}, $a)';
}

String _cssSize(Object? value) {
  final named = _namedSizes[value];
  if (named != null) return named;
  if (value is String && _number.hasMatch(value)) return '${value}px';
  throw NoteXhtmlRefusal('size: $value');
}

String _cssFont(Object? value) {
  if (value is String && _fontFamily.hasMatch(value)) return value;
  throw NoteXhtmlRefusal('font: $value');
}

/// [xhtml], a `div` [deltaToXhtml] wrote, as Quill Delta operations.
///
/// Reads the elements and styles [deltaToXhtml] writes, plus `strong`,
/// `em` and `br`. Anything else is refused: the note is then shown from
/// its plain-text copy, never with parts silently missing.
List<Map<String, dynamic>> xhtmlToDelta(String xhtml) {
  final XmlElement div;
  try {
    div = XmlDocument.parse(xhtml).rootElement;
  } on XmlException catch (e) {
    throw NoteXhtmlRefusal('not XML: ${e.message}');
  }
  if (div.name.local != 'div' || div.namespaceUri != _xhtmlNamespace) {
    throw const NoteXhtmlRefusal('not an XHTML div');
  }
  final ops = <Map<String, dynamic>>[];
  for (final node in div.children) {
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
  return _merged(ops);
}

void _readList(XmlElement list, int indent, List<Map<String, dynamic>> ops) {
  final kind = list.name.local == 'ol' ? 'ordered' : 'bullet';
  for (final item in list.children) {
    if (item is XmlText && item.value.trim().isEmpty) continue;
    if (item is! XmlElement || item.name.local != 'li') {
      throw const NoteXhtmlRefusal('a list holds only <li>');
    }
    final inner = item.children
        .whereType<XmlElement>()
        .where((e) => e.name.local == 'ul' || e.name.local == 'ol')
        .toList();
    final own = item.children
        .where((n) => !(n is XmlElement && inner.contains(n)))
        .toList();
    final onlyWrapsAList =
        inner.isNotEmpty && own.every((n) => n is XmlText && n.value.isEmpty);
    if (!onlyWrapsAList) {
      final block = _readBlockAttributes(item, allowIndent: false)
        ..['list'] = kind;
      if (indent > 0) block['indent'] = indent;
      _readInline(own, const {}, ops, block);
      _lineEnd(ops, block);
    }
    for (final sub in inner) {
      _readList(sub, indent + 1, ops);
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
          if (em == null || em % _indentStep != 0 || em == 0) {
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
      case 'span':
        for (final (property, value) in _declarations(
          node.getAttribute('style') ?? '',
        )) {
          _readInlineStyle(property, value, next);
        }
      case 'br':
        _lineEnd(ops, block);
        continue;
      default:
        throw NoteXhtmlRefusal('element <${node.name.local}> is not read');
    }
    final allowed = switch (node.name.local) {
      'a' => const {'href'},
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
      final px = _px.firstMatch(value)?.group(1);
      if (named == null && px == null) {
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
