// What the phone vault reports when the screen lock is removed and set
// again after the screen-lock key pair was made. Drives itself with the
// host: it prints LOCK_TEST<TAB>ready once the pair exists, waits until the
// screen lock is gone (the host runs `locksettings clear`), prints
// LOCK_TEST<TAB>cleared, waits until a screen lock is back (`locksettings
// set-pin`), then writes behind an unlocked phone, which checks the pair
// first, prints what came back, and fails unless it was refused
// because the key was gone. Android 15 or later only. Emulators only: run by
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
    _say('ready');
    await _until(false);
    _say('cleared');
    await _until(true);
    // The sign-in key would outlive the screen lock (it needs no
    // confirmation), so the write behind an unlocked phone must be refused.
    var unlocked = 'stored';
    try {
      await _channel.invokeMethod<void>('put', {
        'name': 'lock-test-2',
        'secret': Uint8List(32),
        'gate': VaultGate.unlockedPhone.name,
      });
    } on PlatformException catch (e) {
      unlocked = '${e.code}: ${e.message}';
    }
    _say('result', unlocked);
    try {
      await _channel.invokeMethod<void>('put', {
        'name': 'lock-test-3',
        'secret': Uint8List(32),
        'gate': VaultGate.screenLock.name,
      });
      _say('sealed', 'stored');
    } on PlatformException catch (e) {
      _say('sealed', '${e.code}: ${e.message}');
    }
    // Android 15 and later delete the key when the lock is removed, and
    // the vault relies on that there (KeyVault.kt notInvalidated): a key
    // still in place would be refused as invalidated too, but not as
    // missing. The emulator image here is Android 16.
    expect(unlocked, 'invalidated: vault key missing');
  }, timeout: const Timeout(Duration(minutes: 12)));
}
