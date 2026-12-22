import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/specialties.dart';
import 'package:scarab/core/fhir/specialty.dart';
import 'package:scarab/l10n/l10n.dart';

/// The optional specialty: an outlined drop-down the person can type into
/// to narrow the 267 specialties (Material 3 DropdownMenu with filtering,
/// as the occupation beside it). "No specialty" is first and is the choice
/// until another is made.
class SpecialtyField extends StatelessWidget {
  const SpecialtyField({
    required this.value,
    required this.onSelected,
    this.enabled = true,
    super.key,
  });

  final Specialty? value;
  final ValueChanged<Specialty?> onSelected;
  final bool enabled;

  /// The drop-down's value for "No specialty": no SNOMED code is empty.
  static const _none = '';

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final lang = l10n.localeName.split('_').first;
    final sorted = [...specialties]
      ..sort(
        (a, b) => foldForSearch(
          a.nameFor(lang),
        ).compareTo(foldForSearch(b.nameFor(lang))),
      );
    return DropdownMenu<String>(
      expandedInsets: EdgeInsets.zero,
      enabled: enabled,
      enableFilter: true,
      // Typed without accents still finds the name: pediatria finds
      // Pediatría (review 2026-12-21: the built-in filter needed exact
      // accents and found nothing).
      filterCallback: (entries, typed) {
        final want = foldForSearch(typed);
        return [
          for (final e in entries)
            if (foldForSearch(e.label).contains(want)) e,
        ];
      },
      searchCallback: (entries, typed) {
        final want = foldForSearch(typed);
        if (want.isEmpty) return null;
        final i = entries.indexWhere(
          (e) => foldForSearch(e.label).contains(want),
        );
        return i < 0 ? null : i;
      },
      requestFocusOnTap: true,
      initialSelection: value?.code ?? _none,
      label: Text(l10n.specialtyLabel),
      helperText: l10n.specialtyHint,
      onSelected: (code) {
        if (code == null) return;
        onSelected(code == _none ? null : Specialty.byCode(code));
      },
      dropdownMenuEntries: [
        DropdownMenuEntry(value: _none, label: l10n.specialtyNone),
        // A code kept from elsewhere that is not in the list still shows.
        if (value case final v? when Specialty.byCode(v.code) == null)
          DropdownMenuEntry(value: v.code, label: v.english),
        for (final s in sorted)
          DropdownMenuEntry(value: s.code, label: s.nameFor(lang)),
      ],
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
