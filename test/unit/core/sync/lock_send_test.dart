// Lock with the signed-in person's changes not yet at the main server
// (Grey 2026-12-18): Lock asks first, and "Send, then lock" sends them and
// then locks; "Lock now" locks at once, leaving them on the phone for the
// person's next sign-in; a send that fails leaves the session open with
// why; the idle limit still locks during a send. Against a real fhirant
// main server in this process.

import 'package:fhir_r4/fhir_r4.dart';
import 'package:fhirant_server/fhirant_server.dart' show DeviceInvitation;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/security/session.dart';

import '../../../helpers/helpers.dart';

SessionController _ctl(ProviderContainer c) => c.read(sessionProvider.notifier);

SessionUnlocked _in(ProviderContainer c) =>
    c.read(sessionProvider) as SessionUnlocked;

Patient _patient(String id) => Patient(
  id: FhirString(id),
  name: [HumanName(family: FhirString('Akello'))],
);

/// A phone with Achieng signed in, joined to [main]; she is not approved
/// there yet, so what she saves waits on the phone.
Future<(ProviderContainer, SessionRig)> _phone(MainServerRig main) async {
  final rig = await SessionRig.create();
  final c = rig.container();
  await _ctl(c).start();
  await _ctl(c).createFirstAccount(
    work: clinicianWork,
    name: 'Achieng',
    pin: goodPin,
  );
  await _ctl(c).recoveryCodeRecorded();
  await _ctl(c).joinMainServer(confirmPin: goodPin, await main.invitation());
  await _ctl(c).syncIdle();
  return (c, rig);
}

Future<Resource?> _above(MainServerRig main, String id) =>
    main.db.getResource(R4ResourceType.Patient, id);

