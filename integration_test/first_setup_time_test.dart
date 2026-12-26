// Measures, on a phone, where first setup's time goes after the second PIN
// (SessionController.createFirstAccount): the two Argon2id key derivations
// (the PIN's and the recovery code's, OWASP minimum settings), making the
// encrypted store, the phone vault's three writes, and the whole call.
// The whole call uses the in-memory vault; the vault writes are timed on
// their own, under names of their own, removed after. The vault's hardware
// keys already exist on a phone that was set up, so making them, which a
// fresh install's first setup does once, is not in these numbers. Run
// alone:
//
//   flutter drive --profile --driver=test_driver/integration_test.dart \
//     --target=integration_test/first_setup_time_test.dart -d SERIAL
//
// flutter drive takes the app off the phone when it ends (measured
// 2026-12-26 on the Pixel 7: keystore clearNamespace for the app as each
// run ended), so the phone's accounts, store and keys go with it.
//
// Prints one line per timing: SETUP_TIME<TAB>what<TAB>round<TAB>ms.
// Round 0 is the first of each, printed but not a warm repeat.
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:scarab/core/security/file_store_opener.dart';
import 'package:scarab/core/security/key_vault.dart';
import 'package:scarab/core/security/pin_rules.dart';
import 'package:scarab/core/security/pin_wrap.dart';
import 'package:scarab/core/security/platform_key_vault.dart';
import 'package:scarab/core/security/session.dart';

import '../test/helpers/helpers.dart';

const _rounds = 5;

void _say(String what, int round, Stopwatch t) =>
    // ignore: avoid_print
    print('SETUP_TIME\t$what\t$round\t${t.elapsedMicroseconds / 1000}');

Uint8List _bytes(int n) {
  final r = Random.secure();
  return Uint8List.fromList(List<int>.generate(n, (_) => r.nextInt(256)));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test('first setup: where the time goes', () async {
    final rules = await PinRules.load(rootBundle);
    const vault = PlatformKeyVault();
    for (var round = 0; round <= _rounds; round++) {
      // The three writes first setup makes, as it makes them: the PIN's
      // copy and the recovery code's behind the screen lock, the everyday
      // copy behind an unlocked phone. Names of their own, removed after.
      for (final (what, gate) in [
        ('vault_put_screenlock', VaultGate.screenLock),
        ('vault_put_unlocked', VaultGate.unlockedPhone),
      ]) {
        final name = 'timing-$what-$round';
        final t = Stopwatch()..start();
        await vault.put(name, _bytes(60), gate: gate);
        _say(what, round, t);
        await vault.remove(name);
      }

      // One Argon2id wrap, as each of the PIN and the recovery code get.
      var t = Stopwatch()..start();
      await const PinWrap().wrap(
        storeKey: _bytes(32),
        pin: '482917',
        salt: _bytes(16),
        accountId: 'timing',
        params: KdfParams.owaspMinimum,
      );
      _say('argon2id_wrap', round, t);

      // Making a new encrypted store and its tables.
      final dir = Directory.systemTemp.createTempSync('setup_time');
      t = Stopwatch()..start();
      final store = await FileStoreOpener(
        File('${dir.path}/scarab.db'),
      ).open(_bytes(32));
      _say('store_create', round, t);
      await store.close();
      dir.deleteSync(recursive: true);

      // The whole call, with the real Argon2id settings and with the
      // tests' fast ones: the difference is what the derivations cost
      // inside it.
      for (final (name, kdf) in [
        ('setup_owasp', KdfParams.owaspMinimum),
        ('setup_fastkdf', fastKdf),
      ]) {
        final rig = await SessionRig.create();
        final c = ProviderContainer(
          overrides: rig.overrides(kdf: kdf, pinRules: rules).cast(),
        );
        final ctl = c.read(sessionProvider.notifier);
        await ctl.start();
        t = Stopwatch()..start();
        await ctl.createFirstAccount(
          work: clinicianWork,
          name: 'Test Clinician',
          pin: '482917',
        );
        _say(name, round, t);
        await ctl.lock();
        c.dispose();
      }
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
