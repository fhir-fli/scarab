// Joining a real fhirant main server (SCREEN-JOIN.md section 6: "One test
// joins a real in-process fhirant main server ... with a code made by
// POST /admin/device-invitations"). The main server runs here over https
// with its own certificate, as on its phone; the phone's store is Scarab's
// own DeviceStore.
import 'dart:io';

import 'package:fhirant_server/fhirant_server.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../../../helpers/helpers.dart';

/// Each join request's deadline, as the app's (joinDeadlineProvider).
const _deadline = Duration(seconds: 30);
void main() {
  late MainServerRig main;

  setUp(() async => main = await MainServerRig.start());
  tearDown(() => main.stop());

  test('a phone joins with a fresh code, and the store keeps where', () async {
    final phone = await memoryDevice();
    expect(await phone.mainServer(), isNull);
    await phone.joinMainServer(await main.invitation(), deadline: _deadline);
    expect(await phone.mainServer(), main.base);
  });

  test('the same code twice: refused 401 (used or run out)', () async {
    final code = await main.invitation();
    await (await memoryDevice()).joinMainServer(code, deadline: _deadline);
    await expectLater(
      (await memoryDevice()).joinMainServer(code, deadline: _deadline),
      throwsA(
        isA<DeviceJoinFailure>().having((e) => e.status, 'status', 401),
      ),
    );
  });

  test('a phone refused a used code joins with a new one', () async {
    final used = await main.invitation();
    await (await memoryDevice()).joinMainServer(used, deadline: _deadline);
    final phone = await memoryDevice();
    await expectLater(
      phone.joinMainServer(used, deadline: _deadline),
      throwsA(
        isA<DeviceJoinFailure>().having((e) => e.status, 'status', 401),
      ),
    );
    expect(await phone.mainServer(), isNull);
    await phone.joinMainServer(await main.invitation(), deadline: _deadline);
    expect(await phone.mainServer(), main.base);
  });

  test('the same phone again, with a new code: refused 400 (already '
      'registered)', () async {
    final phone = await memoryDevice();
    await phone.joinMainServer(await main.invitation(), deadline: _deadline);
    await expectLater(
      phone.joinMainServer(await main.invitation(), deadline: _deadline),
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
      phone.joinMainServer(
        await main.invitation(pin: other),
        deadline: _deadline,
      ),
      throwsA(isA<HandshakeException>()),
    );
    expect(await phone.mainServer(), isNull);
  });

  test('a main server that cannot be reached', () async {
    final phone = await memoryDevice();
    final code = await main.invitation();
    await main.stop();
    await expectLater(
      phone.joinMainServer(code, deadline: _deadline),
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
        deadline: _deadline,
      ),
      throwsA(
        isA<DeviceJoinFailure>().having((e) => e.status, 'status', 401),
      ),
    );
  });

  // Found by the review of #27: each of these left the screen on
  // "Joining..." or told the wrong story.
  group('a main server that goes wrong', () {
    test('drops the connection mid-request: a ClientException, nothing '
        'kept', () async {
      final broken = await BrokenMainServer.start(Breakage.drop);
      addTearDown(broken.stop);
      final phone = await memoryDevice();
      await expectLater(
        phone.joinMainServer(broken.invitation(), deadline: _deadline),
        throwsA(isA<http.ClientException>()),
      );
      expect(await phone.mainServer(), isNull);
    });

    test('answers with another status: DeviceJoinFailure with it', () async {
      final broken = await BrokenMainServer.start(Breakage.status);
      addTearDown(broken.stop);
      await expectLater(
        (await memoryDevice()).joinMainServer(
          broken.invitation(),
          deadline: _deadline,
        ),
        throwsA(
          isA<DeviceJoinFailure>().having((e) => e.status, 'status', 503),
        ),
      );
    });

    test('plain http where the code says https: a HandshakeException that '
        'is not a certificate refusal', () async {
      final broken = await BrokenMainServer.start(Breakage.plainHttp);
      addTearDown(broken.stop);
      await expectLater(
        (await memoryDevice()).joinMainServer(
          broken.invitation(),
          deadline: _deadline,
        ),
        throwsA(
          isA<HandshakeException>().having(
            (e) => '$e',
            'text',
            isNot(contains('CERTIFICATE_VERIFY_FAILED')),
          ),
        ),
      );
    });

    test('a wrong certificate is CERTIFICATE_VERIFY_FAILED', () async {
      await expectLater(
        (await memoryDevice()).joinMainServer(
          await main.invitation(pin: List.filled(32, 'ab').join(':')),
          deadline: _deadline,
        ),
        throwsA(
          isA<HandshakeException>().having(
            (e) => '$e',
            'text',
            contains('CERTIFICATE_VERIFY_FAILED'),
          ),
        ),
      );
    });

    test('answers after the deadline: called off at the deadline, and the '
        'phone does not keep the main server that registered it', () async {
      final road = await SlowRoad.start(main, const Duration(seconds: 3));
      addTearDown(road.stop);
      final made = await main.invitation();
      final phone = await memoryDevice();
      final clock = Stopwatch()..start();
      await expectLater(
        phone.joinMainServer(
          DeviceInvitation(
            mainServer: road.base,
            code: made.code,
            certificate: made.certificate,
          ),
          deadline: const Duration(seconds: 1),
        ),
        throwsA(isA<http.RequestAbortedException>()),
      );
      expect(clock.elapsed, lessThan(const Duration(seconds: 2)));
      // Past the late answer: still nothing kept.
      await Future<void>.delayed(const Duration(seconds: 4));
      expect(await phone.mainServer(), isNull);
      // The main server did act on it: the code is spent. This is the case
      // a timeout that only stopped waiting got wrong.
      await expectLater(
        (await memoryDevice()).joinMainServer(made, deadline: _deadline),
        throwsA(
          isA<DeviceJoinFailure>().having((e) => e.status, 'status', 401),
        ),
      );
    });

    test('a refusal whose error is not a string: refused with its status, '
        'nothing kept', () async {
      final broken = await BrokenMainServer.start(Breakage.oddAnswer);
      addTearDown(broken.stop);
      final phone = await memoryDevice();
      await expectLater(
        phone.joinMainServer(broken.invitation(), deadline: _deadline),
        throwsA(
          isA<DeviceJoinFailure>().having((e) => e.status, 'status', 503),
        ),
      );
      expect(await phone.mainServer(), isNull);
    });
  });
}
