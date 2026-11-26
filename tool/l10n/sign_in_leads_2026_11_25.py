"""Messages for leads, PIN resets and lead-made notices (2026-11-25).

Grey decided on 2026-11-25 that devices are mostly personal, that whoever
sets up a device is its lead, and that only leads add people or reset PINs.
This writes the new and changed messages into every language file. English is
the template; the other languages are drafts written by Claude (AI), like the
rest of those files (their "@@x-review" line), not yet checked by a native
speaker or a clinician.

Run: python3 tool/l10n/sign_in_leads_2026_11_25.py
"""
import json
from pathlib import Path

L10N = Path(__file__).resolve().parents[2] / 'lib' / 'l10n'

NAME = {'placeholders': {'name': {'type': 'String'}}}
BY_NAME = {'placeholders': {'by': {'type': 'String'}, 'name': {'type': 'String'}}}

# key -> {lang: text}; metadata only in the English template.
MESSAGES = {
    'signInPinStopped': {
        'en': "{name}'s PIN has stopped working. Ask a lead on this phone to set a new one, or use the recovery code.",
        'es': 'El PIN de {name} dejó de funcionar. Pida a un responsable de este teléfono que le asigne uno nuevo, o use el código de recuperación.',
        'ar': 'توقف رمز PIN الخاص بـ {name} عن العمل. اطلب من مسؤول على هذا الهاتف تعيين رمز جديد، أو استخدم رمز الاسترداد.',
        'fr': "Le code PIN de {name} ne fonctionne plus. Demandez à un responsable de ce téléphone d'en définir un nouveau, ou utilisez le code de récupération.",
        'ht': 'PIN {name} sispann mache. Mande yon responsab sou telefòn sa a mete yon lòt, oswa sèvi ak kòd rekiperasyon an.',
        'it': 'Il PIN di {name} ha smesso di funzionare. Chieda a un responsabile di questo telefono di impostarne uno nuovo, oppure usi il codice di recupero.',
        'pt': 'O PIN de {name} deixou de funcionar. Peça a um responsável deste telefone que defina um novo, ou use o código de recuperação.',
    },
    'recoveryWriteBody': {
        'en': 'If nobody can sign in on this phone, this code is the only way back to its records. Write it on paper and keep the paper yourself, away from the phone. It is shown only now.',
        'es': 'Si nadie puede entrar en este teléfono, este código es la única forma de volver a sus registros. Escríbalo en papel y guarde el papel usted mismo, lejos del teléfono. Solo se muestra ahora.',
        'ar': 'إذا لم يتمكن أحد من الدخول إلى هذا الهاتف، فهذا الرمز هو الطريقة الوحيدة للعودة إلى سجلاته. اكتبه على ورقة واحتفظ بالورقة بنفسك، بعيدًا عن الهاتف. لن يُعرض إلا الآن.',
        'fr': "Si personne ne peut se connecter sur ce téléphone, ce code est le seul moyen de retrouver ses dossiers. Écrivez-le sur papier et gardez ce papier vous-même, loin du téléphone. Il n'est affiché que maintenant.",
        'ht': 'Si pèsonn pa ka antre nan telefòn sa a, kòd sa a se sèl fason pou jwenn dosye li yo ankò. Ekri l sou papye epi kenbe papye a ou menm, lwen telefòn nan. Se kounye a sèlman yo montre l.',
        'it': 'Se nessuno può accedere a questo telefono, questo codice è l\'unico modo per tornare ai suoi dati. Lo scriva su carta e conservi il foglio lei stesso, lontano dal telefono. Viene mostrato solo ora.',
        'pt': 'Se ninguém conseguir entrar neste telefone, este código é a única forma de voltar aos seus registos. Escreva-o em papel e guarde o papel consigo, longe do telefone. Só é mostrado agora.',
    },
    'noticesTitle': {
        'en': 'Changes to who can sign in',
        'es': 'Cambios en quién puede entrar',
        'ar': 'تغييرات في من يمكنه الدخول',
        'fr': 'Changements dans qui peut se connecter',
        'ht': 'Chanjman nan kiyès ki ka antre',
        'it': 'Modifiche a chi può accedere',
        'pt': 'Alterações em quem pode entrar',
    },
    'noticeAddedBy': {
        'en': '{by} added {name}.',
        'es': '{by} agregó a {name}.',
        'ar': 'أضاف {by} {name}.',
        'fr': '{by} a ajouté {name}.',
        'ht': '{by} ajoute {name}.',
        'it': '{by} ha aggiunto {name}.',
        'pt': '{by} adicionou {name}.',
        '@': BY_NAME,
    },
    'noticePinResetBy': {
        'en': '{by} set a new PIN for {name}.',
        'es': '{by} asignó un PIN nuevo a {name}.',
        'ar': 'عيّن {by} رمز PIN جديدًا لـ {name}.',
        'fr': '{by} a défini un nouveau code PIN pour {name}.',
        'ht': '{by} mete yon nouvo PIN pou {name}.',
        'it': '{by} ha impostato un nuovo PIN per {name}.',
        'pt': '{by} definiu um novo PIN para {name}.',
        '@': BY_NAME,
    },
    'noticeMadeLeadBy': {
        'en': '{by} made {name} a lead.',
        'es': '{by} hizo responsable a {name}.',
        'ar': 'جعل {by} {name} مسؤولًا.',
        'fr': '{by} a nommé {name} responsable.',
        'ht': '{by} fè {name} tounen yon responsab.',
        'it': '{by} ha nominato {name} responsabile.',
        'pt': '{by} tornou {name} responsável.',
        '@': BY_NAME,
    },
    'peopleLead': {
        'en': 'Lead',
        'es': 'Responsable',
        'ar': 'مسؤول',
        'fr': 'Responsable',
        'ht': 'Responsab',
        'it': 'Responsabile',
        'pt': 'Responsável',
        '@': {'description': 'A person who may add people and set PINs on this device.'},
    },
    'peopleMakeLead': {
        'en': 'Make lead',
        'es': 'Hacer responsable',
        'ar': 'اجعله مسؤولًا',
        'fr': 'Nommer responsable',
        'ht': 'Fè l responsab',
        'it': 'Nomina responsabile',
        'pt': 'Tornar responsável',
    },
    'peopleOnlyLeads': {
        'en': 'Only a lead can add people or set PINs.',
        'es': 'Solo un responsable puede agregar personas o asignar PIN.',
        'ar': 'يمكن للمسؤول فقط إضافة أشخاص أو تعيين رموز PIN.',
        'fr': 'Seul un responsable peut ajouter des personnes ou définir des codes PIN.',
        'ht': 'Se yon responsab sèlman ki ka ajoute moun oswa mete PIN.',
        'it': 'Solo un responsabile può aggiungere persone o impostare i PIN.',
        'pt': 'Só um responsável pode adicionar pessoas ou definir PINs.',
    },
    'peopleChangeMyPin': {
        'en': 'Change my PIN',
        'es': 'Cambiar mi PIN',
        'ar': 'تغيير رمز PIN الخاص بي',
        'fr': 'Changer mon code PIN',
        'ht': 'Chanje PIN mwen',
        'it': 'Cambia il mio PIN',
        'pt': 'Mudar o meu PIN',
    },
    'changePinTitle': {
        'en': 'Choose a new PIN',
        'es': 'Elija un PIN nuevo',
        'ar': 'اختر رمز PIN جديدًا',
        'fr': 'Choisissez un nouveau code PIN',
        'ht': 'Chwazi yon nouvo PIN',
        'it': 'Scelga un nuovo PIN',
        'pt': 'Escolha um novo PIN',
    },
    'changePinBody': {
        'en': 'Someone else set your PIN, so they know it. Choose a new one that only you know.',
        'es': 'Otra persona asignó su PIN, así que lo conoce. Elija uno nuevo que solo usted sepa.',
        'ar': 'عيّن شخص آخر رمز PIN الخاص بك، لذا فهو يعرفه. اختر رمزًا جديدًا لا يعرفه سواك.',
        'fr': "Quelqu'un d'autre a défini votre code PIN, il le connaît donc. Choisissez-en un nouveau que vous seul connaissez.",
        'ht': 'Se yon lòt moun ki mete PIN ou, kidonk li konnen l. Chwazi yon nouvo PIN se ou sèl ki konnen.',
        'it': 'Un\'altra persona ha impostato il suo PIN, quindi lo conosce. Ne scelga uno nuovo che conosca solo lei.',
        'pt': 'Outra pessoa definiu o seu PIN, por isso conhece-o. Escolha um novo que só você saiba.',
    },
    'changePinFailed': {
        'en': 'Could not change the PIN: {detail}',
        'es': 'No se pudo cambiar el PIN: {detail}',
        'ar': 'تعذّر تغيير رمز PIN: {detail}',
        'fr': 'Impossible de changer le code PIN : {detail}',
        'ht': 'Pa t kapab chanje PIN nan: {detail}',
        'it': 'Impossibile cambiare il PIN: {detail}',
        'pt': 'Não foi possível mudar o PIN: {detail}',
        '@': {'placeholders': {'detail': {'type': 'String'}}},
    },
}

# New keys go after this one in every file.
AFTER = 'noticeOther'


def main() -> None:
    for path in sorted(L10N.glob('app_*.arb')):
        lang = path.stem.removeprefix('app_')
        data = json.loads(path.read_text(encoding='utf-8'))
        new = {k: v for k, v in MESSAGES.items() if k not in data}
        for k, v in MESSAGES.items():
            if k in data:
                data[k] = v[lang]
        out = {}
        for k, v in data.items():
            out[k] = v
            if k == AFTER:
                for nk, nv in new.items():
                    out[nk] = nv[lang]
                    if lang == 'en' and '@' in nv:
                        out[f'@{nk}'] = nv['@']
        assert all(k in out for k in MESSAGES), (lang, [k for k in MESSAGES if k not in out])
        path.write_text(json.dumps(out, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
        print(f'{path.name}: {len(new)} added, {len(MESSAGES) - len(new)} changed', flush=True)


if __name__ == '__main__':
    main()
