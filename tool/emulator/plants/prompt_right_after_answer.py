# Plants (never committed into lib): makes recover() ask the vault again the
# moment its first screen-lock read is answered, logging the second answer as
# a PLANT line. Run from the repo root, build a debug APK, run
# tool/emulator/vault_prompts.sh on it, then read
# `adb logcat -d -s flutter | grep PLANT`. Undo with git checkout.
import pathlib
p=pathlib.Path('lib/core/security/session.dart'); s=p.read_text()
a="    final (ok, wrapped) = await _vaultGet(current, RecoveryRecord.vaultName);"
b="""    final (ok, wrapped) = await _vaultGet(current, RecoveryRecord.vaultName);
    // ignore: avoid_print
    print('PLANT first answered ok=$ok');
    unawaited(_vaultGet(current, RecoveryRecord.vaultName).then((r) {
      // ignore: avoid_print
      print('PLANT one right after answered ok=${r.$1}');
    }));"""
assert s.count(a)==1; p.write_text(s.replace(a,b))
