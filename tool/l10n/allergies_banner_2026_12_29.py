"""Allergy button in the patient banner (the-tinkering allergies-v1,
accepted 2026-12-28): the record's four states, each reaction, when it
happened, and who last confirmed. Adds the keys after allergiesViewAll in
every ARB, and takes out noAllergies ("No allergies recorded."), which
the banner no longer says: it says not asked instead. No translation here is checked by a speaker of the language."""
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2] / 'lib' / 'l10n'
S = {'type': 'String'}
NEW = {
    'allergiesNotAsked': {
        'en': 'Allergies not asked', 'es': 'Alergias: no se ha preguntado',
        'fr': 'Allergies : question non posée',
        'pt': 'Alergias: não foi perguntado',
        'it': 'Allergie: domanda non posta', 'ht': 'Yo pa mande sou alèji',
        'ar': 'لم يُسأل عن الحساسية'},
    'allergiesCouldNotAsk': {
        'en': 'Allergies: could not ask',
        'es': 'Alergias: no se pudo preguntar',
        'fr': 'Allergies : impossible d’interroger',
        'pt': 'Alergias: não foi possível perguntar',
        'it': 'Allergie: impossibile chiedere al paziente',
        'ht': 'Alèji: nou pa t ka mande', 'ar': 'الحساسية: تعذّر السؤال'},
    'allergiesNotAskedYet': {
        'en': 'Not asked yet', 'es': 'Aún no se ha preguntado',
        'fr': 'Question pas encore posée', 'pt': 'Ainda não perguntado',
        'it': 'Domanda non ancora posta', 'ht': 'Poko mande', 'ar': 'لم يُسأل بعد'},
    'allergiesCouldNotAskWhy': {
        'en': 'Could not ask: {why}', 'es': 'No se pudo preguntar: {why}',
        'fr': 'Impossible d’interroger : {why}',
        'pt': 'Não foi possível perguntar: {why}',
        'it': 'Impossibile chiedere al paziente: {why}',
        'ht': 'Nou pa t ka mande: {why}', 'ar': 'تعذّر السؤال: {why}'},
    'allergiesConfirmedBy': {
        'en': 'Last confirmed {when} by {who}',
        'es': 'Última confirmación: {when}, por {who}',
        'fr': 'Dernière confirmation : {when}, par {who}',
        'pt': 'Última confirmação: {when}, por {who}',
        'it': 'Ultima conferma: {when}, da {who}',
        'ht': 'Dènye konfimasyon: {when} ({who})',
        'ar': 'آخر تأكيد: {when}، بواسطة {who}'},
    'allergiesConfirmedAt': {
        'en': 'Last confirmed {when}', 'es': 'Última confirmación: {when}',
        'fr': 'Dernière confirmation : {when}',
        'pt': 'Última confirmação: {when}', 'it': 'Ultima conferma: {when}',
        'ht': 'Dènye konfimasyon: {when}', 'ar': 'آخر تأكيد: {when}'},
    'allergiesTriedBy': {
        'en': 'Recorded {when} by {who}',
        'es': 'Registrado el {when} por {who}',
        'fr': 'Enregistré le {when} par {who}',
        'pt': 'Registrado em {when} por {who}',
        'it': 'Registrato il {when} da {who}',
        'ht': 'Anrejistre {when} ({who})',
        'ar': 'سُجّل في {when} بواسطة {who}'},
    'allergiesNotConfirmed': {
        'en': 'Not confirmed yet', 'es': 'Aún sin confirmar',
        'fr': 'Pas encore confirmé', 'pt': 'Ainda não confirmado',
        'it': 'Non ancora confermato', 'ht': 'Poko konfime',
        'ar': 'لم يُؤكَّد بعد'},
    'allergiesOpen': {
        'en': 'Open allergies', 'es': 'Abrir alergias',
        'fr': 'Ouvrir les allergies', 'pt': 'Abrir alergias',
        'it': 'Apri allergie', 'ht': 'Louvri alèji yo', 'ar': 'فتح صفحة الحساسية'},
    'allergyReactionNone': {
        'en': 'Reaction not recorded', 'es': 'Reacción no registrada',
        'fr': 'Réaction non enregistrée', 'pt': 'Reação não registrada',
        'it': 'Reazione non registrata', 'ht': 'Reyaksyon pa anrejistre',
        'ar': 'لم يُسجَّل التفاعل'},
    'allergyWhen': {
        'en': 'When: {when}', 'es': 'Cuándo: {when}', 'fr': 'Quand : {when}',
        'pt': 'Quando: {when}', 'it': 'Quando: {when}', 'ht': 'Kilè: {when}',
        'ar': 'متى: {when}'},
    'allergyWhenNone': {
        'en': 'When not recorded', 'es': 'Fecha no registrada',
        'fr': 'Date non enregistrée', 'pt': 'Data não registrada',
        'it': 'Data non registrata', 'ht': 'Dat pa anrejistre',
        'ar': 'لم يُسجَّل التاريخ'},
    'allergyWhenFrom': {
        'en': 'from {when}', 'es': 'desde {when}',
        'fr': 'à partir de {when}', 'pt': 'desde {when}', 'it': 'da {when}',
        'ht': 'depi {when}', 'ar': 'منذ {when}'},
    'allergyWhenUntil': {
        'en': 'until {when}', 'es': 'hasta {when}', 'fr': 'jusqu’à {when}',
        'pt': 'até {when}', 'it': 'fino a {when}', 'ht': 'jiska {when}',
        'ar': 'حتى {when}'},
    'allergiesTriedAt': {
        'en': 'Recorded {when}', 'es': 'Registrado el {when}',
        'fr': 'Enregistré le {when}', 'pt': 'Registrado em {when}',
        'it': 'Registrato il {when}', 'ht': 'Anrejistre {when}',
        'ar': 'سُجّل في {when}'},
    'allergyNoKnownKind': {
        'en': '{code, select, 429625007{No known food allergy} 428607008{No known environmental allergy} 716184000{No known latex allergy} other{}}',
        'es': '{code, select, 429625007{Sin alergia alimentaria conocida} 428607008{Sin alergia ambiental conocida} 716184000{Sin alergia al látex conocida} other{}}',
        'fr': '{code, select, 429625007{Aucune allergie alimentaire connue} 428607008{Aucune allergie environnementale connue} 716184000{Aucune allergie au latex connue} other{}}',
        'pt': '{code, select, 429625007{Sem alergia alimentar conhecida} 428607008{Sem alergia ambiental conhecida} 716184000{Sem alergia ao látex conhecida} other{}}',
        'it': '{code, select, 429625007{Nessuna allergia alimentare nota} 428607008{Nessuna allergia ambientale nota} 716184000{Nessuna allergia al lattice nota} other{}}',
        'ht': '{code, select, 429625007{Pa gen alèji manje yo konnen} 428607008{Pa gen alèji anviwònman yo konnen} 716184000{Pa gen alèji latèks yo konnen} other{}}',
        'ar': '{code, select, 429625007{لا حساسية غذائية معروفة} 428607008{لا حساسية بيئية معروفة} 716184000{لا حساسية معروفة من اللاتكس} other{}}'},
    'ageOrOlder': {
        'en': '{age} or older', 'es': '{age} o más', 'fr': '{age} ou plus',
        'pt': '{age} ou mais', 'it': '{age} o più', 'ht': '{age} oswa plis',
        'ar': '{age} أو أكثر'},
    'ageOrYounger': {
        'en': '{age} or younger', 'es': '{age} o menos',
        'fr': '{age} ou moins', 'pt': '{age} ou menos', 'it': '{age} o meno',
        'ht': '{age} oswa mwens', 'ar': '{age} أو أقل'},
    'allergySubstanceNone': {
        'en': 'Substance not recorded', 'es': 'Sustancia no registrada',
        'fr': 'Substance non enregistrée', 'pt': 'Substância não registrada',
        'it': 'Sostanza non registrata', 'ht': 'Sibstans pa anrejistre',
        'ar': 'لم تُسجَّل المادة'},
}
DESC = {
    'allergiesNotAsked': {'description': 'Banner button: nobody has recorded whether the patient has allergies.'},
    'allergiesCouldNotAsk': {'description': 'Banner button: somebody tried and could not ask (unconscious, no shared language, no time).'},
    'allergiesNotAskedYet': {'description': 'Allergy status in words: nobody has asked.'},
    'allergiesCouldNotAskWhy': {'description': 'Allergy status in words, with the reason recorded.', 'placeholders': {'why': S}},
    'allergiesConfirmedBy': {'description': 'When the allergy list was last confirmed with the patient, and by whom.', 'placeholders': {'when': S, 'who': S}},
    'allergiesConfirmedAt': {'description': 'When the allergy list was last confirmed; who is not recorded.', 'placeholders': {'when': S}},
    'allergiesTriedBy': {'description': 'When somebody recorded that they could not ask about allergies, and who.', 'placeholders': {'when': S, 'who': S}},
    'allergiesNotConfirmed': {'description': 'The allergies shown have not been confirmed with the patient on this record.'},
    'allergiesOpen': {'description': 'Link from the banner to the Allergies page when no allergy is in force.'},
    'allergyReactionNone': {'description': 'An allergy with no reaction recorded.'},
    'allergyWhen': {'description': 'When the allergy began or was identified (AllergyIntolerance.onset[x]): a date, an age or the words given.', 'placeholders': {'when': S}},
    'allergyWhenNone': {'description': 'When the allergy began is not recorded.'},
    'allergyWhenFrom': {'description': 'A period with a start and no end.', 'placeholders': {'when': S}},
    'allergyWhenUntil': {'description': 'A period with an end and no start.', 'placeholders': {'when': S}},
    'allergiesTriedAt': {'description': 'When somebody recorded that they could not ask about allergies; who is not recorded.', 'placeholders': {'when': S}},
    'allergyNoKnownKind': {'description': 'A record that no allergy of one kind is known, named from its SNOMED CT code when it carries no words: food, environmental, latex.'},
    'ageOrOlder': {'description': 'An age range with only its lower end, in a unit other than years: the age comes with its unit ("18 mo or older").', 'placeholders': {'age': S}},
    'ageOrYounger': {'description': 'An age range with only its upper end, in a unit other than years ("18 mo or younger").', 'placeholders': {'age': S}},
    'allergySubstanceNone': {'description': 'An allergy record that names no substance.'},
}
AFTER = 'allergiesViewAll'

for path in sorted(ROOT.glob('app_*.arb')):
    lang = path.stem.split('_')[1]
    data = json.loads(path.read_text(encoding='utf-8'))
    if 'allergiesNotAsked' in data:
        sys.exit(f'{path.name} already has the keys')
    out = {}
    for k, v in data.items():
        out[k] = v
        if k == AFTER:
            for key, words in NEW.items():
                out[key] = words[lang]
                if lang == 'en':
                    out['@' + key] = DESC[key]
    out.pop('noAllergies', None)
    if 'allergiesNotAsked' not in out:
        sys.exit(f'no {AFTER} in {path.name}')
    path.write_text(json.dumps(out, ensure_ascii=False, indent=2) + '\n',
                    encoding='utf-8')
    print(path.name, flush=True)
