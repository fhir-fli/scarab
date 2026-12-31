"""The Allergies page (the-tinkering allergies-v1, accepted 2026-12-28):
the status card and its buttons, the rows with their facts, the question
asked before an entry is retired, the folded list of entries not active,
and the notes a status change writes on the record. Adds the keys after
allergySubstanceNone in every ARB. No translation here is checked by a
speaker of the language.

Run from the repo root, once:

    python3 -I tool/l10n/allergies_page_2026_12_30.py && flutter gen-l10n
"""
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2] / 'lib' / 'l10n'
S = {'type': 'String'}
LANGS = ('en', 'es', 'fr', 'pt', 'it', 'ht', 'ar')


def t(en, es, fr, pt, it, ht, ar):
    return dict(zip(LANGS, (en, es, fr, pt, it, ht, ar)))


# key: (words per language, description, placeholders)
NEW = {
    'allergyCount': (t(
        '{count, plural, =1{1 allergy} other{{count} allergies}}',
        '{count, plural, =1{1 alergia} other{{count} alergias}}',
        '{count, plural, =1{1 allergie} other{{count} allergies}}',
        '{count, plural, =1{1 alergia} other{{count} alergias}}',
        '{count, plural, =1{1 allergia} other{{count} allergie}}',
        '{count, plural, =1{1 alèji} other{{count} alèji}}',
        '{count, plural, =1{حساسية واحدة} two{حساسيتان} few{{count} حساسيات} other{{count} حساسية}}'),
        'Allergies page, status: how many allergies are active.',
        {'count': {'type': 'int'}}),
    'allergiesNoneKnown': (t(
        'None known', 'Ninguna conocida', 'Aucune connue',
        'Nenhuma conhecida', 'Nessuna nota', 'Okenn yo konnen',
        'لا حساسية معروفة'),
        'Allergies page: the status, and the button that records, that the patient was asked and no allergy is known.', None),
    'allergiesCouldNot': (t(
        'Could not ask', 'No se pudo preguntar', 'Impossible d’interroger',
        'Não foi possível perguntar', 'Impossibile chiedere',
        'Nou pa t ka mande', 'تعذّر السؤال'),
        'Allergies page: the status, and the button that records, that nobody could ask the patient (unconscious, no shared language, no time).', None),
    'allergiesConfirmNothingNew': (t(
        'Confirm nothing new', 'Confirmar: nada nuevo',
        'Confirmer : rien de nouveau', 'Confirmar: nada de novo',
        'Conferma: niente di nuovo', 'Konfime: anyen nouvo',
        'تأكيد: لا جديد'),
        'Button: the patient was asked again and the allergy list is unchanged.', None),
    'allergyEnteredInError': (t(
        'Entered in error', 'Registrado por error', 'Saisi par erreur',
        'Registrado por engano', 'Inserito per errore', 'Antre pa erè',
        'أُدخل بالخطأ'),
        'Button and tag: this allergy entry was a mistake.', None),
    'allergyNoLongerActive': (t(
        'No longer active', 'Ya no está activa', 'Plus active',
        'Já não está ativa', 'Non più attiva', 'Pa aktif ankò',
        'لم تعد فعّالة'),
        'Button and tag: this allergy no longer applies to the patient.', None),
    'allergyMakeActiveAgain': (t(
        'Make active again', 'Volver a activar', 'Réactiver',
        'Reativar', 'Riattiva', 'Fè l aktif ankò', 'إعادة التفعيل'),
        'Button on an allergy that is no longer active.', None),
    'allergyInactiveFor': (t(
        '{name}: no longer active', '{name}: ya no está activa',
        '{name} : plus active', '{name}: já não está ativa',
        '{name}: non più attiva', '{name}: pa aktif ankò',
        '{name}: لم تعد فعّالة'),
        'Screen reader name of the No longer active button of one allergy.',
        {'name': S}),
    'allergyErrorFor': (t(
        '{name}: entered in error', '{name}: registrado por error',
        '{name} : saisi par erreur', '{name}: registrado por engano',
        '{name}: inserito per errore', '{name}: antre pa erè',
        '{name}: أُدخل بالخطأ'),
        'Screen reader name of the Entered in error button of one allergy.',
        {'name': S}),
    'allergyActiveAgainFor': (t(
        'Make {name} active again', 'Volver a activar {name}',
        'Réactiver {name}', 'Reativar {name}', 'Riattiva {name}',
        'Fè {name} aktif ankò', 'إعادة تفعيل {name}'),
        'Screen reader name of the Make active again button of one allergy.',
        {'name': S}),
    'allergiesActive': (t(
        'Active allergies', 'Alergias activas', 'Allergies actives',
        'Alergias ativas', 'Allergie attive', 'Alèji aktif',
        'الحساسيات الفعّالة'),
        'Heading of the list of active allergies when there are none.', None),
    'allergiesActiveCount': (t(
        'Active allergies ({count})', 'Alergias activas ({count})',
        'Allergies actives ({count})', 'Alergias ativas ({count})',
        'Allergie attive ({count})', 'Alèji aktif ({count})',
        'الحساسيات الفعّالة ({count})'),
        'Heading of the list of active allergies, with how many.',
        {'count': {'type': 'int'}}),
    'allergiesNotActive': (t(
        'Not active ({count})', 'No activas ({count})',
        'Non actives ({count})', 'Não ativas ({count})',
        'Non attive ({count})', 'Pa aktif ({count})',
        'غير فعّالة ({count})'),
        'Button that opens and closes the list of allergy entries no longer active or entered in error.',
        {'count': {'type': 'int'}}),
    'allergiesEmptyNone': (t(
        'No known allergies.', 'Sin alergias conocidas.',
        'Aucune allergie connue.', 'Sem alergias conhecidas.',
        'Nessuna allergia nota.', 'Pa gen alèji yo konnen.',
        'لا حساسية معروفة.'),
        'The list of active allergies when the patient was asked and none is known.', None),
    'allergiesEmptyCant': (t(
        'Nobody could ask about allergies. Ask as soon as it is possible.',
        'Nadie pudo preguntar por alergias. Pregunte en cuanto sea posible.',
        'Personne n’a pu interroger sur les allergies. Posez la question dès que possible.',
        'Ninguém pôde perguntar sobre alergias. Pergunte assim que for possível.',
        'Nessuno ha potuto chiedere delle allergie. Chiedere appena possibile.',
        'Pèsonn pa t ka mande sou alèji. Mande l depi sa posib.',
        'لم يتمكن أحد من السؤال عن الحساسية. اسأل حالما يمكن ذلك.'),
        'The list of active allergies when somebody recorded that they could not ask.', None),
    'allergiesEmptyNotAsked': (t(
        'Nobody has recorded whether this patient has allergies.',
        'Nadie ha registrado si este paciente tiene alergias.',
        'Personne n’a enregistré si ce patient a des allergies.',
        'Ninguém registrou se este paciente tem alergias.',
        'Nessuno ha registrato se questo paziente ha allergie.',
        'Pèsonn pa anrejistre si pasyan sa a gen alèji.',
        'لم يسجّل أحد إن كان لدى هذا المريض حساسية.'),
        'The list of active allergies when nobody has asked.', None),
    'allergyWhyCant': (t(
        'Why could you not ask?', '¿Por qué no pudo preguntar?',
        'Pourquoi n’avez-vous pas pu poser la question ?',
        'Por que não foi possível perguntar?',
        'Perché non è stato possibile chiedere?',
        'Poukisa ou pa t ka mande?', 'لماذا تعذّر السؤال؟'),
        'Question asked before Could not ask is saved.', None),
    'allergyCantUnconscious': (t(
        'Unconscious', 'Inconsciente', 'Inconscient', 'Inconsciente',
        'Incosciente', 'San konesans', 'فاقد الوعي'),
        'A reason nobody could ask about allergies. Saved on the record as written.', None),
    'allergyCantLanguage': (t(
        'No shared language', 'Sin idioma en común', 'Pas de langue commune',
        'Sem idioma em comum', 'Nessuna lingua comune',
        'Pa gen lang an komen', 'لا لغة مشتركة'),
        'A reason nobody could ask about allergies. Saved on the record as written.', None),
    'allergyCantTime': (t(
        'No time', 'Sin tiempo', 'Pas le temps', 'Sem tempo',
        'Nessun tempo', 'Pa gen tan', 'لا وقت'),
        'A reason nobody could ask about allergies. Saved on the record as written.', None),
    'allergyOtherReason': (t(
        'Other reason', 'Otro motivo', 'Autre raison', 'Outro motivo',
        'Altro motivo', 'Lòt rezon', 'سبب آخر'),
        'Label of the box where a reason is typed.', None),
    'allergyWhyInactive': (t(
        'Why is {name} no longer active?', '¿Por qué {name} ya no está activa?',
        'Pourquoi {name} n’est-elle plus active ?',
        'Por que {name} já não está ativa?',
        'Perché {name} non è più attiva?',
        'Poukisa {name} pa aktif ankò?', 'لماذا لم تعد {name} فعّالة؟'),
        'Question asked before an allergy is marked no longer active; name is the substance.',
        {'name': S}),
    'allergyWhyError': (t(
        'Why was {name} entered in error?',
        '¿Por qué se registró {name} por error?',
        'Pourquoi {name} a-t-elle été saisie par erreur ?',
        'Por que {name} foi registrada por engano?',
        'Perché {name} è stata inserita per errore?',
        'Poukisa {name} te antre pa erè?', 'لماذا أُدخلت {name} بالخطأ؟'),
        'Question asked before an allergy is marked entered in error; name is the substance.',
        {'name': S}),
    'allergyWhyTolerated': (t(
        'Tolerated since', 'Tolerada desde entonces', 'Tolérée depuis',
        'Tolerada desde então', 'Tollerata da allora', 'Sipòte l depi lè sa a',
        'تحمّلها منذ ذلك الحين'),
        'A reason an allergy is no longer active: the patient has since taken the substance without a reaction. Saved on the record as written.', None),
    'allergyWhyTested': (t(
        'Tested, not allergic', 'Con prueba: no es alérgico',
        'Testée : pas d’allergie', 'Testada: não é alérgico',
        'Testata: non allergico', 'Teste: pa fè alèji',
        'فُحصت: لا حساسية'),
        'A reason an allergy is no longer active: an allergy test was negative. Saved on the record as written.', None),
    'allergyWhyWrongPatient': (t(
        'Wrong patient', 'Paciente equivocado', 'Mauvais patient',
        'Paciente errado', 'Paziente sbagliato', 'Move pasyan',
        'مريض خاطئ'),
        'A reason an allergy was entered in error. Saved on the record as written.', None),
    'allergyWhyWrongSubstance': (t(
        'Wrong substance', 'Sustancia equivocada', 'Mauvaise substance',
        'Substância errada', 'Sostanza sbagliata', 'Move sibstans',
        'مادة خاطئة'),
        'A reason an allergy was entered in error. Saved on the record as written.', None),
    'allergyMarkInactive': (t(
        'Mark no longer active', 'Marcar como ya no activa',
        'Marquer comme plus active', 'Marcar como já não ativa',
        'Segna come non più attiva', 'Make l pa aktif ankò',
        'وضع علامة: لم تعد فعّالة'),
        'Button that saves an allergy as no longer active, once a reason is given.', None),
    'allergyMarkError': (t(
        'Mark entered in error', 'Marcar como registrado por error',
        'Marquer comme saisi par erreur', 'Marcar como registrado por engano',
        'Segna come inserito per errore', 'Make l antre pa erè',
        'وضع علامة: أُدخل بالخطأ'),
        'Button that saves an allergy as entered in error, once a reason is given.', None),
    'allergySave': (t(
        'Save', 'Guardar', 'Enregistrer', 'Salvar', 'Salva', 'Anrejistre',
        'حفظ'),
        'Button that saves the reason typed for Could not ask.', None),
    'allergyFactReaction': (t(
        'Reaction', 'Reacción', 'Réaction', 'Reação', 'Reazione', 'Reyaksyon',
        'التفاعل'),
        'Label of an allergy fact: what happened.', None),
    'allergyFactSeverity': (t(
        'Severity', 'Gravedad', 'Gravité', 'Gravidade', 'Gravità', 'Gravite',
        'الشدة'),
        'Label of an allergy fact: how bad the reaction was.', None),
    'allergyFactWhen': (t(
        'When it happened', 'Cuándo ocurrió', 'Date de survenue',
        'Quando ocorreu', 'Quando è successo', 'Kilè sa te rive',
        'متى حدث'),
        'Label of an allergy fact: when the allergy began or was identified.', None),
    'allergyFactWho': (t(
        'Who said', 'Quién lo dijo', 'Qui l’a dit', 'Quem disse',
        'Chi l’ha detto', 'Kiyès ki di sa', 'من قال'),
        'Label of an allergy fact: who reported the allergy (the patient, family, a health worker).', None),
    'allergyFactSure': (t(
        'How sure', 'Certeza', 'Degré de certitude', 'Certeza', 'Certezza',
        'Ki jan nou sèten', 'مدى التأكد'),
        'Label of an allergy fact: reported only, or confirmed.', None),
    'allergyFactRecorded': (t(
        'Recorded', 'Registrado', 'Enregistré', 'Registrado', 'Registrato',
        'Anrejistre', 'سُجّل'),
        'Label of an allergy fact: when it was recorded and by whom.', None),
    'allergyFactCriticality': (t(
        'Risk of a serious reaction', 'Riesgo de reacción grave',
        'Risque de réaction grave', 'Risco de reação grave',
        'Rischio di reazione grave', 'Risk reyaksyon grav',
        'خطر تفاعل شديد'),
        'Label of an allergy fact: AllergyIntolerance.criticality, the estimate of potential clinical harm of a future reaction.', None),
    'allergyFactLast': (t(
        'Last reaction', 'Última reacción', 'Dernière réaction',
        'Última reação', 'Ultima reazione', 'Dènye reyaksyon',
        'آخر تفاعل'),
        'Label of an allergy fact: AllergyIntolerance.lastOccurrence.', None),
    'allergyNotRecorded': (t(
        'Not recorded', 'No registrado', 'Non enregistré', 'Não registrado',
        'Non registrato', 'Pa anrejistre', 'غير مسجَّل'),
        'An allergy fact nobody recorded.', None),
    'allergySeverityName': (t(
        '{code, select, mild{Mild} moderate{Moderate} severe{Severe} other{}}',
        '{code, select, mild{Leve} moderate{Moderada} severe{Grave} other{}}',
        '{code, select, mild{Légère} moderate{Modérée} severe{Sévère} other{}}',
        '{code, select, mild{Leve} moderate{Moderada} severe{Grave} other{}}',
        '{code, select, mild{Lieve} moderate{Moderata} severe{Grave} other{}}',
        '{code, select, mild{Lejè} moderate{Mwayen} severe{Grav} other{}}',
        '{code, select, mild{خفيفة} moderate{متوسطة} severe{شديدة} other{}}'),
        'AllergyIntolerance.reaction.severity (hl7.org/fhir/reaction-event-severity), as a value standing alone.',
        {'code': S}),
    'allergySureName': (t(
        '{code, select, unconfirmed{Reported, not confirmed} presumed{Presumed} confirmed{Confirmed} refuted{Refuted} entered_in_error{Entered in error} other{}}',
        '{code, select, unconfirmed{Referida, sin confirmar} presumed{Presunta} confirmed{Confirmada} refuted{Descartada} entered_in_error{Registrado por error} other{}}',
        '{code, select, unconfirmed{Signalée, non confirmée} presumed{Présumée} confirmed{Confirmée} refuted{Réfutée} entered_in_error{Saisi par erreur} other{}}',
        '{code, select, unconfirmed{Relatada, não confirmada} presumed{Presumida} confirmed{Confirmada} refuted{Refutada} entered_in_error{Registrado por engano} other{}}',
        '{code, select, unconfirmed{Riferita, non confermata} presumed{Presunta} confirmed{Confermata} refuted{Esclusa} entered_in_error{Inserito per errore} other{}}',
        '{code, select, unconfirmed{Yo di sa, pa konfime} presumed{Sipoze} confirmed{Konfime} refuted{Yo demanti l} entered_in_error{Antre pa erè} other{}}',
        '{code, select, unconfirmed{مُبلَّغ عنها، غير مؤكدة} presumed{مفترضة} confirmed{مؤكدة} refuted{منفيّة} entered_in_error{أُدخل بالخطأ} other{}}'),
        'AllergyIntolerance.verificationStatus (allergyintolerance-verification), the code with - written as _.',
        {'code': S}),
    'allergyCriticalityName': (t(
        '{code, select, low{Low} high{High} unable_to_assess{Unable to assess} other{}}',
        '{code, select, low{Bajo} high{Alto} unable_to_assess{No se puede valorar} other{}}',
        '{code, select, low{Faible} high{Élevé} unable_to_assess{Impossible à évaluer} other{}}',
        '{code, select, low{Baixo} high{Alto} unable_to_assess{Impossível avaliar} other{}}',
        '{code, select, low{Basso} high{Alto} unable_to_assess{Non valutabile} other{}}',
        '{code, select, low{Ba} high{Wo} unable_to_assess{Pa ka evalye} other{}}',
        '{code, select, low{منخفض} high{مرتفع} unable_to_assess{يتعذّر التقييم} other{}}'),
        'AllergyIntolerance.criticality (allergy-intolerance-criticality), the code with - written as _.',
        {'code': S}),
    'allergyWhoName': (t(
        '{who, select, patient{Patient} family{Family or carer} healthWorker{Health worker} other{}}',
        '{who, select, patient{Paciente} family{Familiar o cuidador} healthWorker{Personal de salud} other{}}',
        '{who, select, patient{Patient} family{Famille ou aidant} healthWorker{Soignant} other{}}',
        '{who, select, patient{Paciente} family{Familiar ou cuidador} healthWorker{Profissional de saúde} other{}}',
        '{who, select, patient{Paziente} family{Familiare o caregiver} healthWorker{Operatore sanitario} other{}}',
        '{who, select, patient{Pasyan} family{Fanmi oswa moun k ap okipe l} healthWorker{Travayè sante} other{}}',
        '{who, select, patient{المريض} family{أحد أفراد الأسرة أو مقدّم الرعاية} healthWorker{عامل صحي} other{}}'),
        'Who said the patient has the allergy (AllergyIntolerance.asserter).',
        {'who': S}),
    'allergyByWho': (t(
        '{when} by {who}', '{when}, por {who}', '{when}, par {who}',
        '{when}, por {who}', '{when}, da {who}', '{when} ({who})',
        '{when} بواسطة {who}'),
        'A time and the person who did something then.',
        {'when': S, 'who': S}),
    'allergyChangedAt': (t(
        'changed {when}', 'modificado: {when}', 'modifié : {when}',
        'alterado: {when}', 'modificato: {when}', 'chanje: {when}',
        'عُدّل: {when}'),
        'After who recorded an allergy: when its entry was last changed; who is not known.',
        {'when': S}),
    'allergyChangedBy': (t(
        'changed {when} by {who}', 'modificado: {when}, por {who}',
        'modifié : {when}, par {who}', 'alterado: {when}, por {who}',
        'modificato: {when}, da {who}', 'chanje: {when} ({who})',
        'عُدّل: {when} بواسطة {who}'),
        'After who recorded an allergy: when its entry was last changed, and by whom.',
        {'when': S, 'who': S}),
    'allergyTagResolved': (t(
        'Resolved', 'Resuelta', 'Résolue', 'Resolvida', 'Risolta', 'Rezoud',
        'زالت'),
        'Tag on an allergy whose clinical status is resolved.', None),
    'allergyTagRefuted': (t(
        'Refuted', 'Descartada', 'Réfutée', 'Refutada', 'Esclusa',
        'Yo demanti l', 'منفيّة'),
        'Tag on an allergy whose verification status is refuted.', None),
    'allergyNoteInactive': (t(
        'No longer active: {reason}', 'Ya no está activa: {reason}',
        'Plus active : {reason}', 'Já não está ativa: {reason}',
        'Non più attiva: {reason}', 'Pa aktif ankò: {reason}',
        'لم تعد فعّالة: {reason}'),
        'The note written on an allergy record when it is marked no longer active.',
        {'reason': S}),
    'allergyNoteError': (t(
        'Entered in error: {reason}', 'Registrado por error: {reason}',
        'Saisi par erreur : {reason}', 'Registrado por engano: {reason}',
        'Inserito per errore: {reason}', 'Antre pa erè: {reason}',
        'أُدخل بالخطأ: {reason}'),
        'The note written on an allergy record when it is marked entered in error.',
        {'reason': S}),
    'allergyNoteNoneError': (t(
        '“None known” entered in error.',
        '«Ninguna conocida» registrado por error.',
        '« Aucune connue » saisi par erreur.',
        '“Nenhuma conhecida” registrado por engano.',
        '«Nessuna nota» inserito per errore.',
        '“Okenn yo konnen” antre pa erè.',
        '«لا حساسية معروفة» أُدخل بالخطأ.'),
        'The note written on the no-known-allergy record when it is marked entered in error.', None),
    'allergyNoteActiveAgain': (t(
        'Made active again.', 'Activada de nuevo.', 'Réactivée.',
        'Reativada.', 'Riattivata.', 'Yo fè l aktif ankò.',
        'أُعيد تفعيلها.'),
        'The note written on an allergy record when it is made active again.', None),
    'allergyNoteNoneEnded': (t(
        'No longer active: an allergy was recorded.',
        'Ya no está activa: se registró una alergia.',
        'Plus active : une allergie a été enregistrée.',
        'Já não está ativa: foi registrada uma alergia.',
        'Non più attiva: è stata registrata un’allergia.',
        'Pa aktif ankò: yo anrejistre yon alèji.',
        'لم تعد فعّالة: سُجّلت حساسية.'),
        'The note written on the no-known-allergy record when an allergy is active beside it.', None),
    'allergyMsgConfirmed': (t(
        'Confirmed {when}: nothing new.', 'Confirmado {when}: nada nuevo.',
        'Confirmé {when} : rien de nouveau.',
        'Confirmado {when}: nada de novo.',
        'Confermato {when}: niente di nuovo.', 'Konfime {when}: anyen nouvo.',
        'تم التأكيد {when}: لا جديد.'),
        'Said after Confirm nothing new is saved.', {'when': S}),
    'allergyMsgNone': (t(
        'Recorded: none known.', 'Registrado: ninguna conocida.',
        'Enregistré : aucune connue.', 'Registrado: nenhuma conhecida.',
        'Registrato: nessuna nota.', 'Anrejistre: okenn yo konnen.',
        'سُجّل: لا حساسية معروفة.'),
        'Said after None known is saved.', None),
    'allergyMsgCant': (t(
        'Recorded: could not ask.', 'Registrado: no se pudo preguntar.',
        'Enregistré : impossible d’interroger.',
        'Registrado: não foi possível perguntar.',
        'Registrato: impossibile chiedere.', 'Anrejistre: nou pa t ka mande.',
        'سُجّل: تعذّر السؤال.'),
        'Said after Could not ask is saved.', None),
    'allergyMsgNoneError': (t(
        '“None known” marked entered in error. The record reads “Not asked yet”.',
        '«Ninguna conocida» marcado como registrado por error. El registro dice «Aún no se ha preguntado».',
        '« Aucune connue » marqué comme saisi par erreur. Le dossier indique « Question pas encore posée ».',
        '“Nenhuma conhecida” marcado como registrado por engano. O registro diz “Ainda não perguntado”.',
        '«Nessuna nota» segnato come inserito per errore. La scheda riporta «Domanda non ancora posta».',
        '“Okenn yo konnen” make antre pa erè. Dosye a di “Poko mande”.',
        'وُضعت علامة «أُدخل بالخطأ» على «لا حساسية معروفة». السجل يقول «لم يُسأل بعد».'),
        'Said after None known is marked entered in error.', None),
    'allergyMsgInactive': (t(
        '{name} marked no longer active.', '{name} marcada como ya no activa.',
        '{name} marquée comme plus active.',
        '{name} marcada como já não ativa.',
        '{name} segnata come non più attiva.', '{name} make pa aktif ankò.',
        'وُضعت علامة «لم تعد فعّالة» على {name}.'),
        'Said after an allergy is marked no longer active.', {'name': S}),
    'allergyMsgError': (t(
        '{name} marked entered in error.',
        '{name} marcada como registrado por error.',
        '{name} marquée comme saisie par erreur.',
        '{name} marcada como registrado por engano.',
        '{name} segnata come inserita per errore.', '{name} make antre pa erè.',
        'وُضعت علامة «أُدخل بالخطأ» على {name}.'),
        'Said after an allergy is marked entered in error.', {'name': S}),
    'allergyMsgNowNotAsked': (t(
        'No allergy is active now, so the record reads “Not asked yet”. Ask again.',
        'Ya no hay ninguna alergia activa, así que el registro dice «Aún no se ha preguntado». Pregunte de nuevo.',
        'Aucune allergie n’est active, le dossier indique donc « Question pas encore posée ». Reposez la question.',
        'Nenhuma alergia está ativa agora, por isso o registro diz “Ainda não perguntado”. Pergunte de novo.',
        'Nessuna allergia è attiva ora, quindi la scheda riporta «Domanda non ancora posta». Chiedere di nuovo.',
        'Pa gen alèji aktif kounye a, kidonk dosye a di “Poko mande”. Mande ankò.',
        'لا توجد حساسية فعّالة الآن، لذا يقول السجل «لم يُسأل بعد». اسأل مجددًا.'),
        'Added after the last active allergy is retired.', None),
    'allergyMsgActiveAgain': (t(
        '{name} is active again.', '{name} está activa de nuevo.',
        '{name} est de nouveau active.', '{name} está ativa novamente.',
        '{name} è di nuovo attiva.', '{name} aktif ankò.',
        '{name} فعّالة من جديد.'),
        'Said after an allergy is made active again.', {'name': S}),
    'allergyMsgNoneGone': (t(
        '“None known” is no longer on the record.',
        '«Ninguna conocida» ya no figura en el registro.',
        '« Aucune connue » ne figure plus au dossier.',
        '“Nenhuma conhecida” já não consta no registro.',
        '«Nessuna nota» non è più nella scheda.',
        '“Okenn yo konnen” pa nan dosye a ankò.',
        '«لا حساسية معروفة» لم تعد في السجل.'),
        'Added after an allergy is made active again on a record that said none known.', None),
    'allergyMsgAlready': (t(
        '{name} is already on the active list.',
        '{name} ya está en la lista de activas.',
        '{name} figure déjà dans la liste active.',
        '{name} já está na lista de ativas.',
        '{name} è già nell’elenco delle attive.',
        '{name} deja sou lis aktif la.', '{name} موجودة أصلًا في القائمة الفعّالة.'),
        'Said when an allergy cannot be made active again because the same substance is already active.',
        {'name': S}),
    'allergyMsgFinishFirst': (t(
        'Finish or cancel the open question first.',
        'Termine o cancele primero la pregunta abierta.',
        'Terminez ou annulez d’abord la question ouverte.',
        'Termine ou cancele primeiro a pergunta aberta.',
        'Completare o annullare prima la domanda aperta.',
        'Fini oswa anile kesyon ki ouvè a anvan.',
        'أكمل السؤال المفتوح أو ألغِه أولًا.'),
        'Said when another row is retired while a reason is half typed.', None),
    'allergyMsgChanged': (t(
        'The allergy record has changed. Nothing was saved. Read it again, then repeat.',
        'El registro de alergias ha cambiado. No se guardó nada. Léalo de nuevo y repita.',
        'Le dossier d’allergies a changé. Rien n’a été enregistré. Relisez-le, puis recommencez.',
        'O registro de alergias mudou. Nada foi salvo. Leia de novo e repita.',
        'La scheda delle allergie è cambiata. Nulla è stato salvato. Rileggerla e ripetere.',
        'Dosye alèji a chanje. Anyen pa anrejistre. Reli l, epi refè l.',
        'تغيّر سجل الحساسية. لم يُحفظ شيء. اقرأه مجددًا ثم كرّر.'),
        'Said when a change is refused because the record is no longer as the screen showed it.', None),
    'allergyMsgNotSaved': (t(
        'Not saved. Nothing was changed.', 'No se guardó. No se cambió nada.',
        'Non enregistré. Rien n’a été modifié.',
        'Não foi salvo. Nada foi alterado.',
        'Non salvato. Nulla è stato modificato.',
        'Pa anrejistre. Anyen pa chanje.', 'لم يُحفظ. لم يتغيّر شيء.'),
        'Said when a change to the allergy record could not be saved.', None),
    'allergyStatusLabel': (t(
        'Allergy status', 'Estado de alergias', 'Statut des allergies',
        'Estado das alergias', 'Stato delle allergie', 'Eta alèji yo',
        'حالة الحساسية'),
        'Screen reader name of the card that says whether anybody asked about allergies.', None),
    'allergyFactKind': (t(
        'Kind of substance', 'Tipo de sustancia', 'Type de substance',
        'Tipo de substância', 'Tipo di sostanza', 'Kalite sibstans',
        'نوع المادة'),
        'Label of an allergy fact: AllergyIntolerance.category. Shown only when recorded.', None),
    'allergyKindName': (t(
        '{code, select, food{Food} medication{Medication} environment{Environment} biologic{Biologic} other{}}',
        '{code, select, food{Alimento} medication{Medicamento} environment{Ambiente} biologic{Biológico} other{}}',
        '{code, select, food{Aliment} medication{Médicament} environment{Environnement} biologic{Produit biologique} other{}}',
        '{code, select, food{Alimento} medication{Medicamento} environment{Ambiente} biologic{Biológico} other{}}',
        '{code, select, food{Alimento} medication{Farmaco} environment{Ambiente} biologic{Biologico} other{}}',
        '{code, select, food{Manje} medication{Medikaman} environment{Anviwònman} biologic{Pwodui byolojik} other{}}',
        '{code, select, food{غذاء} medication{دواء} environment{بيئة} biologic{مستحضر حيوي} other{}}'),
        'AllergyIntolerance.category (allergy-intolerance-category: food, medication, environment, biologic).',
        {'code': S}),
    'allergyFactType': (t(
        'Allergy or intolerance', 'Alergia o intolerancia',
        'Allergie ou intolérance', 'Alergia ou intolerância',
        'Allergia o intolleranza', 'Alèji oswa entolerans',
        'حساسية أم عدم تحمّل'),
        'Label of an allergy fact: AllergyIntolerance.type. Shown only when recorded.', None),
    'allergyTypeName': (t(
        '{code, select, allergy{Allergy} intolerance{Intolerance} other{}}',
        '{code, select, allergy{Alergia} intolerance{Intolerancia} other{}}',
        '{code, select, allergy{Allergie} intolerance{Intolérance} other{}}',
        '{code, select, allergy{Alergia} intolerance{Intolerância} other{}}',
        '{code, select, allergy{Allergia} intolerance{Intolleranza} other{}}',
        '{code, select, allergy{Alèji} intolerance{Entolerans} other{}}',
        '{code, select, allergy{حساسية} intolerance{عدم تحمّل} other{}}'),
        'AllergyIntolerance.type (allergy-intolerance-type: allergy, intolerance).',
        {'code': S}),
    'allergyReactionTo': (t(
        'to {substance}', 'a {substance}', 'à {substance}',
        'a {substance}', 'a {substance}', 'ak {substance}',
        'تجاه {substance}'),
        'Beside a reaction: the specific substance that caused it (AllergyIntolerance.reaction.substance), for example "to amoxicillin".',
        {'substance': S}),
    'allergyReactionRoute': (t(
        'route: {route}', 'vía: {route}', 'voie : {route}',
        'via: {route}', 'via: {route}', 'wout: {route}',
        'الطريق: {route}'),
        'Beside a reaction: how the patient met the substance (AllergyIntolerance.reaction.exposureRoute), for example "route: oral".',
        {'route': S}),
}
AFTER = 'allergySubstanceNone'

for path in sorted(ROOT.glob('app_*.arb')):
    lang = path.stem.split('_')[1]
    data = json.loads(path.read_text(encoding='utf-8'))
    if 'allergyCount' in data:
        sys.exit(f'{path.name} already has the keys')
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
    if 'allergyCount' not in out:
        sys.exit(f'no {AFTER} in {path.name}')
    path.write_text(json.dumps(out, ensure_ascii=False, indent=2) + '\n',
                    encoding='utf-8')
    print(path.name, flush=True)
