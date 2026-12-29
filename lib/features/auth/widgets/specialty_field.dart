import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/specialties.dart';
import 'package:scarab/core/fhir/specialty.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/widgets/text_menu.dart';

/// The optional specialty: a text box that lists the specialties matching
/// what is typed, under it or over it, wherever there is more room. An
/// empty box lists all 267. The list builds only the rows in view, and the
/// names are sorted and folded once per language, not on every build: the
/// drop-down this replaces built all 267 rows before it opened, and took
/// seconds (Grey, 2026-12-23: every part of Scarab must be instant).
/// Empty means no specialty; the clear button takes one away.
class SpecialtyField extends StatefulWidget {
  const SpecialtyField({
    required this.value,
    required this.onSelected,
    this.enabled = true,
    super.key,
  });

  final Specialty? value;
  final ValueChanged<Specialty?> onSelected;
  final bool enabled;

  @override
  State<SpecialtyField> createState() => _SpecialtyFieldState();
}

/// A specialty with its name for one language and that name folded.
typedef _Named = ({Specialty specialty, String name, String folded});

/// The specialties in a language's sort order, made once per language.
final Map<String, List<_Named>> _sortedByLanguage = {};

List<_Named> _sortedFor(String lang) => _sortedByLanguage.putIfAbsent(lang, () {
  final named = [
    for (final s in specialties)
      (
        specialty: s,
        name: s.nameFor(lang),
        folded: foldForSearch(s.nameFor(lang)),
      ),
  ]..sort((a, b) => a.folded.compareTo(b.folded));
  return List.unmodifiable(named);
});

class _SpecialtyFieldState extends State<SpecialtyField> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  /// Counts picks. Autocomplete ignores a tap on the option it last
  /// picked, so picking the same specialty again would leave the list open;
  /// a new key after each pick starts it afresh (review 2026-12-23).
  var _round = 0;

  String get _lang => context.l10n.localeName.split('_').first;

  /// What the box shows for [s]: its name, or nothing for no specialty.
  String _shown(Specialty? s) => s?.nameFor(_lang) ?? '';

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_focus.hasFocus) _text.text = _shown(widget.value);
  }

  @override
  void didUpdateWidget(SpecialtyField old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value && !_focus.hasFocus) {
      _text.text = _shown(widget.value);
    }
  }

  /// Typing starts over the name already there; leaving without picking
  /// puts the chosen name back.
  void _focusChanged() {
    if (_focus.hasFocus) {
      _text.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _text.text.length,
      );
    } else {
      _text.text = _shown(widget.value);
    }
  }

  @override
  void dispose() {
    _focus
      ..removeListener(_focusChanged)
      ..dispose();
    _text.dispose();
    super.dispose();
  }

  Iterable<Specialty> _matches(TextEditingValue typed) {
    final all = _sortedFor(_lang);
    // The box still showing the chosen name lists everything, so tapping
    // a filled box still lets the person browse.
    if (typed.text == _shown(widget.value)) {
      return [for (final n in all) n.specialty];
    }
    final want = foldForSearch(typed.text.trim());
    return [
      for (final n in all)
        if (n.folded.contains(want)) n.specialty,
    ];
  }

  void _pick(Specialty? s) {
    _text.text = _shown(s);
    _focus.unfocus();
    setState(() => _round++);
    widget.onSelected(s);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Autocomplete<Specialty>(
      key: ValueKey(_round),
      textEditingController: _text,
      focusNode: _focus,
      optionsViewOpenDirection: OptionsViewOpenDirection.mostSpace,
      displayStringForOption: (s) => s.nameFor(_lang),
      optionsBuilder: _matches,
      onSelected: _pick,
      fieldViewBuilder: (context, controller, focusNode, onSubmitted) =>
          TextField(
            autofillHints: null,
            contextMenuBuilder: scarabTextMenu,
            controller: controller,
            focusNode: focusNode,
            enabled: widget.enabled,
            onSubmitted: (_) => onSubmitted(),
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: l10n.specialtyLabel,
              // The label stays above the box so "No specialty" shows in
              // an empty box: Material hides a hint under a resting label.
              floatingLabelBehavior: FloatingLabelBehavior.always,
              hintText: l10n.specialtyNone,
              helperText: l10n.specialtyHint,
              // Shown when a specialty is held, to take it away.
              suffixIcon: widget.value != null && widget.enabled
                  ? IconButton(
                      key: const ValueKey('specialty-clear'),
                      tooltip: MaterialLocalizations.of(
                        context,
                      ).clearButtonTooltip,
                      icon: const Icon(Icons.clear),
                      onPressed: () => _pick(null),
                    )
                  : null,
            ),
          ),
    );
  }
}

/// [s] in lower case with the accents of Scarab's Latin-script languages
/// taken off, for searching and sorting: Pediatría and pediatria are the
/// same, and Práctica sorts with Pr, not after z. Arabic and every other
/// script are left as they are.
String foldForSearch(String s) {
  final lower = s.toLowerCase();
  final out = StringBuffer();
  for (final r in lower.runes) {
    final c = String.fromCharCode(r);
    out.write(_unaccented[c] ?? c);
  }
  return out.toString();
}

const _unaccented = {
  'á': 'a',
  'à': 'a',
  'â': 'a',
  'ä': 'a',
  'ã': 'a',
  'å': 'a',
  'é': 'e',
  'è': 'e',
  'ê': 'e',
  'ë': 'e',
  'í': 'i',
  'ì': 'i',
  'î': 'i',
  'ï': 'i',
  'ó': 'o',
  'ò': 'o',
  'ô': 'o',
  'ö': 'o',
  'õ': 'o',
  'ú': 'u',
  'ù': 'u',
  'û': 'u',
  'ü': 'u',
  'ñ': 'n',
  'ç': 'c',
  'œ': 'oe',
  'æ': 'ae',
  'ÿ': 'y',
};

/// [s]'s name in the reader's language, or null when there is none.
String? specialtyName(AppLocalizations l10n, Specialty? s) =>
    s?.nameFor(l10n.localeName.split('_').first);
