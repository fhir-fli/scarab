"""The Allergies page on a phone: the facts nobody recorded are named
together on one line ("Not recorded: When it happened, Who said"), not
a row apiece (Grey on the Pixel 7, 2026-12-30). Adds, after
allergyNotRecorded in every ARB: allergyNotRecordedOf (the line),
allergyFactRecordedBy (the name the line gives the Recorded fact, so it
never reads "Not recorded: Recorded") and listComma (what stands between
the items of a list written along a line; Arabic has its own comma). No
translation here is checked by a speaker of the language.

Run from the repo root, once:

    python3 -I tool/l10n/allergy_blanks_2026_12_30.py && flutter gen-l10n
"""
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2] / 'lib' / 'l10n'
LANGS = ('en', 'es', 'fr', 'pt', 'it', 'ht', 'ar')
AFTER = 'allergyNotRecorded'


def t(*words):
    return dict(zip(LANGS, words, strict=True))


# key: (words per language, description, placeholders)
NEW = {
    'allergyNotRecordedOf': (t(
        'Not recorded: {facts}', 'No registrado: {facts}',
        'Non enregistré : {facts}', 'Não registrado: {facts}',
        'Non registrato: {facts}', 'Pa anrejistre: {facts}',
        'غير مسجَّل: {facts}'),
        'Allergies page on a narrow screen: one line naming every fact of '
        'an allergy that nobody recorded. facts is the fact names, joined '
        'by listComma.',
        {'facts': {'type': 'String'}}),
    'allergyFactRecordedBy': (t(
        'Who recorded it', 'Quién lo registró', 'Qui l’a enregistré',
        'Quem registrou', 'Chi l’ha registrato', 'Ki moun ki anrejistre l',
        'من سجّله'),
        'Allergies page, inside allergyNotRecordedOf: the name of the fact '
        'that says who wrote the entry down and when, when the record '
        'holds neither.', None),
    'listComma': (t(', ', ', ', ', ', ', ', ', ', ', ', '، '),
        'What stands between the items of a list written along one line, '
        'with its space.', None),
}

paths = sorted(ROOT.glob('app_*.arb'))
if {p.stem.split('_')[1] for p in paths} != set(LANGS):
    sys.exit(f'languages differ: {[p.name for p in paths]}')
for path in paths:
    lang = path.stem.split('_')[1]
    data = json.loads(path.read_text(encoding='utf-8'))
    had = [k for k in NEW if k in data]
    if had:
        sys.exit(f'{path.name} already has {had}')
    out = {}
    for k, v in data.items():
        out[k] = v
        # In the English file the key's description follows it.
        if k == ('@' + AFTER if lang == 'en' else AFTER):
            for key, (words, desc, holders) in NEW.items():
                out[key] = words[lang]
                if lang == 'en':
                    meta = {'description': desc}
                    if holders:
                        meta['placeholders'] = holders
                    out['@' + key] = meta
    if any(k not in out for k in NEW):
        sys.exit(f'no {AFTER} in {path.name}')
    path.write_text(json.dumps(out, ensure_ascii=False, indent=2) + '\n',
                    encoding='utf-8')
    print(path.name, flush=True)
