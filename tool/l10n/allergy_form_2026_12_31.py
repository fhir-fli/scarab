"""The allergy form (the-tinkering allergies-v1, accepted 2026-12-28): the
buttons that open it, its fields, what it says, and the strip that says one
is started and not saved. Adds the keys after allergyMsgNotSaved in every
ARB. No translation here is checked by a speaker of the language.

Run from the repo root, once:

    python3 -I tool/l10n/allergy_form_2026_12_31.py && flutter gen-l10n
"""
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2] / 'lib' / 'l10n'
LANGS = ('en', 'es', 'fr', 'pt', 'it', 'ht', 'ar')
AFTER = 'allergyMsgNotSaved'
NAME = {'name': {'type': 'String'}}


def t(*words):
    return dict(zip(LANGS, words, strict=True))


# key: (words per language, description, placeholders)
NEW = {
    'allergyAdd': (t('Add allergy', 'Añadir alergia', 'Ajouter une allergie', 'Adicionar alergia', 'Aggiungi allergia', 'Ajoute alèji', 'إضافة حساسية'),
        'Button on the Allergies page, and the title of the form it opens.', None),
    'allergyChange': (t('Change', 'Cambiar', 'Modifier', 'Alterar', 'Modifica', 'Chanje', 'تعديل'),
        "Button on an allergy's row: opens the form with that allergy.", None),
    'allergyChangeFor': (t('Change {name}', 'Cambiar {name}', 'Modifier {name}', 'Alterar {name}', 'Modifica {name}', 'Chanje {name}', 'تعديل {name}'),
        'Screen-reader name of the Change button on an allergy.', NAME),
    'allergyChangeTitle': (t('Change allergy', 'Cambiar alergia', 'Modifier l’allergie', 'Alterar alergia', 'Modifica allergia', 'Chanje alèji', 'تعديل الحساسية'),
        'Title of the allergy form when it changes an entry.', None),
    'allergyCannotChange': (t(
        'This entry holds more than the form can show, so it cannot be changed here.',
        'Esta entrada contiene más de lo que el formulario puede mostrar, así que no se puede cambiar aquí.',
        'Cette entrée contient plus que ce que le formulaire peut montrer ; elle ne peut pas être modifiée ici.',
        'Este registro contém mais do que o formulário pode mostrar, por isso não pode ser alterado aqui.',
        'Questa voce contiene più di quanto il modulo può mostrare, quindi non si può modificare qui.',
        'Antre sa a gen plis pase sa fòm nan ka montre, kidonk ou pa ka chanje l isit la.',
        'يحتوي هذا الإدخال على أكثر مما يمكن للنموذج عرضه، لذا لا يمكن تعديله هنا.'),
        'On an allergy with several reactions or an onset the form has no box for, in place of Change.', None),
    'allergySubstanceLabel': (t('Substance', 'Sustancia', 'Substance', 'Substância', 'Sostanza', 'Sibstans', 'المادة'),
        'Allergy form: what the patient is allergic to.', None),
    'allergySubstanceHint': (t('Medicine, food or anything else.', 'Medicamento, alimento u otra cosa.', 'Médicament, aliment ou autre chose.', 'Medicamento, alimento ou outra coisa.', 'Farmaco, alimento o altro.', 'Medikaman, manje oswa nenpòt lòt bagay.', 'دواء أو طعام أو أي شيء آخر.'),
        'Allergy form, under Substance.', None),
    'allergySubstanceWrong': (t(
        'Wrong substance? Mark this one entered in error and add the right one.',
        '¿Sustancia equivocada? Marque esta como registrada por error y añada la correcta.',
        'Mauvaise substance ? Marquez celle-ci comme saisie par erreur et ajoutez la bonne.',
        'Substância errada? Marque esta como registrada por engano e adicione a correta.',
        'Sostanza sbagliata? Segna questa come inserita per errore e aggiungi quella giusta.',
        'Move sibstans? Make sa a kòm antre pa erè epi ajoute bon an.',
        'مادة خاطئة؟ ضع علامة على هذه بأنها أُدخلت بالخطأ وأضف الصحيحة.'),
        'Allergy form when changing: the substance itself cannot be changed.', None),
    'allergyNeedSubstance': (t('Enter what they are allergic to.', 'Escriba a qué es alérgico.', 'Indiquez à quoi la personne est allergique.', 'Escreva a que a pessoa é alérgica.', 'Scrivi a cosa è allergica la persona.', 'Ekri kisa moun nan fè alèji ak li.', 'اكتب ما لدى الشخص حساسية منه.'),
        'Allergy form: saved with no substance.', None),
    'allergyAlreadyForm': (t(
        '{name} is already on the list. Change that entry instead.',
        '{name} ya está en la lista. Cambie esa entrada.',
        '{name} est déjà sur la liste. Modifiez cette entrée.',
        '{name} já está na lista. Altere esse registro.',
        '{name} è già nell’elenco. Modifica quella voce.',
        '{name} deja nan lis la. Chanje antre sa a pito.',
        '{name} موجودة بالفعل في القائمة. عدّل ذلك الإدخال بدلًا من ذلك.'),
        'Allergy form: the substance is already an active allergy.', NAME),
    'allergyReactionsLabel': (t('Reactions', 'Reacciones', 'Réactions', 'Reações', 'Reazioni', 'Reyaksyon', 'التفاعلات'),
        'Allergy form: the box a reaction is typed in.', None),
    'allergyReactionsHint': (t('Type a reaction, then Add', 'Escriba una reacción y pulse Añadir', 'Saisissez une réaction, puis Ajouter', 'Escreva uma reação e toque em Adicionar', 'Scrivi una reazione, poi Aggiungi', 'Tape yon reyaksyon, epi Ajoute', 'اكتب تفاعلًا ثم اضغط إضافة'),
        'Allergy form: hint in the empty reactions box.', None),
    'allergyReactionAdd': (t('Add', 'Añadir', 'Ajouter', 'Adicionar', 'Aggiungi', 'Ajoute', 'إضافة'),
        'Allergy form: adds the reaction typed.', None),
    'allergyReactionAddLabel': (t('Add reaction', 'Añadir reacción', 'Ajouter une réaction', 'Adicionar reação', 'Aggiungi reazione', 'Ajoute reyaksyon', 'إضافة تفاعل'),
        'Screen-reader name of the Add button beside the reactions box.', None),
    'allergyReactionRemove': (t('Remove {name}', 'Quitar {name}', 'Retirer {name}', 'Remover {name}', 'Rimuovi {name}', 'Retire {name}', 'إزالة {name}'),
        'Allergy form: takes a reaction off.', NAME),
    'allergySeverityLabel': (t('Severity of the reaction', 'Gravedad de la reacción', 'Gravité de la réaction', 'Gravidade da reação', 'Gravità della reazione', 'Gravite reyaksyon an', 'شدة التفاعل'),
        'Allergy form: mild, moderate or severe.', None),
    'allergySeverityNeeds': (t('Add a reaction first.', 'Primero añada una reacción.', 'Ajoutez d’abord une réaction.', 'Adicione primeiro uma reação.', 'Aggiungi prima una reazione.', 'Ajoute yon reyaksyon anvan.', 'أضف تفاعلًا أولًا.'),
        'Allergy form, under the severity while no reaction is given.', None),
    'allergyWhenExamples': (t('2019, age 6, 8 years ago', '2019, a los 6 años, hace 8 años', '2019, à 6 ans, il y a 8 ans', '2019, aos 6 anos, há 8 anos', '2019, a 6 anni, 8 anni fa', '2019, laj 6 an, sa gen 8 an', '2019، عمر 6 سنوات، قبل 8 سنوات'),
        'Allergy form: hint in the empty When it happened box.', None),
    'allergyWhenEntered': (t('{when} (entered {day})', '{when} (anotado el {day})', '{when} (saisi le {day})', '{when} (anotado em {day})', '{when} (annotato il {day})', '{when} (antre {day})', '{when} (أُدخل في {day})'),
        'When an allergy happened, in words with no year in them, with the day they were written, so that "8 years ago" can still be worked out later.',
        {'when': {'type': 'String'}, 'day': {'type': 'String'}}),
    'allergyToday': (t('Today', 'Hoy', 'Aujourd’hui', 'Hoje', 'Oggi', 'Jodi a', 'اليوم'),
        'Allergy form: puts today in When it happened.', None),
    'allergySaveAgain': (t('Save and add another', 'Guardar y añadir otra', 'Enregistrer et en ajouter une autre', 'Salvar e adicionar outra', 'Salva e aggiungi un’altra', 'Anrejistre epi ajoute yon lòt', 'حفظ وإضافة أخرى'),
        'Allergy form button.', None),
    'allergyDiscardAsk': (t(
        'Discard this allergy? What you entered will be lost.',
        '¿Descartar esta alergia? Se perderá lo que escribió.',
        'Abandonner cette allergie ? Ce que vous avez saisi sera perdu.',
        'Descartar esta alergia? O que você escreveu será perdido.',
        'Scartare questa allergia? Quello che hai scritto andrà perso.',
        'Jete alèji sa a? Sa ou te antre a ap pèdi.',
        'تجاهل هذه الحساسية؟ سيُفقد ما أدخلته.'),
        'Allergy form: asked before what was typed is thrown away.', None),
    'allergyKeepEditing': (t('Keep editing', 'Seguir editando', 'Continuer la saisie', 'Continuar editando', 'Continua a scrivere', 'Kontinye ekri', 'متابعة التحرير'),
        'Allergy form: answer to Discard this allergy?', None),
    'allergyDiscard': (t('Discard', 'Descartar', 'Abandonner', 'Descartar', 'Scarta', 'Jete', 'تجاهل'),
        'Allergy form: answer to Discard this allergy?', None),
    'allergyMsgSaved': (t('{name} saved.', '{name}: guardada.', '{name} : enregistrée.', '{name}: salva.', '{name}: salvata.', '{name} anrejistre.', 'تم حفظ {name}.'),
        'Said after an allergy is added.', NAME),
    'allergyMsgEdited': (t('{name} changed.', '{name}: cambiada.', '{name} : modifiée.', '{name}: alterada.', '{name}: modificata.', '{name} chanje.', 'تم تعديل {name}.'),
        'Said after an allergy is changed.', NAME),
    'allergyFormChanged': (t(
        'This allergy was changed after you opened it. Nothing was saved. Cancel, then open it again.',
        'Esta alergia se cambió después de que la abriera. No se guardó nada. Cancele y ábrala de nuevo.',
        'Cette allergie a été modifiée après que vous l’avez ouverte. Rien n’a été enregistré. Annulez, puis rouvrez-la.',
        'Esta alergia foi alterada depois que você a abriu. Nada foi salvo. Cancele e abra-a de novo.',
        'Questa allergia è stata modificata dopo che l’hai aperta. Non è stato salvato nulla. Annulla, poi riaprila.',
        'Alèji sa a chanje apre ou te louvri l. Anyen pa anrejistre. Anile, epi louvri l ankò.',
        'تم تعديل هذه الحساسية بعد أن فتحتها. لم يُحفظ شيء. ألغِ ثم افتحها من جديد.'),
        'Allergy form: a save refused because the entry is no longer as it was opened.', None),
    'allergyFormFirst': (t('Save or cancel this change first.', 'Primero guarde o cancele este cambio.', 'Enregistrez ou annulez d’abord cette modification.', 'Primeiro salve ou cancele esta alteração.', 'Prima salva o annulla questa modifica.', 'Anrejistre oswa anile chanjman sa a anvan.', 'احفظ هذا التعديل أو ألغِه أولًا.'),
        'Allergy form: somebody tried to retire the entry the form is changing.', None),
    'allergyHeld': (t('An allergy you started is not saved.', 'Una alergia que empezó no está guardada.', 'Une allergie commencée n’est pas enregistrée.', 'Uma alergia que você começou não está salva.', 'Un’allergia che hai iniziato non è salvata.', 'Yon alèji ou te kòmanse pa anrejistre.', 'هناك حساسية بدأتها ولم تُحفظ.'),
        'Strip under the banner while an allergy form is started and put aside.', None),
    'allergyContinue': (t('Continue', 'Continuar', 'Continuer', 'Continuar', 'Continua', 'Kontinye', 'متابعة'),
        'Button on that strip: shows the form again.', None),
    'allergyFormLabel': (t('Allergy form', 'Formulario de alergia', 'Formulaire d’allergie', 'Formulário de alergia', 'Modulo allergia', 'Fòm alèji', 'نموذج الحساسية'),
        'Screen-reader name of the allergy form.', None),
    'allergyFormSize': (t('Form size', 'Tamaño del formulario', 'Taille du formulaire', 'Tamanho do formulário', 'Dimensione del modulo', 'Gwosè fòm nan', 'حجم النموذج'),
        'Screen-reader name of the handle between the chart and the allergy form.', None),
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
