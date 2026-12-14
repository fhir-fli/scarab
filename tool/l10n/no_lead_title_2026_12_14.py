"""No "lead" title (Grey, 2026-12-14).

Grey: "calling it a lead is confusing"; on "phone admin": "admin still sounds too much.
Its accurate, but again, I have epic installed on my phone, I don't consider myself an
admin for it." Then "yes" to: no title; what a lead was is an ability, "Can add people and
set PINs"; a phone with one person shows nothing about it; messages say "someone who can
add people on this phone". The rules do not change. Drawn in the-tinkering people-v2.

This renames the keys that named a lead and rewrites every message that said "lead" in
every language file, each new key where the old one was. It also fixes the stopped-PIN
messages, which said "a colleague who can sign in here" though only someone who can add
people sets a PIN, and adds "...Alone" forms that offer only the recovery code when nobody
else on the phone can (on a one-person phone nothing names the ability). Run it on
origin/main's language files (2026-12-14), not on its own output. English is the template; the
other languages are drafts written by Claude (AI), like the rest of those files (their
"@@x-review" line), not yet checked by a native speaker or a clinician.

Run: python3 tool/l10n/no_lead_title_2026_12_14.py
"""
import json
from pathlib import Path

L10N = Path(__file__).resolve().parents[2] / 'lib' / 'l10n'

NAME = {'placeholders': {'name': {'type': 'String'}}}

