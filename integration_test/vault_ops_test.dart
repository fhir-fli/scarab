// Times 40 writes behind an unlocked phone in a row, each removed after.
// Each write first checks the screen-lock key pair (KeyVault.kt
// screenLockKeyAlive); a check that leaves a key store operation open
// fills the secure chip's operation slots, and the key store then has to
// end an old one before each new one starts. Prints
// VAULT_OPS<TAB>round<TAB>ms. A timing, with no limit to fail against. Run by tool/device_tests/run_vault_test.sh with TEST set.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:scarab/core/security/key_vault.dart';
import 'package:scarab/core/security/platform_key_vault.dart';

const _rounds = 40;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test('writes behind an unlocked phone, one after another', () async {
    const vault = PlatformKeyVault();
    // The screen-lock pair first, as first setup makes it.
    await vault.put('ops-sealed', Uint8List(32));
    await vault.remove('ops-sealed');
    for (var round = 0; round < _rounds; round++) {
      final t = Stopwatch()..start();
      await vault.put(
        'ops-$round',
        Uint8List(32),
        gate: VaultGate.unlockedPhone,
      );
      // ignore: avoid_print
      print('VAULT_OPS\t$round\t${t.elapsedMicroseconds / 1000}');
      await vault.remove('ops-$round');
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
