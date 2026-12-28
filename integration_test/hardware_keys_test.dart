// Named hardware keys on a phone (HardwareKeys.kt): each name its own key,
// deleting it leaves what it sealed unreadable, a changed byte is refused,
// and the vault's own keys are never listed or deleted. Prints how long
// each make took (HW_KEYS<TAB>make_ms<TAB>n), for Tremulator's plan
// (F01-STEP3-PLAN.md, one make at each purge). Run with
// TEST=integration_test/hardware_keys_test.dart
// tool/device_tests/run_vault_test.sh on an emulator; a phone only with
// its owner's go.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:scarab/core/security/hardware_keys.dart';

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
    expect(await keys.names(''), isNot(contains('scarab_vault_pair')));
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
    expect(() => keys.make('no spaces'), throwsArgumentError);
    for (final n in await keys.names('hwtest-')) {
      await keys.delete(n);
    }
    expect(await keys.names('hwtest-'), isEmpty);

    const clock = DeviceClock();
    final up = await clock.uptime();
    _say('uptime_ms', up.inMilliseconds);
    _say('boot_count', '${await clock.bootCount()}');
    expect(up, greaterThan(Duration.zero));
    _say('done');
  });
}
