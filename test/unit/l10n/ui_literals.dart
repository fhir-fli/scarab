/// Finds text written straight into the UI code, where a reader of another
/// language would see it untranslated (bumblebee ADR-011: "Externalised
/// strings").
///
/// A literal counts when it holds a letter (any script) and is the first
/// argument of `Text(` / `Tab(text:` or the value of a named argument that
/// the Material widgets show to the reader.
library;

const shownArguments = [
  'labelText',
  'hintText',
  'helperText',
  'errorText',
  'tooltip',
  'semanticsLabel',
  'label',
  'title',
  'subtitle',
  'message',
  'text',
  'content',
  'emptyMessage',
  'submitLabel',
];

const _literal = r'''(?:const\s+)?(?:'(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*")''';

final _patterns = [
  RegExp(r'\bText\(\s*' + _literal),
  RegExp(r'\b(?:' + shownArguments.join('|') + r'):\s*' + _literal),
];

final _letter = RegExp(r'\p{L}', unicode: true);

/// The UI literals in [source], as `line: text`.
List<String> uiLiterals(String source) {
  final found = <String>[];
  for (final p in _patterns) {
    for (final m in p.allMatches(source)) {
      final text = m.group(0)!;
      final quoted = text.substring(text.indexOf(RegExp('[\'"]')));
      // Interpolation only ('$name') carries no words of its own.
      final words = quoted.replaceAll(RegExp(r'\$\{[^}]*\}|\$\w+'), '');
      if (!_letter.hasMatch(words)) continue;
      final line = '\n'.allMatches(source.substring(0, m.start)).length + 1;
      found.add('$line: $text');
    }
  }
  return found;
}