# old key -> (new key, {lang: text}, English metadata or None). Same key: text only.
MESSAGES = {
    'peopleLead': ('peopleAddsPeople', {
        'en': 'Adds people',
        'es': 'Añade personas',
        'ar': 'يضيف أشخاصًا',
        'fr': 'Ajoute des personnes',
        'ht': 'Ajoute moun',
        'it': 'Aggiunge persone',
        'pt': 'Adiciona pessoas',
    }, {'description': 'In a person\'s line on People, when more than one person is on the phone: they can add people and set PINs.'}),
    'roleLeadHint': ('peopleCanAddPeopleHint', {
        'en': 'Also gives and takes away roles. Does not open charts by itself',
        'es': 'También asigna y quita funciones. No abre historias clínicas por sí mismo',
        'ar': 'يمنح الأدوار ويسحبها أيضًا. لا يفتح الملفات بمفرده',
        'fr': "Attribue et retire aussi les rôles. N'ouvre pas de dossier à lui seul",
        'ht': 'Li bay epi retire wòl tou. Li pa ouvri dosye poukont li',
        'it': 'Assegna e toglie anche i ruoli. Da solo non apre cartelle',
        'pt': 'Também atribui e retira funções. Por si só não abre processos',
    }, None),
    'peopleOnlyLeads': ('peopleCannotAddPeople', {
        'en': 'You cannot add people or set PINs and passwords on this phone. Ask someone who can.',
        'es': 'Usted no puede añadir personas ni asignar PIN y contraseñas en este teléfono. Pídalo a alguien que pueda.',
        'ar': 'لا يمكنك إضافة أشخاص أو تعيين رموز PIN وكلمات المرور على هذا الهاتف. اطلب ذلك ممن يستطيع.',
        'fr': 'Vous ne pouvez pas ajouter de personnes ni définir de PIN et mots de passe sur ce téléphone. Demandez à quelqu\'un qui le peut.',
        'ht': 'Ou pa ka ajoute moun ni mete PIN ak modpas sou telefòn sa a. Mande yon moun ki kapab.',
        'it': 'Lei non può aggiungere persone né impostare PIN e password su questo telefono. Lo chieda a chi può.',
        'pt': 'Não pode adicionar pessoas nem definir PINs e senhas neste telefone. Peça a alguém que possa.',
    }, None),
    'peopleOnlyLeadsRoles': ('peopleAskToChangeRoles', {
        'en': 'Ask someone who can add people on this phone to change roles.',
        'es': 'Pida a alguien que pueda añadir personas en este teléfono que cambie las funciones.',
        'ar': 'اطلب ممن يستطيع إضافة أشخاص على هذا الهاتف تغيير الأدوار.',
        'fr': 'Demandez à une personne qui peut ajouter des personnes sur ce téléphone de modifier les rôles.',
        'ht': 'Mande yon moun ki ka ajoute moun sou telefòn sa a chanje wòl yo.',
        'it': 'Chieda a chi può aggiungere persone su questo telefono di cambiare i ruoli.',
        'pt': 'Peça a alguém que possa adicionar pessoas neste telefone que mude as funções.',
    }, None),
    'peopleLastLead': ('peopleNobodyElseCanAdd', {
        'en': 'Nobody else on this phone can. Give it to someone else first',
        'es': 'Nadie más en este teléfono puede hacerlo. Primero déselo a otra persona',
        'ar': 'لا أحد غيره على هذا الهاتف يستطيع ذلك. امنحه لشخص آخر أولًا',
        'fr': "Personne d'autre sur ce téléphone ne le peut. Donnez-le d'abord à quelqu'un d'autre",
        'ht': 'Pa gen lòt moun sou telefòn sa a ki kapab. Bay yon lòt moun li anvan',
        'it': 'Nessun altro su questo telefono può farlo. Prima lo dia a un\'altra persona',
        'pt': 'Mais ninguém neste telefone pode. Primeiro dê-o a outra pessoa',
    }, {'description': 'Under "Can add people and set PINs" for the only person on the phone who can: it cannot be turned off.'}),
    'workYouAreLead': ('workYouCanAddPeople', {
        'en': 'You set up this phone, so you can add people, give them roles and set their PINs.',
        'es': 'Usted configuró este teléfono, así que puede añadir personas, asignarles funciones y establecer sus PIN.',
        'ar': 'أنت من أعدّ هذا الهاتف، لذا يمكنك إضافة الأشخاص ومنحهم الأدوار وضبط أرقام PIN الخاصة بهم.',
        'fr': 'Vous avez configuré ce téléphone, vous pouvez donc ajouter des personnes, leur attribuer des rôles et définir leurs codes PIN.',
        'ht': 'Se ou ki prepare telefòn sa a, kidonk ou ka ajoute moun, ba yo wòl epi mete PIN yo.',
        'it': 'Ha configurato lei questo telefono, quindi può aggiungere persone, assegnare loro i ruoli e impostarne i PIN.',
        'pt': 'Configurou este telefone, por isso pode adicionar pessoas, atribuir-lhes funções e definir os PIN delas.',
    }, None),
    'workTheyAreLead': ('workTheyCanAddPeople', {
        'en': 'They will be able to add people, give them roles and set their PINs.',
        'es': 'Esta persona podrá añadir personas, asignarles funciones y establecer sus PIN.',
        'ar': 'سيتمكن هذا الشخص من إضافة الأشخاص ومنحهم الأدوار وضبط أرقام PIN الخاصة بهم.',
        'fr': 'Cette personne pourra ajouter des personnes, leur attribuer des rôles et définir leurs codes PIN.',
        'ht': 'Moun sa a pral kapab ajoute moun, ba yo wòl epi mete PIN yo.',
        'it': 'Questa persona potrà aggiungere persone, assegnare loro i ruoli e impostarne i PIN.',
        'pt': 'Esta pessoa poderá adicionar pessoas, atribuir-lhes funções e definir os PIN delas.',
    }, None),
    'signInPinStopped': ('signInPinStopped', {
        'en': "{name}'s PIN has stopped working. Ask someone who can add people on this phone to set a new one, or use the recovery code.",
        'es': 'El PIN de {name} dejó de funcionar. Pida a alguien que pueda añadir personas en este teléfono que le asigne uno nuevo, o use el código de recuperación.',
        'ar': 'توقف رمز PIN الخاص بـ {name} عن العمل. اطلب ممن يستطيع إضافة أشخاص على هذا الهاتف تعيين رمز جديد، أو استخدم رمز الاسترداد.',
        'fr': "Le code PIN de {name} ne fonctionne plus. Demandez à une personne qui peut ajouter des personnes sur ce téléphone d'en définir un nouveau, ou utilisez le code de récupération.",
        'ht': 'PIN {name} sispann mache. Mande yon moun ki ka ajoute moun sou telefòn sa a mete yon lòt, oswa sèvi ak kòd rekiperasyon an.',
        'it': 'Il PIN di {name} ha smesso di funzionare. Chieda a chi può aggiungere persone su questo telefono di impostarne uno nuovo, oppure usi il codice di recupero.',
        'pt': 'O PIN de {name} deixou de funcionar. Peça a alguém que possa adicionar pessoas neste telefone que defina um novo, ou use o código de recuperação.',
    }, None),
    'signInPasswordStopped': ('signInPasswordStopped', {
        'en': "{name}'s password has stopped working. Ask someone who can add people on this phone to set a new one, or use the recovery code.",
        'es': 'La contraseña de {name} dejó de funcionar. Pida a alguien que pueda añadir personas en este teléfono que le asigne una nueva, o use el código de recuperación.',
        'ar': 'توقفت كلمة المرور الخاصة بـ {name} عن العمل. اطلب ممن يستطيع إضافة أشخاص على هذا الهاتف تعيين كلمة جديدة، أو استخدم رمز الاسترداد.',
        'fr': "Le mot de passe de {name} ne fonctionne plus. Demandez à une personne qui peut ajouter des personnes sur ce téléphone d'en définir un nouveau, ou utilisez le code de récupération.",
        'ht': 'Modpas {name} sispann mache. Mande yon moun ki ka ajoute moun sou telefòn sa a mete yon lòt, oswa sèvi ak kòd rekiperasyon an.',
        'it': 'La password di {name} ha smesso di funzionare. Chieda a chi può aggiungere persone su questo telefono di impostarne una nuova, oppure usi il codice di recupero.',
        'pt': 'A senha de {name} deixou de funcionar. Peça a alguém que possa adicionar pessoas neste telefone que defina uma nova, ou use o código de recuperação.',
    }, None),
    'msgPinStopped': ('msgPinStopped', {
        'en': "{name}'s PIN has stopped working after {tries} wrong tries. Ask someone who can add people on this phone to set a new one, or use the recovery code.",
        'es': 'El PIN de {name} dejó de funcionar tras {tries} intentos incorrectos. Pida a alguien que pueda añadir personas en este teléfono que le asigne uno nuevo, o use el código de recuperación.',
        'ar': 'توقف رقم PIN الخاص بـ {name} عن العمل بعد {tries} محاولات خاطئة. اطلب ممن يستطيع إضافة أشخاص على هذا الهاتف أن يعيّن رقمًا جديدًا، أو استخدم رمز الاسترداد.',
        'fr': "Le PIN de {name} ne fonctionne plus après {tries} essais incorrects. Demandez à une personne qui peut ajouter des personnes sur ce téléphone d'en définir un nouveau, ou utilisez le code de récupération.",
        'ht': 'PIN {name} sispann mache apre {tries} esè ki pa bon. Mande yon moun ki ka ajoute moun sou telefòn sa a mete yon nouvo PIN, oswa sèvi ak kòd rekiperasyon an.',
        'it': 'Il PIN di {name} non funziona più dopo {tries} tentativi errati. Chieda a chi può aggiungere persone su questo telefono di impostarne uno nuovo, oppure usi il codice di recupero.',
        'pt': 'O PIN de {name} parou de funcionar após {tries} tentativas erradas. Peça a alguém que possa adicionar pessoas neste telefone que defina um novo, ou use o código de recuperação.',
    }, None),
    'msgPasswordStopped': ('msgPasswordStopped', {
        'en': "{name}'s password has stopped working after {tries} wrong tries. Ask someone who can add people on this phone to set a new one, or use the recovery code.",
        'es': 'La contraseña de {name} dejó de funcionar tras {tries} intentos incorrectos. Pida a alguien que pueda añadir personas en este teléfono que le asigne una nueva, o use el código de recuperación.',
        'ar': 'توقفت كلمة المرور الخاصة بـ {name} عن العمل بعد {tries} محاولات خاطئة. اطلب ممن يستطيع إضافة أشخاص على هذا الهاتف أن يعيّن كلمة جديدة، أو استخدم رمز الاسترداد.',
        'fr': "Le mot de passe de {name} ne fonctionne plus après {tries} essais incorrects. Demandez à une personne qui peut ajouter des personnes sur ce téléphone d'en définir un nouveau, ou utilisez le code de récupération.",
        'ht': 'Modpas {name} sispann mache apre {tries} esè ki pa bon. Mande yon moun ki ka ajoute moun sou telefòn sa a mete yon nouvo modpas, oswa sèvi ak kòd rekiperasyon an.',
        'it': 'La password di {name} non funziona più dopo {tries} tentativi errati. Chieda a chi può aggiungere persone su questo telefono di impostarne una nuova, oppure usi il codice di recupero.',
        'pt': 'A senha de {name} parou de funcionar após {tries} tentativas erradas. Peça a alguém que possa adicionar pessoas neste telefone que defina uma nova, ou use o código de recuperação.',
    }, None),
    'personCodeBody': ('personCodeBody', {
        'en': 'To add {name} to another phone as the same person, someone there who can add people taps “Already signs in on another phone?” and scans this code. The code names the person; it does not sign anyone in.',
        'es': 'Para añadir a {name} a otro teléfono como la misma persona, alguien que puede añadir personas en ese teléfono toca «¿Ya inicia sesión en otro teléfono?» y escanea este código. El código identifica a la persona; no sirve para iniciar sesión.',
        'ar': 'لإضافة {name} إلى هاتف آخر بوصفه الشخص نفسه، يضغط من يستطيع إضافة أشخاص هناك «هل يسجّل الدخول على هاتف آخر بالفعل؟» ويمسح هذا الرمز. الرمز يحدّد الشخص، ولا يُسجّل دخول أحد.',
        'fr': 'Pour ajouter {name} à un autre téléphone comme la même personne, quelqu\'un qui peut ajouter des personnes sur ce téléphone touche « Se connecte déjà sur un autre téléphone ? » et scanne ce code. Le code désigne la personne ; il ne permet de connecter personne.',
        'ht': 'Pou ajoute {name} sou yon lòt telefòn kòm menm moun nan, yon moun ki ka ajoute moun sou telefòn sa a peze “Li deja konekte sou yon lòt telefòn?” epi eskane kòd sa a. Kòd la di ki moun li ye; li pa konekte pèsonn.',
        'it': 'Per aggiungere {name} a un altro telefono come la stessa persona, chi può aggiungere persone su quel telefono tocca «Accede già su un altro telefono?» e inquadra questo codice. Il codice indica la persona; non serve per accedere.',
        'pt': 'Para adicionar {name} a outro telefone como a mesma pessoa, alguém que pode adicionar pessoas nesse telefone toca em “Já entra em outro telefone?” e lê este código. O código identifica a pessoa; não serve para entrar.',
    }, None),
}

