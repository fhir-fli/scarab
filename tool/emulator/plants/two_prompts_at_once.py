# Plants (never committed into lib): makes recover() ask the vault twice
# at once, logging each answer as PLANT lines. Run from the repo root,
# build a debug APK, run tool/emulator/vault_prompts.sh on it, then read
# `adb logcat -d -s flutter | grep PLANT`. Undo with git checkout.
import pathlib
p=pathlib.Path('lib/core/security/session.dart'); s=p.read_text()
a="    final (ok, wrapped) = await _vaultGet(current, RecoveryRecord.vaultName);"
b="""    // PLANT (never committed): a second prompt asked while the first is up.
    final second = _vaultGet(current, RecoveryRecord.vaultName);
    // ignore: avoid_print
    print('PLANT two asked');
    final (ok, wrapped) = await _vaultGet(current, RecoveryRecord.vaultName);
    // ignore: avoid_print
    print('PLANT awaited one answered ok=$ok');
    unawaited(second.then((r) {
      // ignore: avoid_print
      print('PLANT other one answered ok=${r.$1}');
    }));"""
assert s.count(a)==1; p.write_text(s.replace(a,b))
