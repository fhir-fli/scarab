// Named hardware keys on a phone (HardwareKeys.kt): each name its own key,
// deleting it leaves what it sealed unreadable, a changed byte is refused,
// the vault's own keys are never listed or deleted, and from Android 15
// the keys are refused while the phone is locked (the host locks it when
// the test prints HW_KEYS lock_me). Prints how long
// each make took (HW_KEYS<TAB>make_ms<TAB>n), for Tremulator's plan
// (F01-STEP3-PLAN.md, one make at each purge). Run with
// TEST=integration_test/hardware_keys_test.dart
// tool/device_tests/run_vault_test.sh on an emulator; a phone only with
// its owner's go.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:scarab/core/security/hardware_keys.dart';
import 'package:scarab/core/security/key_vault.dart';
import 'package:scarab/core/security/platform_key_vault.dart';

void _say(String what, [Object detail = '']) =>
    // ignore: avoid_print
    print('HW_KEYS\t$what\t$detail');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test('named keys: seal, open, refuse a change, delete', () async {
    const keys = PlatformHardwareKeys();
    for (final n in await keys.names('hwtest-')) {
      await keys.delete(n);
    }
    final made = <int>[];
    for (var i = 0; i < 10; i++) {
      final watch = Stopwatch()..start();
      await keys.make('hwtest-a-$i');
      made.add(watch.elapsedMilliseconds);
      _say('make_ms', made.last);
    }
    // A second make of a name keeps its key.
    final plain = Uint8List.fromList(List.generate(300, (i) => i % 256));
    final sealed = await keys.seal('hwtest-a-0', plain);
    await keys.make('hwtest-a-0');
    expect(await keys.open('hwtest-a-0', sealed), plain);
    // Another name is another key.
    await expectLater(
      keys.open('hwtest-a-1', sealed),
      throwsA(isA<HardwareKeyChanged>()),
    );
    final changed = Uint8List.fromList(sealed)..[20] ^= 1;
    await expectLater(
      keys.open('hwtest-a-0', changed),
      throwsA(isA<HardwareKeyChanged>()),
    );
    expect(
      await keys.names('hwtest-a-'),
      [
        for (var i = 0; i < 10; i++) 'hwtest-a-$i',
      ]..sort(),
    );
    // The vault's own keys: its screen-lock pair exists once it stores
    // something, and is neither listed nor deleted from here (a write
    // behind an unlocked phone needs that pair alive).
    const vault = PlatformKeyVault();
    await vault.put('hwtest', Uint8List(32));
    expect(await keys.names(''), isNot(contains('scarab_vault_pair')));
    await keys.delete('scarab_vault_pair');
    await keys.delete('scarab_sign_in_key');
    await vault.put('hwtest-2', Uint8List(32), gate: VaultGate.unlockedPhone);
    // Any text names a key, as Tremulator's KeyVault takes.
    const odd = 'tremulator-wrap-achieng@clinic: \u00e9 1';
    await keys.make(odd);
    expect(await keys.names('tremulator-wrap-'), [odd]);
    final empty = await keys.seal(odd, Uint8List(0));
    expect(await keys.open(odd, empty), isEmpty);
    await keys.delete(odd);
    await keys.delete('hwtest-a-0');
    await keys.delete('hwtest-a-0');
    await expectLater(
      keys.open('hwtest-a-0', sealed),
      throwsA(isA<HardwareKeyMissing>()),
    );
    await expectLater(
      keys.seal('hwtest-a-0', plain),
      throwsA(isA<HardwareKeyMissing>()),
    );
    expect(() => keys.make(''), throwsArgumentError);
    for (final n in await keys.names('hwtest-')) {
      await keys.delete(n);
    }
    expect(await keys.names('hwtest-'), isEmpty);

    const clock = DeviceClock();
    final up = await clock.uptime();
    _say('uptime_ms', up.inMilliseconds);
    _say('boot_count', '${await clock.bootCount()}');
    expect(up, greaterThan(Duration.zero));

    // Locked: from Android 15 the keys refuse; below, they are not gated.
    final api = int.parse(
      RegExp(r'API (\d+)')
          .firstMatch((await vault.status()).platform)!
          .group(1)!,
    );
    await keys.make('hwtest-lock');
    _say('lock_me');
    var outcome = 'never refused';
    for (var i = 0; i < 60; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      try {
        await keys.seal('hwtest-lock', Uint8List(4));
      } on HardwareKeysLocked {
        outcome = 'locked';
        break;
      }
    }
    _say('while_locked', outcome);
    expect(outcome, api >= 35 ? 'locked' : 'never refused');
    _say('done');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
