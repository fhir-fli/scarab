// What the phone vault does when the screen lock is removed and set again
// after the screen-lock key pair was made. Drives itself with the host: it
// stores a copy behind the screen lock and one behind an unlocked phone,
// prints LOCK_TEST<TAB>ready, waits until the screen lock is gone (the host
// runs `locksettings clear`), prints LOCK_TEST<TAB>cleared, and waits until
// a screen lock is back (`locksettings set-pin`). Then a new copy behind the
// screen lock must store (it makes a new pair: recovery depends on it), the
// copy made behind an unlocked phone before the lock was removed must be
// refused as invalidated (removing the screen lock ends access), and a new
// one must store. Measured on Android 11, 12, 13, 14 and 16 emulators
// (tool/timing/lock_reset_emulators_2026-12-27.tsv). Emulators only: run by
// tool/device_tests/run_vault_test.sh.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:scarab/core/security/key_vault.dart';
import 'package:scarab/core/security/platform_key_vault.dart';

const _channel = MethodChannel('scarab/key_vault');

void _say(String what, [String detail = '']) =>
    // ignore: avoid_print
    print('LOCK_TEST\t$what\t$detail');

Future<void> _until(bool want) async {
  const vault = PlatformKeyVault();
  for (var i = 0; i < 600; i++) {
    if ((await vault.status()).screenLockSet == want) return;
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
  throw StateError('screen lock never became $want');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test('screen lock removed and set again', () async {
    const vault = PlatformKeyVault();
    await _until(true);
    await vault.put('lock-test', Uint8List(32));
    await _channel.invokeMethod<void>('put', {
      'name': 'lock-test-signin',
      'secret': Uint8List(32),
      'gate': VaultGate.unlockedPhone.name,
    });
    _say('ready');
    await _until(false);
    _say('cleared');
    await _until(true);
    Future<String> step(String method, String name, VaultGate gate) async {
      try {
        await _channel.invokeMethod<Object?>(method, {
          'name': name,
          if (method == 'put') 'secret': Uint8List(32),
          'gate': gate.name,
        });
        return 'ok';
      } on PlatformException catch (e) {
        return '${e.code}: ${e.message}';
      }
    }

    final sealed = await step('put', 'lock-test-2', VaultGate.screenLock);
    _say('sealed', sealed);
    // The sign-in key needs no confirmation, so Android leaves it in place
    // when the screen lock goes; the vault deletes it with the pair.
    final oldSignIn = await step(
      'get',
      'lock-test-signin',
      VaultGate.unlockedPhone,
    );
    _say('old sign-in', oldSignIn);
    final newSignIn = await step('put', 'lock-test-3', VaultGate.unlockedPhone);
    _say('new sign-in', newSignIn);
    expect(sealed, 'ok');
    expect(oldSignIn, startsWith('invalidated:'));
    expect(newSignIn, 'ok');
  }, timeout: const Timeout(Duration(minutes: 12)));
}
