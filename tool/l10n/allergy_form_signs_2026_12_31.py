"""The line under the allergy form's reactions when the recorded reaction
holds more than the form shows. Adds it after allergyReactionRemove in every
ARB. No translation here is checked by a speaker of the language.

Run from the repo root, once:

    python3 -I tool/l10n/allergy_form_signs_2026_12_31.py && flutter gen-l10n
"""
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2] / 'lib' / 'l10n'
LANGS = ('en', 'es', 'fr', 'pt', 'it', 'ht', 'ar')
AFTER = 'allergyReactionRemove'


def t(*words):
    return dict(zip(LANGS, words, strict=True))


# key: (words per language, description, placeholders)
NEW = {
    'allergyReactionsStay': (t(
        'The recorded reaction has details this form does not show, so its signs stay as they are. You can add others.',
        'La reacción registrada tiene detalles que este formulario no muestra, así que sus signos se quedan como están. Puede añadir otros.',
        'La réaction enregistrée contient des détails que ce formulaire ne montre pas ; ses signes restent donc tels quels. Vous pouvez en ajouter d’autres.',
        'A reação registrada tem detalhes que este formulário não mostra, por isso seus sinais ficam como estão. Você pode adicionar outros.',
        'La reazione registrata ha dettagli che questo modulo non mostra, quindi i suoi segni restano come sono. Puoi aggiungerne altri.',
        'Reyaksyon ki anrejistre a gen detay fòm sa a pa montre, kidonk siy li yo rete jan yo ye a. Ou ka ajoute lòt.',
        'يحتوي التفاعل المسجَّل على تفاصيل لا يعرضها هذا النموذج، لذا تبقى علاماته كما هي. يمكنك إضافة غيرها.'),
        "Allergy form, under the reactions: why the recorded ones have no remove button. The details are such things as a description or a route.", None),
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