void main() {
  late MainServerRig main;

  setUp(() async => main = await MainServerRig.start());
  tearDown(() => main.stop());

  test('with nothing of hers waiting, Lock has nothing to ask', () async {
    final (c, _) = await _phone(main);
    await main.approve(_in(c).account.personId);
    await _in(c).store.create(_patient('p1'));
    await _ctl(c).syncIdle();
    expect(await _above(main, 'p1'), isNotNull);
    expect(await _ctl(c).changesToSendBeforeLock(), 0);
  });

  test('"Send, then lock" sends her changes, then locks', () async {
    final (c, _) = await _phone(main);
    final achieng = _in(c).account;
    await _in(c).store.create(_patient('p1'));
    await _in(c).store.create(_patient('p2'));
    await _ctl(c).syncIdle();
    // Her own Practitioner record waits too, saved when she was added.
    final waiting = await _ctl(c).changesToSendBeforeLock();
    expect(waiting, greaterThanOrEqualTo(2));
    expect(await _ctl(c).reachBeforeLock(), SendReach.connected);

    await main.approve(achieng.personId);
    expect(await _ctl(c).sendThenLock(), isNull);
    expect(c.read(sessionProvider), isA<SessionLocked>());
    expect(DeviceStore.openNow, 0);
    expect(await main.savers('Patient/p1'), {'1': achieng.personId});
    expect(await main.savers('Patient/p2'), {'1': achieng.personId});
  });

  test('"Lock now" locks at once; her changes wait for her next sign-in, '
      'and go then', () async {
    final (c, _) = await _phone(main);
    final achieng = _in(c).account;
    await _in(c).store.create(_patient('p1'));
    await _ctl(c).syncIdle();
    expect(await _ctl(c).changesToSendBeforeLock(), greaterThan(0));
    await _ctl(c).lock();
    expect(await _above(main, 'p1'), isNull);

    await main.approve(achieng.personId);
    await _ctl(c).unlock(accountId: achieng.id, pin: goodPin);
    await _ctl(c).syncIdle();
    expect(await main.savers('Patient/p1'), {'1': achieng.personId});
    expect(await _ctl(c).changesToSendBeforeLock(), 0);
  });

  test('a send that fails leaves her signed in, with how many are left and '
      'why', () async {
    final (c, _) = await _phone(main);
    await _in(c).store.create(_patient('p1'));
    await _ctl(c).syncIdle();
    final before = await _ctl(c).changesToSendBeforeLock();
    // Still not approved at the main server.
    final result = await _ctl(c).sendThenLock();
    expect(result, isNotNull);
    expect(result!.left, before);
    expect(result.status.problem, isNotNull);
    expect(c.read(sessionProvider), isA<SessionUnlocked>());
  });

  test('a main server that cannot be reached: noted; Lock offers the send '
      'unless the phone has no network', () async {
    final (c, rig) = await _phone(main);
    await main.approve(_in(c).account.personId);
    // A save after the approval sends all she had.
    await _in(c).store.create(_patient('p0'));
    await _ctl(c).syncIdle();
    expect(await _ctl(c).changesToSendBeforeLock(), 0);
    await main.stop();
    await _in(c).store.create(_patient('p1'));
    await _ctl(c).syncIdle();
    expect(await _ctl(c).changesToSendBeforeLock(), 1);
    expect(_ctl(c).syncStatus!.value.unreached, isTrue);
    // Offered all the same while the phone has a network: the last
    // sync's answer may be stale, and a send still not answered says so.
    expect(await _ctl(c).reachBeforeLock(), SendReach.connected);
    rig.networkUp = false;
    expect(await _ctl(c).reachBeforeLock(), SendReach.noNetwork);
    main = await MainServerRig.start();
  });

  test(
    'a person not yet approved is told by code, not as "not answering"',
    () async {
      final (c, _) = await _phone(main);
      await _in(c).store.create(_patient('p1'));
      await _ctl(c).syncIdle();
      expect(_ctl(c).syncStatus!.value.problem, isNotNull);
      expect(_ctl(c).syncStatus!.value.unreached, isFalse);
      expect(_ctl(c).syncStatus!.value.awaitingApproval, isTrue);
    },
  );

  test('a change the main server refused is not asked about: another try '
      'gets nothing; it stays on the Sync page', () async {
    final (c, _) = await _phone(main);
    // Read-only there: the main server will not take her saves.
    await main.approve(_in(c).account.personId, role: 'readonly');
    await _in(c).store.create(_patient('p1'));
    await _ctl(c).syncIdle();
    final status = _ctl(c).syncStatus!.value;
    expect([for (final r in status.refused) r.key], contains('Patient/p1'));
    expect(status.toSend.map((w) => w.key), contains('Patient/p1'));
    expect(await _ctl(c).changesToSendBeforeLock(), 0);
  });

  test('"Send, then lock" when the main server refuses them: not locked, '
      'and said so', () async {
    final (c, _) = await _phone(main);
    // Saved before she is approved there, so still waiting, not refused.
    await _in(c).store.create(_patient('p1'));
    await _ctl(c).syncIdle();
    await main.approve(_in(c).account.personId, role: 'readonly');
    final waiting = await _ctl(c).changesToSendBeforeLock();
    expect(waiting, greaterThan(0));
    final result = await _ctl(c).sendThenLock();
    expect(result, isNotNull);
    expect(result!.refused, isTrue);
    expect(result.left, greaterThan(0));
    expect(c.read(sessionProvider), isA<SessionUnlocked>());
    expect(await _above(main, 'p1'), isNull);
    // Refused, it no longer counts as waiting to go.
    expect(await _ctl(c).changesToSendBeforeLock(), 0);
  });

  test('the idle limit locks during a send, stopping it', () async {
    // The send is held on the way: only the limit can end it.
    final rig = await SessionRig.create();
    final c = rig.container();
    await _ctl(c).start();
    await _ctl(c).createFirstAccount(
      work: clinicianWork,
      name: 'Achieng',
      pin: goodPin,
    );
    await _ctl(c).recoveryCodeRecorded();
    final achieng = _in(c).account;
    var holding = false;
    final road = await SlowRoad.start(
      main,
      const Duration(seconds: 30),
      holding: () => holding,
    );
    addTearDown(road.stop);
    main.server.baseUrl = road.base;
    final code = await main.invitation();
    await _ctl(c).joinMainServer(
      confirmPin: goodPin,
      DeviceInvitation(
        mainServer: road.base,
        code: code.code,
        certificate: code.certificate,
      ),
    );
    await _ctl(c).syncIdle();
    await main.approve(achieng.personId);
    await _in(c).store.create(_patient('p1'));
    await _ctl(c).syncIdle();
    expect(await _above(main, 'p1'), isNotNull);

    holding = true;
    final held = road.nextHold();
    await _in(c).store.create(_patient('p2'));
    await held;
    // p2's answer is held on the way back, so the phone never learns it
    // went: still waiting, and the send runs until something ends it.
    final send = _ctl(c).sendThenLock();
    await pumpEventQueue();
    expect(c.read(sessionProvider), isA<SessionUnlocked>());
    rig.clock.advance(SessionController.idleLimit);
    await _ctl(c).checkLimits();
    expect(c.read(sessionProvider), isA<SessionLocked>());
    // The send ends with the lock, well before the held answer's 30 s.
    expect(await send.timeout(const Duration(seconds: 10)), isNull);
    expect(DeviceStore.openNow, 0);
  });
}