# Keys that did not exist, each placed after the named key.
NEW_AFTER = {
    'msgPinStopped': ('msgPinStoppedAlone', {
        'en': "{name}'s PIN has stopped working after {tries} wrong tries. Use the recovery code.",
        'es': 'El PIN de {name} dejó de funcionar tras {tries} intentos incorrectos. Use el código de recuperación.',
        'ar': 'توقف رقم PIN الخاص بـ {name} عن العمل بعد {tries} محاولات خاطئة. استخدم رمز الاسترداد.',
        'fr': 'Le PIN de {name} ne fonctionne plus après {tries} essais incorrects. Utilisez le code de récupération.',
        'ht': 'PIN {name} sispann mache apre {tries} esè ki pa bon. Sèvi ak kòd rekiperasyon an.',
        'it': 'Il PIN di {name} non funziona più dopo {tries} tentativi errati. Usi il codice di recupero.',
        'pt': 'O PIN de {name} parou de funcionar após {tries} tentativas erradas. Use o código de recuperação.',
    }, {'description': 'When nobody else on the phone who can add people can sign in (Grey 2026-12-14: on a one-person phone nothing names the ability).', 'placeholders': {'name': {'type': 'String'}, 'tries': {'type': 'int'}}}),
    'msgPasswordStopped': ('msgPasswordStoppedAlone', {
        'en': "{name}'s password has stopped working after {tries} wrong tries. Use the recovery code.",
        'es': 'La contraseña de {name} dejó de funcionar tras {tries} intentos incorrectos. Use el código de recuperación.',
        'ar': 'توقفت كلمة المرور الخاصة بـ {name} عن العمل بعد {tries} محاولات خاطئة. استخدم رمز الاسترداد.',
        'fr': 'Le mot de passe de {name} ne fonctionne plus après {tries} essais incorrects. Utilisez le code de récupération.',
        'ht': 'Modpas {name} sispann mache apre {tries} esè ki pa bon. Sèvi ak kòd rekiperasyon an.',
        'it': 'La password di {name} non funziona più dopo {tries} tentativi errati. Usi il codice di recupero.',
        'pt': 'A senha de {name} parou de funcionar após {tries} tentativas erradas. Use o código de recuperação.',
    }, {'description': 'As msgPinStoppedAlone, for a password.', 'placeholders': {'name': {'type': 'String'}, 'tries': {'type': 'int'}}}),
    'signInPinStopped': ('signInPinStoppedAlone', {
        'en': "{name}'s PIN has stopped working. Use the recovery code.",
        'es': 'El PIN de {name} dejó de funcionar. Use el código de recuperación.',
        'ar': 'توقف رمز PIN الخاص بـ {name} عن العمل. استخدم رمز الاسترداد.',
        'fr': 'Le code PIN de {name} ne fonctionne plus. Utilisez le code de récupération.',
        'ht': 'PIN {name} sispann mache. Sèvi ak kòd rekiperasyon an.',
        'it': 'Il PIN di {name} ha smesso di funzionare. Usi il codice di recupero.',
        'pt': 'O PIN de {name} deixou de funcionar. Use o código de recuperação.',
    }, {'description': 'On the sign-in screen when nobody else who can add people can sign in.', 'placeholders': {'name': {'type': 'String'}}}),
    'signInPasswordStopped': ('signInPasswordStoppedAlone', {
        'en': "{name}'s password has stopped working. Use the recovery code.",
        'es': 'La contraseña de {name} dejó de funcionar. Use el código de recuperación.',
        'ar': 'توقفت كلمة المرور الخاصة بـ {name} عن العمل. استخدم رمز الاسترداد.',
        'fr': 'Le mot de passe de {name} ne fonctionne plus. Utilisez le code de récupération.',
        'ht': 'Modpas {name} sispann mache. Sèvi ak kòd rekiperasyon an.',
        'it': 'La password di {name} ha smesso di funzionare. Usi il codice di recupero.',
        'pt': 'A senha de {name} deixou de funcionar. Use o código de recuperação.',
    }, {'description': 'As signInPinStoppedAlone, for a password.', 'placeholders': {'name': {'type': 'String'}}}),
    'peopleAddsPeople': ('peopleCanAddPeople', {
        'en': 'Can add people and set PINs',
        'es': 'Puede añadir personas y establecer PIN',
        'ar': 'يمكنه إضافة أشخاص وضبط أرقام PIN',
        'fr': 'Peut ajouter des personnes et définir les codes PIN',
        'ht': 'Ka ajoute moun epi mete PIN',
        'it': 'Può aggiungere persone e impostare i PIN',
        'pt': 'Pode adicionar pessoas e definir PIN',
    }, {'description': 'The switch on a person\'s page, and the box when adding someone: what a "lead" was (Grey 2026-12-14: no title).'}),
}


