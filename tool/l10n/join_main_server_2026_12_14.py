"""Join the main server (SCREEN-JOIN.md; the-tinkering join-v2, Grey 2026-12-14 "I think
join-v2 is ok").

Adds the words of Settings (Scarab's first) and of the join screen to every language file,
at the end. English is SCREEN-JOIN section 4's and join-v2's, word for word, except
joinRefused: SCREEN-JOIN has no message for a main server that refuses a phone for any
reason but a used code (401) or one already registered (400), so that one is ours. The
account menu's "People on this device" (hubPeople) goes: People is now reached through
Settings, as join-v2 draws it. The other languages are drafts written by Claude (AI), like the rest of those files (their
"@@x-review" line), not yet checked by a native speaker.

Run once, on origin/main's language files of 2026-12-14: python3 tool/l10n/join_main_server_2026_12_14.py
"""
import json
from pathlib import Path

L10N = Path(__file__).resolve().parents[2] / 'lib' / 'l10n'

ADDRESS = {'placeholders': {'address': {'type': 'String'}}}

# key -> ({lang: text}, English metadata)
NEW = {
    'settingsTitle': ({
        'en': 'Settings', 'es': 'Ajustes', 'fr': 'Paramètres', 'it': 'Impostazioni',
        'pt': 'Configurações', 'ht': 'Paramèt', 'ar': 'الإعدادات',
    }, {'description': 'Title of the Settings screen, opened from the account menu.'}),
    'settingsMainServer': ({
        'en': 'Main server', 'es': 'Servidor principal', 'fr': 'Serveur principal',
        'it': 'Server principale', 'pt': 'Servidor principal', 'ht': 'Sèvè prensipal',
        'ar': 'الخادم الرئيسي',
    }, {'description': 'Settings entry: the main server this phone syncs with. Never "site".'}),
    'settingsNotJoined': ({
        'en': 'Not joined', 'es': 'Sin conectar', 'fr': 'Non rattaché', 'it': 'Non collegato',
        'pt': 'Não ligado', 'ht': 'Pa konekte', 'ar': 'غير منضم',
    }, {'description': 'Under "Main server" in Settings: this phone has not joined one.'}),
    'settingsPeople': ({
        'en': 'People on this phone', 'es': 'Personas en este teléfono',
        'fr': 'Personnes sur ce téléphone', 'it': 'Persone su questo telefono',
        'pt': 'Pessoas neste telefone', 'ht': 'Moun sou telefòn sa a',
        'ar': 'الأشخاص على هذا الهاتف',
    }, {'description': 'Settings entry that opens People.'}),
    'settingsPeopleCount': ({
        'en': '{count, plural, =1{1 person} other{{count} people}}',
        'es': '{count, plural, =1{1 persona} other{{count} personas}}',
        'fr': '{count, plural, =1{1 personne} other{{count} personnes}}',
        'it': '{count, plural, =1{1 persona} other{{count} persone}}',
        'pt': '{count, plural, =1{1 pessoa} other{{count} pessoas}}',
        'ht': '{count, plural, =1{1 moun} other{{count} moun}}',
        'ar': '{count, plural, =1{شخص واحد} =2{شخصان} few{{count} أشخاص} many{{count} شخصًا} other{{count} شخص}}',
    }, {'description': 'Under "People on this phone": how many.', 'placeholders': {'count': {'type': 'int'}}}),
    'joinTitle': ({
        'en': 'Join the main server', 'es': 'Conectar al servidor principal',
        'fr': 'Rejoindre le serveur principal', 'it': 'Collegarsi al server principale',
        'pt': 'Ligar ao servidor principal', 'ht': 'Konekte ak sèvè prensipal la',
        'ar': 'الانضمام إلى الخادم الرئيسي',
    }, {'description': 'Title of the join screen.'}),
    'joinWhere': ({
        'en': 'On the main server: Administration, Apps, Add a phone. Then scan the code it shows.',
        'es': 'En el servidor principal: Administration, Apps, Add a phone. Después escanee el código que muestra.',
        'fr': 'Sur le serveur principal : Administration, Apps, Add a phone. Puis scannez le code affiché.',
        'it': 'Sul server principale: Administration, Apps, Add a phone. Poi scansioni il codice che mostra.',
        'pt': 'No servidor principal: Administration, Apps, Add a phone. Depois leia o código que ele mostra.',
        'ht': 'Sou sèvè prensipal la: Administration, Apps, Add a phone. Apre sa, eskane kòd li montre a.',
        'ar': 'على الخادم الرئيسي: Administration ثم Apps ثم Add a phone. ثم امسح الرمز الذي يظهره.',
    }, {'description': 'Where the code is. Administration, Apps and Add a phone are the main server app\'s own words (fhirant, English only), kept as they appear there.'}),
    'joinCameraWhy': ({
        'en': "Scarab needs the camera to read the main server's code. Android asks you next.",
        'es': 'Scarab necesita la cámara para leer el código del servidor principal. Android se lo pedirá a continuación.',
        'fr': 'Scarab a besoin de l\'appareil photo pour lire le code du serveur principal. Android vous le demande ensuite.',
        'it': 'Scarab ha bisogno della fotocamera per leggere il codice del server principale. Android glielo chiederà subito dopo.',
        'pt': 'O Scarab precisa da câmara para ler o código do servidor principal. O Android pede-lhe a seguir.',
        'ht': 'Scarab bezwen kamera a pou li kòd sèvè prensipal la. Android ap mande w sa apre.',
        'ar': 'يحتاج Scarab إلى الكاميرا لقراءة رمز الخادم الرئيسي. سيسألك Android بعد ذلك.',
    }, {'description': 'Said before the phone asks for the camera (Android guidance: explain first).'}),
    'joinContinue': ({
        'en': 'Continue', 'es': 'Continuar', 'fr': 'Continuer', 'it': 'Continua',
        'pt': 'Continuar', 'ht': 'Kontinye', 'ar': 'متابعة',
    }, {'description': 'Button: go on to the camera.'}),
    'joinCancel': ({
        'en': 'Cancel', 'es': 'Cancelar', 'fr': 'Annuler', 'it': 'Annulla',
        'pt': 'Cancelar', 'ht': 'Anile', 'ar': 'إلغاء',
    }, {'description': 'Button: leave the join screen before the camera.'}),
    'joinCameraRefused': ({
        'en': "Scarab needs the camera to read the main server's code. Without it this phone cannot join.",
        'es': 'Scarab necesita la cámara para leer el código del servidor principal. Sin ella, este teléfono no puede conectarse.',
        'fr': 'Scarab a besoin de l\'appareil photo pour lire le code du serveur principal. Sans lui, ce téléphone ne peut pas le rejoindre.',
        'it': 'Scarab ha bisogno della fotocamera per leggere il codice del server principale. Senza, questo telefono non può collegarsi.',
        'pt': 'O Scarab precisa da câmara para ler o código do servidor principal. Sem ela, este telefone não se pode ligar.',
        'ht': 'Scarab bezwen kamera a pou li kòd sèvè prensipal la. San li, telefòn sa a pa ka konekte.',
        'ar': 'يحتاج Scarab إلى الكاميرا لقراءة رمز الخادم الرئيسي. بدونها لا يمكن لهذا الهاتف الانضمام.',
    }, {'description': 'The camera was refused. No link to system settings (Android guidance).'}),
    'joinAskAgain': ({
        'en': 'Ask again', 'es': 'Preguntar de nuevo', 'fr': 'Redemander', 'it': 'Chiedi di nuovo',
        'pt': 'Perguntar de novo', 'ht': 'Mande ankò', 'ar': 'اسأل مرة أخرى',
    }, {'description': 'Button: ask for the camera again. Offered once: after two refusals Android no longer asks.'}),
    'joinBack': ({
        'en': 'Back', 'es': 'Atrás', 'fr': 'Retour', 'it': 'Indietro',
        'pt': 'Voltar', 'ht': 'Retounen', 'ar': 'رجوع',
    }, {'description': 'Button: back to Settings.'}),
    'joinCameraReads': ({
        'en': 'The camera reads the code by itself.',
        'es': 'La cámara lee el código sola.',
        'fr': 'L\'appareil photo lit le code tout seul.',
        'it': 'La fotocamera legge il codice da sola.',
        'pt': 'A câmara lê o código sozinha.',
        'ht': 'Kamera a li kòd la poukont li.',
        'ar': 'تقرأ الكاميرا الرمز تلقائيًا.',
    }, {'description': 'Under the camera view.'}),
    'joinJoining': ({
        'en': 'Joining {address}…', 'es': 'Conectando a {address}…', 'fr': 'Rattachement à {address}…',
        'it': 'Collegamento a {address}…', 'pt': 'A ligar a {address}…', 'ht': 'Ap konekte ak {address}…',
        'ar': 'جارٍ الانضمام إلى {address}…',
    }, {'description': 'While the main server is asked. No way back.', **ADDRESS}),
    'joinJoined': ({
        'en': 'Joined {address}.', 'es': 'Conectado a {address}.', 'fr': 'Rattaché à {address}.',
        'it': 'Collegato a {address}.', 'pt': 'Ligado a {address}.', 'ht': 'Konekte ak {address}.',
        'ar': 'تم الانضمام إلى {address}.',
    }, {'description': 'The main server took this phone.', **ADDRESS}),
    'joinDone': ({
        'en': 'Done', 'es': 'Listo', 'fr': 'Terminé', 'it': 'Fatto',
        'pt': 'Concluído', 'ht': 'Fini', 'ar': 'تم',
    }, {'description': 'Button: back to Settings after joining.'}),
    'joinUsed': ({
        'en': 'That code has been used or has run out. Ask for a new one on the main server.',
        'es': 'Ese código ya se usó o ha caducado. Pida uno nuevo en el servidor principal.',
        'fr': 'Ce code a déjà servi ou a expiré. Demandez-en un nouveau sur le serveur principal.',
        'it': 'Quel codice è già stato usato o è scaduto. Ne chieda uno nuovo sul server principale.',
        'pt': 'Esse código já foi usado ou expirou. Peça um novo no servidor principal.',
        'ht': 'Kòd sa a te deja sèvi oswa li ekspire. Mande yon lòt sou sèvè prensipal la.',
        'ar': 'استُخدم هذا الرمز أو انتهت صلاحيته. اطلب رمزًا جديدًا على الخادم الرئيسي.',
    }, {'description': 'The main server answered 401: the code is used, past its 10 minutes, or unknown (it cannot tell which).'}),
    'joinCertificate': ({
        'en': 'The main server answered with a different certificate. Do not join; tell its administrator.',
        'es': 'El servidor principal respondió con otro certificado. No se conecte; avise a su administrador.',
        'fr': 'Le serveur principal a répondu avec un autre certificat. Ne le rejoignez pas ; prévenez son administrateur.',
        'it': 'Il server principale ha risposto con un certificato diverso. Non si colleghi; avvisi il suo amministratore.',
        'pt': 'O servidor principal respondeu com outro certificado. Não se ligue; avise o seu administrador.',
        'ht': 'Sèvè prensipal la reponn ak yon lòt sètifika. Pa konekte; di administratè li.',
        'ar': 'أجاب الخادم الرئيسي بشهادة مختلفة. لا تنضم؛ أبلغ مسؤوله.',
    }, {'description': 'The main server\'s certificate is not the one in its code. "Administrator" is the main server\'s, as fhirant names it.'}),
    'joinUnreachable': ({
        'en': 'Could not reach {address}. Check both phones are on the same network.',
        'es': 'No se pudo llegar a {address}. Compruebe que los dos teléfonos están en la misma red.',
        'fr': 'Impossible de joindre {address}. Vérifiez que les deux téléphones sont sur le même réseau.',
        'it': 'Impossibile raggiungere {address}. Controlli che i due telefoni siano sulla stessa rete.',
        'pt': 'Não foi possível chegar a {address}. Verifique se os dois telefones estão na mesma rede.',
        'ht': 'Nou pa t ka jwenn {address}. Verifye de telefòn yo sou menm rezo a.',
        'ar': 'تعذّر الوصول إلى {address}. تحقق من أن الهاتفين على الشبكة نفسها.',
    }, {'description': 'No answer from the main server.', **ADDRESS}),
    'joinTaken': ({
        'en': "This phone is already registered there. Remove it on the main server's Apps tab, then scan a new code.",
        'es': 'Este teléfono ya está registrado allí. Quítelo en la pestaña Apps del servidor principal y escanee un código nuevo.',
        'fr': 'Ce téléphone y est déjà enregistré. Retirez-le dans l\'onglet Apps du serveur principal, puis scannez un nouveau code.',
        'it': 'Questo telefono è già registrato lì. Lo rimuova nella scheda Apps del server principale, poi scansioni un nuovo codice.',
        'pt': 'Este telefone já está registado lá. Retire-o no separador Apps do servidor principal e leia um código novo.',
        'ht': 'Telefòn sa a deja anrejistre la. Retire l nan onglè Apps sèvè prensipal la, apre sa eskane yon nouvo kòd.',
        'ar': 'هذا الهاتف مسجّل هناك بالفعل. أزله من تبويب Apps على الخادم الرئيسي، ثم امسح رمزًا جديدًا.',
    }, {'description': 'The main server answered 400: it already holds this phone.'}),
    'joinRefused': ({
        'en': 'The main server refused this phone ({status}). Tell its administrator.',
        'es': 'El servidor principal rechazó este teléfono ({status}). Avise a su administrador.',
        'fr': 'Le serveur principal a refusé ce téléphone ({status}). Prévenez son administrateur.',
        'it': 'Il server principale ha rifiutato questo telefono ({status}). Avvisi il suo amministratore.',
        'pt': 'O servidor principal recusou este telefone ({status}). Avise o seu administrador.',
        'ht': 'Sèvè prensipal la refize telefòn sa a ({status}). Di administratè li.',
        'ar': 'رفض الخادم الرئيسي هذا الهاتف ({status}). أبلغ مسؤوله.',
    }, {'description': 'Any other refusal, with the HTTP status. Ours: SCREEN-JOIN has no message for it.',
        'placeholders': {'status': {'type': 'int'}}}),
}


def main() -> None:
    for path in sorted(L10N.glob('app_*.arb')):
        lang = path.stem.split('_', 1)[1]
        data = json.loads(path.read_text(encoding='utf-8'))
        held = [k for k in NEW if k in data]
        assert not held, (lang, held)
        assert 'hubPeople' in data, lang
        data.pop('hubPeople')
        data.pop('@hubPeople', None)
        for key, (texts, meta) in NEW.items():
            data[key] = texts[lang]
            if lang == 'en':
                data[f'@{key}'] = meta
        en = [t['en'] for t, _ in NEW.values()]
        assert not any('site' in t.lower().split() or 'lead' in t.lower() for t in en), en
        path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
        print(f'{path.name}: {len(NEW)} added, hubPeople removed', flush=True)


if __name__ == '__main__':
    main()
