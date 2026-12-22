"""Specialty field strings (Grey 2026-12-21: optional specialty on a
person's work; SNOMED names, Spanish from SNOMED's Spanish edition,
English elsewhere). Adds the keys after "occupationOther" in every ARB.
Haitian Creole is not checked by a Haitian speaker."""
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2] / 'lib' / 'l10n'
NEW = {
    'specialtyLabel': {
        'en': 'Specialty (optional)', 'es': 'Especialidad (opcional)',
        'fr': 'Spécialité (facultatif)', 'pt': 'Especialidade (opcional)',
        'it': 'Specialità (facoltativa)', 'ht': 'Espesyalite (si ou vle)',
        'ar': 'التخصص (اختياري)'},
    'specialtySection': {
        'en': 'Specialty', 'es': 'Especialidad', 'fr': 'Spécialité',
        'pt': 'Especialidade', 'it': 'Specialità', 'ht': 'Espesyalite',
        'ar': 'التخصص'},
    'specialtyNone': {
        'en': 'No specialty', 'es': 'Sin especialidad',
        'fr': 'Aucune spécialité', 'pt': 'Sem especialidade',
        'it': 'Nessuna specialità', 'ht': 'Pa gen espesyalite',
        'ar': 'بدون تخصص'},
    'specialtyHint': {
        'en': 'Type to search', 'es': 'Escriba para buscar',
        'fr': 'Tapez pour chercher', 'pt': 'Digite para pesquisar',
        'it': 'Digita per cercare', 'ht': 'Tape pou chèche',
        'ar': 'اكتب للبحث'},
}
DESC = {
    'specialtyLabel': 'Label of the optional specialty drop-down on a person\'s work (SNOMED CT medical specialties).',
    'specialtySection': 'Heading above the specialty on a person\'s page.',
    'specialtyNone': 'The drop-down choice for a person with no specialty.',
    'specialtyHint': 'Helper under the specialty drop-down: typing filters the list.',
}

for path in sorted(ROOT.glob('app_*.arb')):
    lang = path.stem.split('_')[1]
    data = json.loads(path.read_text(encoding='utf-8'))
    if 'specialtyLabel' in data:
        sys.exit(f'{path.name} already has the specialty keys')
    out = {}
    for k, v in data.items():
        out[k] = v
        if k == 'occupationOther':
            for key, words in NEW.items():
                out[key] = words[lang]
                if lang == 'en':
                    out['@' + key] = {'description': DESC[key]}
    if 'specialtyLabel' not in out:
        sys.exit(f'no occupationOther in {path.name}')
    path.write_text(json.dumps(out, ensure_ascii=False, indent=2) + '\n',
                    encoding='utf-8')
    print(path.name, flush=True)
