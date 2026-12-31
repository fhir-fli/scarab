"""The Allergies page on a phone: the facts nobody recorded are named
together on one line ("Not recorded: When it happened, Who said"), not
a row apiece (Grey on the Pixel 7, 2026-12-30). Adds allergyNotRecordedOf
after allergyNotRecorded in every ARB. No translation here is checked by
a speaker of the language.

Run from the repo root, once:

    python3 -I tool/l10n/allergy_blanks_2026_12_30.py && flutter gen-l10n
"""
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2] / 'lib' / 'l10n'
AFTER = 'allergyNotRecorded'
KEY = 'allergyNotRecordedOf'
WORDS = {
    'en': 'Not recorded: {facts}',
    'es': 'No registrado: {facts}',
    'fr': 'Non enregistré : {facts}',
    'pt': 'Não registrado: {facts}',
    'it': 'Non registrato: {facts}',
    'ht': 'Pa anrejistre: {facts}',
    'ar': 'غير مسجَّل: {facts}',
}
META = {
    'description': 'Allergies page on a narrow screen: one line naming '
                   'every fact of an allergy that nobody recorded. facts '
                   'is the fact names, joined.',
    'placeholders': {'facts': {'type': 'String'}},
}

paths = sorted(ROOT.glob('app_*.arb'))
if {p.stem.split('_')[1] for p in paths} != set(WORDS):
    sys.exit(f'languages differ: {[p.name for p in paths]}')
for path in paths:
    lang = path.stem.split('_')[1]
    data = json.loads(path.read_text(encoding='utf-8'))
    if KEY in data:
        sys.exit(f'{path.name} already has {KEY}')
    out = {}
    for k, v in data.items():
        out[k] = v
        # In the English file the key's description follows it.
        if k == ('@' + AFTER if lang == 'en' else AFTER):
            out[KEY] = WORDS[lang]
            if lang == 'en':
                out['@' + KEY] = META
    if KEY not in out:
        sys.exit(f'no {AFTER} in {path.name}')
    path.write_text(json.dumps(out, ensure_ascii=False, indent=2) + '\n',
                    encoding='utf-8')
    print(path.name, flush=True)
