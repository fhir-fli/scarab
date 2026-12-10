import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/security/pin_wrap.dart';

import '../../../helpers/helpers.dart';

void main() {
  final key = List<int>.generate(32, (i) => i * 7 % 256);
  final salt = List<int>.generate(16, (i) => i);

  Future<List<int>> wrap(String pin, {String account = 'a1'}) =>
      const PinWrap().wrap(
        storeKey: key,
        pin: pin,
        salt: salt,
        accountId: account,
        params: fastKdf,
      );

  Future<List<int>?> unwrap(
    List<int> wrapped,
    String pin, {
    String account = 'a1',
    KdfParams params = fastKdf,
  }) => const PinWrap().unwrap(
    wrapped: wrapped,
    pin: pin,
    salt: salt,
    accountId: account,
    params: params,
  );

  test('the right PIN gives the key back', () async {
    expect(await unwrap(await wrap(goodPin), goodPin), key);
  });

  test('a wrong PIN gives nothing', () async {
    expect(await unwrap(await wrap(goodPin), otherPin), isNull);
  });

  test('two passwords that differ only above the first byte differ', () async {
    // U+0100 and U+0200 share their low byte. The secret is fed to Argon2id
    // as UTF-8, so no character of a password is lost.
    const a = '\u0100\u0100\u0100kiwi';
    const b = '\u0200\u0200\u0200kiwi';
    expect(await unwrap(await wrap(a), a), key);
    expect(await unwrap(await wrap(a), b), isNull);
  });

  test("one account's locked key does not open as another's", () async {
    expect(await unwrap(await wrap(goodPin), goodPin, account: 'a2'), isNull);
  });

  test('other Argon2id settings give nothing', () async {
    const other = KdfParams(memoryKib: 128, iterations: 1, parallelism: 1);
    expect(await unwrap(await wrap(goodPin), goodPin, params: other), isNull);
  });

  test('the same PIN locks differently each time', () async {
    expect(await wrap(goodPin), isNot(equals(await wrap(goodPin))));
  });

  test("new accounts use OWASP's Argon2id minimum", () {
    // Password Storage Cheat Sheet: 19 MiB, iteration count 2, parallelism 1.
    expect(KdfParams.owaspMinimum.memoryKib, 19 * 1024);
    expect(KdfParams.owaspMinimum.iterations, 2);
    expect(KdfParams.owaspMinimum.parallelism, 1);
  });

  test('the OWASP settings round-trip, and how long they take here', () async {
    final sw = Stopwatch()..start();
    final wrapped = await const PinWrap().wrap(
      storeKey: key,
      pin: goodPin,
      salt: salt,
      accountId: 'a1',
      params: KdfParams.owaspMinimum,
    );
    final back = await unwrap(
      wrapped,
      goodPin,
      params: KdfParams.owaspMinimum,
    );
    sw.stop();
    expect(back, key);
    // Measured, not asserted: the time on a phone is measured on the phone.
    printOnFailure('two Argon2id runs: ${sw.elapsedMilliseconds} ms');
  });
}
