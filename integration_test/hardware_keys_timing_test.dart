// How long Tremulator's named keys take on a phone (HardwareKeys.kt):
// make, seal, open and delete of 20 fresh keys, each printed as
// HW_KEYS<TAB>op<TAB>i<TAB>ms, and where the keys live. Tremulator makes
// one at each purge (F01-STEP3-PLAN.md). Run on a phone someone uses only
// with its owner's go, through tool/device_tests/run_vault_ops_phone.sh
// with TEST set to this file (a separate app id).
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:scarab/core/security/hardware_keys.dart';

void _say(String op, int i, Object value) =>
    // ignore: avoid_print
    print('HW_KEYS\t$op\t$i\t$value');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test('time make, seal, open, delete', () async {
    const keys = PlatformHardwareKeys();
    for (final n in await keys.names('timing-')) {
      await keys.delete(n);
    }
    final plain = Uint8List(1024);
    Future<T> timed<T>(String op, int i, Future<T> Function() run) async {
      final watch = Stopwatch()..start();
      final out = await run();
      _say(op, i, watch.elapsedMicroseconds / 1000);
      return out;
    }

    for (var i = 0; i < 20; i++) {
      final name = 'timing-$i';
      await timed('make', i, () => keys.make(name));
      if (i == 0) _say('level', i, await keys.level(name));
      final sealed = await timed('seal', i, () => keys.seal(name, plain));
      expect(await timed('open', i, () => keys.open(name, sealed)), plain);
      await timed('delete', i, () => keys.delete(name));
    }
    expect(await keys.names('timing-'), isEmpty);
  }, timeout: const Timeout(Duration(minutes: 5)));
}
