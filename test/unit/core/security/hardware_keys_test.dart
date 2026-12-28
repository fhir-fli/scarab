import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/security/hardware_keys.dart';

// The in-memory keys behave as the phone's (integration_test/
// hardware_keys_test.dart checks those on an emulator).
void main() {
  test('seal, open, refuse a change or another key, delete', () async {
    final keys = MemoryHardwareKeys();
    await keys.make('a-1');
    await keys.make('a-2');
    final plain = Uint8List.fromList([1, 2, 3]);
    final sealed = await keys.seal('a-1', plain);
    await keys.make('a-1');
    expect(await keys.open('a-1', sealed), plain);
    await expectLater(
      keys.open('a-2', sealed),
      throwsA(isA<HardwareKeyChanged>()),
    );
    await expectLater(
      keys.open('a-1', Uint8List.fromList(sealed)..[13] ^= 1),
      throwsA(isA<HardwareKeyChanged>()),
    );
    await expectLater(
      keys.open('a-1', Uint8List(5)),
      throwsA(isA<HardwareKeyChanged>()),
    );
    expect(await keys.names('a-'), ['a-1', 'a-2']);
    await keys.delete('a-1');
    await keys.delete('a-1');
    await expectLater(
      keys.open('a-1', sealed),
      throwsA(isA<HardwareKeyMissing>()),
    );
    expect(await keys.names('a-'), ['a-2']);
    expect(() => keys.make(''), throwsArgumentError);
    await keys.make('tremulator-wrap-achieng@clinic: 1');
    expect(await keys.names('tremulator-'), [
      'tremulator-wrap-achieng@clinic: 1',
    ]);
    await keys.make('b');
    final empty = await keys.seal('b', Uint8List(0));
    expect(await keys.open('b', empty), isEmpty);
  });
}
