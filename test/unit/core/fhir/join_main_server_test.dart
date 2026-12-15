// Joining a real fhirant main server (SCREEN-JOIN.md section 6: "One test
// joins a real in-process fhirant main server ... with a code made by
// POST /admin/device-invitations"). The main server runs here over https
// with its own certificate, as on its phone; the phone's store is Scarab's
// own DeviceStore.
import 'dart:io';

import 'package:fhirant_server/fhirant_server.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/helpers.dart';

void main() {
  late MainServerRig main;

  setUp(() async => main = await MainServerRig.start());
  tearDown(() => main.stop());

  test('a phone joins with a fresh code, and the store keeps where', () async {
    final phone = await memoryDevice();
    expect(await phone.mainServer(), isNull);
    await phone.joinMainServer(await main.invitation());
    expect(await phone.mainServer(), main.base);
  });

  test('the same code twice: refused 401 (used or run out)', () async {
    final code = await main.invitation();
    await (await memoryDevice()).joinMainServer(code);
    await expectLater(
      (await memoryDevice()).joinMainServer(code),
      throwsA(
        isA<DeviceJoinFailure>().having((e) => e.status, 'status', 401),
      ),
    );
  });

  test('the same phone again, with a new code: refused 400 (already '
      'registered)', () async {
    final phone = await memoryDevice();
    await phone.joinMainServer(await main.invitation());
    await expectLater(
      phone.joinMainServer(await main.invitation()),
      throwsA(
        isA<DeviceJoinFailure>().having((e) => e.status, 'status', 400),
      ),
    );
  });

  test('a certificate other than the one in the code: no join, and the '
      'store names no main server', () async {
    final phone = await memoryDevice();
    final other = List.filled(32, 'ab').join(':');
    await expectLater(
      phone.joinMainServer(await main.invitation(pin: other)),
      throwsA(isA<HandshakeException>()),
    );
    expect(await phone.mainServer(), isNull);
  });

  test('a main server that cannot be reached', () async {
    final phone = await memoryDevice();
    final code = await main.invitation();
    await main.stop();
    await expectLater(
      phone.joinMainServer(code),
      throwsA(isA<SocketException>()),
    );
    expect(await phone.mainServer(), isNull);
  });

  test('a code the main server never made: refused 401', () async {
    final phone = await memoryDevice();
    final made = await main.invitation();
    await expectLater(
      phone.joinMainServer(
        DeviceInvitation(
          mainServer: made.mainServer,
          code: 'not-a-code-it-made',
          certificate: made.certificate,
        ),
      ),
      throwsA(
        isA<DeviceJoinFailure>().having((e) => e.status, 'status', 401),
      ),
    );
  });
}
