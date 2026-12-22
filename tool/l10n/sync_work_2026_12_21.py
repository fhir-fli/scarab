"""Sync page: a PractitionerRole change (a person's occupation and
specialty) is named as their work, as a Practitioner change is named as
their account (specialty field, Grey 2026-12-21). Adds the keys after
syncKindAccountOf (and its description) in every ARB. Haitian Creole is
not checked by a Haitian speaker."""
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2] / 'lib' / 'l10n'
NEW = {
    'syncKindYourWork': {
        'en': 'Your work', 'es': 'Su trabajo', 'fr': 'Votre travail',
        'pt': 'Seu trabalho', 'it': 'Il tuo lavoro', 'ht': 'Travay ou',
        'ar': 'عملك'},
    'syncKindWorkOf': {
        'en': "{name}'s work", 'es': 'Trabajo de {name}',
        'fr': 'Travail de {name}', 'pt': 'Trabalho de {name}',
        'it': 'Lavoro di {name}', 'ht': 'Travay {name}', 'ar': 'عمل {name}'},
    'syncKindWorkGone': {
        'en': 'Work of someone no longer on this phone',
        'es': 'Trabajo de alguien que ya no está en este teléfono',
        'fr': "Travail de quelqu'un qui n'est plus sur ce téléphone",
        'pt': 'Trabalho de alguém que não está mais neste celular',
        'it': 'Lavoro di qualcuno che non è più su questo telefono',
        'ht': 'Travay yon moun ki pa sou telefòn sa a ankò',
        'ar': 'عمل شخص لم يعد على هذا الهاتف'},
}
DESC = {
    'syncKindYourWork': {'description': "Kind of change: the signed-in person's occupation and specialty (their PractitionerRole)."},
    'syncKindWorkOf': {'description': "Kind of change: another person's occupation and specialty on this phone.",
                       'placeholders': {'name': {'type': 'String'}}},
    'syncKindWorkGone': {'description': 'Kind of change: the occupation and specialty of someone whose account is no longer on this phone.'},
}

for path in sorted(ROOT.glob('app_*.arb')):
    lang = path.stem.split('_')[1]
    data = json.loads(path.read_text(encoding='utf-8'))
    if 'syncKindYourWork' in data:
        sys.exit(f'{path.name} already has the keys')
    after = '@syncKindAccountOf' if '@syncKindAccountOf' in data else 'syncKindAccountOf'
    out = {}
    for k, v in data.items():
        out[k] = v
        if k == after:
            for key, words in NEW.items():
                out[key] = words[lang]
                if lang == 'en':
                    out['@' + key] = DESC[key]
    if 'syncKindYourWork' not in out:
        sys.exit(f'no {after} in {path.name}')
    path.write_text(json.dumps(out, ensure_ascii=False, indent=2) + '\n',
                    encoding='utf-8')
    print(path.name, flush=True)