def main() -> None:
    for path in sorted(L10N.glob('app_*.arb')):
        lang = path.stem.removeprefix('app_')
        data = json.loads(path.read_text(encoding='utf-8'))
        missing = [k for k in MESSAGES if k not in data]
        assert not missing, (lang, missing)
        out = {}
        for k, v in data.items():
            if k.startswith('@') and k[1:] in MESSAGES:
                old = k[1:]
                new, _, meta = MESSAGES[old]
                out[f'@{new}'] = meta if meta is not None else v
                continue
            if k in MESSAGES:
                new, texts, meta = MESSAGES[k]
                out[new] = texts[lang]
                if lang == 'en' and meta is not None and f'@{k}' not in data:
                    out[f'@{new}'] = meta
                for after, (nk, nt, nm) in NEW_AFTER.items():
                    if after == new:
                        out[nk] = nt[lang]
                        if lang == 'en':
                            out[f'@{nk}'] = nm
                continue
            out[k] = v
        left = [k for k, v in out.items() if isinstance(v, str) and lang == 'en' and 'lead' in v.lower().replace('leading', '')]
        assert not left, left
        path.write_text(json.dumps(out, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
        print(f'{path.name}: {len(MESSAGES)} rewritten, {len(NEW_AFTER)} added', flush=True)


if __name__ == '__main__':
    main()
