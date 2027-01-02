"""The lines that mark an allergy form brought back half-filled, with when it
was last typed in: in the form, and on the strip. Adds it after allergyHeld in every ARB. No translation here
is checked by a speaker of the language.

Run from the repo root, once:

    python3 -I tool/l10n/allergy_restored_2027_01_01.py && flutter gen-l10n
"""
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2] / 'lib' / 'l10n'
LANGS = ('en', 'es', 'fr', 'pt', 'it', 'ht', 'ar')
AFTER = 'allergyHeld'


def t(*words):
    return dict(zip(LANGS, words, strict=True))


# key: (words per language, description, placeholders)
NEW = {
    'allergyRestored': (t(
        'Unfinished. Last typed {when}.',
        'Sin terminar. Última escritura: {when}.',
        'Inachevé. Dernière saisie : {when}.',
        'Inacabado. Última digitação: {when}.',
        'Non completato. Ultima digitazione: {when}.',
        'Poko fini. Dènye fwa ou te tape: {when}.',
        'غير مكتمل. آخر كتابة: {when}.'),
        "Allergy form left half-filled and brought back, in the form and on the strip under the banner.",
        {'when': {'type': 'String'}}),
    'allergyHeldSince': (t(
        'Allergy not saved. Last typed {when}.',
        'Alergia sin guardar. Última escritura: {when}.',
        'Allergie non enregistrée. Dernière saisie : {when}.',
        'Alergia não salva. Última digitação: {when}.',
        'Allergia non salvata. Ultima digitazione: {when}.',
        'Alèji pa anrejistre. Dènye fwa ou te tape: {when}.',
        'حساسية لم تُحفظ. آخر كتابة: {when}.'),
        "Strip under the banner when the unfinished allergy form is from an earlier sign-in.",
        {'when': {'type': 'String'}}),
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
