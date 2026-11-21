#!/usr/bin/env bash
# Proves a language is added by adding its translation file, with no code
# change (bumblebee ADR-015). Copies the app, adds two files, German (which
# Flutter's own widget text covers) and Maori (which it does not, so its
# widget text is borrowed), each English text under its own name: the check is
# of the code, not the translation. Then regenerates, and runs the language
# tests and the every-screen tour there. The real tree is never touched.
#
#   tool/l10n/add_language_check.sh            # from the app root
#
# Exit 0 only when every step passed. Uses $TMPDIR for the copy.
set -euo pipefail
root=$(pwd)
copy=$(mktemp -d "${TMPDIR:-/tmp}/scarab-add-language.XXXXXX")
trap 'rm -rf "$copy"' EXIT

git -C "$root" ls-files -co --exclude-standard -z \
  | (cd "$root" && xargs -0 cp --parents -t "$copy")
cd "$copy"
test ! -e lib/l10n/app_de.arb
test ! -e lib/l10n/app_mi.arb

python3 -I - <<'PY'
import json
en = json.load(open('lib/l10n/app_en.arb'))
for code, name in [('de', 'Deutsch'), ('mi', 'Te reo Māori')]:
    d = {k: v for k, v in en.items() if not k.startswith('@')}
    d['@@locale'] = code
    d['languageName'] = name
    json.dump(d, open(f'lib/l10n/app_{code}.arb', 'w'), ensure_ascii=False, indent=2)
PY

flutter pub get --offline > pub.log 2>&1 || { cat pub.log; exit 1; }
flutter gen-l10n
grep -q "Locale('de')" lib/l10n/app_localizations.dart
grep -q "Locale('mi')" lib/l10n/app_localizations.dart
flutter test test/widget/l10n test/unit/l10n
echo "OK: German and Maori added by their files alone"
