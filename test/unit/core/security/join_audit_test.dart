// Joining the main server through the session: only someone who can add
// people on this phone may (SCREEN-JOIN section 2); every try is logged as
// Security Alert, Network Configuration (SignInAudit.joinedMainServer); no
// one else on the phone is told of it, because no notice for it was
// designed. Against a real fhirant main server in this process.
import 'dart:async';
import 'dart:io';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:fhirant_server/fhirant_server.dart' show DeviceInvitation;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/security/sign_in_audit.dart';

import '../../../helpers/helpers.dart';

SessionController _ctl(ProviderContainer c) => c.read(sessionProvider.notifier);

SessionUnlocked _unlocked(ProviderContainer c) =>
    c.read(sessionProvider) as SessionUnlocked;

Future<ProviderContainer> _withFirstAccount(SessionRig rig) async {
  final c = rig.container();
  await _ctl(c).start();
  await _ctl(c)
      .createFirstAccount(work: clinicianWork, name: 'Achieng', pin: goodPin);
  await _ctl(c).recoveryCodeRecorded();
  return c;
}

Future<List<AuditEvent>> _joins(ProviderContainer c) async =>
    (await _unlocked(c).deviceStore.search(resourceType: 'AuditEvent'))
        .cast<AuditEvent>()
        .where(SignInAudit.isJoin)
        .toList();

/// Each join request's deadline, as the app's (joinDeadlineProvider).
const _deadline = Duration(seconds: 30);
void main() {
  late MainServerRig main;

  setUp(() async => main = await MainServerRig.start());
  tearDown(() => main.stop());

  test('someone who cannot add people cannot join the phone, and nothing is '
      'sent or kept', () async {
    final rig = await SessionRig.create();
    final c = await _withFirstAccount(rig);
    final okello = await _ctl(c).addAccount(
      confirmPin: goodPin,
      work: clinicianWork,
      name: 'Okello',
      pin: otherPin,
    );
    expect(okello.addsPeople, isFalse);
    await _ctl(c).lock();
    await _ctl(c).unlock(accountId: okello.id, pin: otherPin);
    await _ctl(c).changeOwnPin(confirmPin: otherPin, '630174');
    final code = await main.invitation();
    await expectLater(
      _ctl(c).joinMainServer(confirmPin: '630174', code),
      throwsStateError,
    );
    expect(await _ctl(c).mainServer(), isNull);
    // The code was not spent: it still joins a phone.
    await (await memoryDevice()).joinMainServer(code, deadline: _deadline);
  });

  test('a join is logged, with who, the main server and the outcome; the '
      'others on the phone are not told', () async {
    final rig = await SessionRig.create();
    final c = await _withFirstAccount(rig);
    final okello = await _ctl(c).addAccount(
      confirmPin: goodPin,
      work: clinicianWork,
      name: 'Okello',
      pin: otherPin,
    );
    await _ctl(c).joinMainServer(confirmPin: goodPin, await main.invitation());
    expect(await _ctl(c).mainServer(), main.base);
    final joins = await _joins(c);
    expect(joins, hasLength(1));
    final e = joins.single;
    expect(e.type.code?.valueString, '110113');
    expect(
      e.subtype!.map((s) => s.code?.valueString),
      [SignInAudit.joinSubtype],
    );
    expect(e.outcome?.valueString, '0');
    expect(e.outcomeDesc, isNull);
    expect(e.entity!.single.name!.valueString, main.base);
    expect(e.agent.single.name!.valueString, 'Achieng');

    await _ctl(c).lock();
    await _ctl(c).unlock(accountId: okello.id, pin: otherPin);
    expect(
      _unlocked(c).notices.where(SignInAudit.isJoin),
      isEmpty,
    );
  });

  test('a refused join is logged as a failure, with why', () async {
    final rig = await SessionRig.create();
    final c = await _withFirstAccount(rig);
    final code = await main.invitation(pin: List.filled(32, 'ab').join(':'));
    await expectLater(
      _ctl(c).joinMainServer(confirmPin: goodPin, code),
      throwsA(anything),
    );
    final e = (await _joins(c)).single;
    expect(e.outcome?.valueString, '4');
    expect(e.outcomeDesc?.valueString, contains('Handshake'));
    expect(await _ctl(c).mainServer(), isNull);
  });

  test('an answer that comes after the deadline: logged as a failure, and '
      'the phone keeps no main server, then or later', () async {
    final rig = await SessionRig.create()
      ..joinDeadline = const Duration(seconds: 1);
    final c = await _withFirstAccount(rig);
    final road = await SlowRoad.start(main, const Duration(seconds: 3));
    addTearDown(road.stop);
    final made = await main.invitation();
    await expectLater(
      _ctl(c).joinMainServer(
        confirmPin: goodPin,
        DeviceInvitation(
          mainServer: road.base,
          code: made.code,
          certificate: made.certificate,
        ),
      ),
      throwsA(anything),
    );
    await Future<void>.delayed(const Duration(seconds: 4));
    expect(await _ctl(c).mainServer(), isNull);
    expect((await _joins(c)).single.outcome?.valueString, '4');
    // The main server registered it: the code is spent.
    await expectLater(
      (await memoryDevice()).joinMainServer(made, deadline: _deadline),
      throwsA(anything),
    );
  });

  // Review of #27: the app sent to the background mid-join closed the
  // store under it; the main server had taken the phone, which kept
  // nothing and logged nothing.
  test('a lock while the join waits for its answer: the phone still keeps '
      'the main server and logs the join', () async {
    final rig = await SessionRig.create();
    final c = await _withFirstAccount(rig);
    final achieng = _unlocked(c).account;
    final road = await SlowRoad.start(main, const Duration(seconds: 2));
    addTearDown(road.stop);
    final made = await main.invitation();
    final join = _ctl(c).joinMainServer(
      confirmPin: goodPin,
      DeviceInvitation(
        mainServer: road.base,
        code: made.code,
        certificate: made.certificate,
      ),
    );
    await road.held;
    await _ctl(c).lockInBackground();
    expect(c.read(sessionProvider), isA<SessionLocked>());
    await join;
    await _ctl(c).cameToForeground();
    await _ctl(c).unlock(accountId: achieng.id, pin: goodPin);
    expect(await _ctl(c).mainServer(), road.base);
    final e = (await _joins(c)).single;
    expect(e.outcome?.valueString, '0');
  });

  // Review of #27, second round: a lock that waited on the join kept the
  // lock under way, so after an unlock a later lock did nothing and the
  // phone stayed open in the background.
  test('a lock while a join waits, an unlock, and another lock: the phone '
      'locks again', () async {
    final rig = await SessionRig.create();
    final c = await _withFirstAccount(rig);
    final achieng = _unlocked(c).account;
    final road = await SlowRoad.start(main, const Duration(seconds: 4));
    addTearDown(road.stop);
    final made = await main.invitation();
    final join = _ctl(c).joinMainServer(
      confirmPin: goodPin,
      DeviceInvitation(
        mainServer: road.base,
        code: made.code,
        certificate: made.certificate,
      ),
    );
    final joinEnded = _endedFlag(join);
    await road.held;
    final firstLock = _ctl(c).lockInBackground();
    await eventually(() => c.read(sessionProvider) is SessionLocked);
    // Locked while the main server still holds the join's answer.
    expect(joinEnded(), isFalse, reason: 'the lock waited for the join');
    await _ctl(c).cameToForeground();
    await _ctl(c).unlock(accountId: achieng.id, pin: goodPin);
    expect(c.read(sessionProvider), isA<SessionUnlocked>());
    await _ctl(c).lockInBackground();
    expect(c.read(sessionProvider), isA<SessionLocked>());
    await join;
    await firstLock;
    expect(c.read(sessionProvider), isA<SessionLocked>());
    await _ctl(c).cameToForeground();
    await _ctl(c).unlock(accountId: achieng.id, pin: goodPin);
    expect(await _ctl(c).mainServer(), road.base);
  });

  test('a join that fails while a lock waits for it: logged as a failure, '
      'and the phone opens again', () async {
    final rig = await SessionRig.create()
      ..joinDeadline = const Duration(seconds: 1);
    final c = await _withFirstAccount(rig);
    final achieng = _unlocked(c).account;
    final road = await SlowRoad.start(main, const Duration(seconds: 3));
    addTearDown(road.stop);
    final made = await main.invitation();
    final join = _ctl(c).joinMainServer(
      confirmPin: goodPin,
      DeviceInvitation(
        mainServer: road.base,
        code: made.code,
        certificate: made.certificate,
      ),
    );
    // The lock returns once the join has failed and the store is closed.
    final failed = expectLater(join, throwsA(anything));
    await road.held;
    await _ctl(c).lockInBackground();
    await failed;
    await _ctl(c).cameToForeground();
    await _ctl(c).unlock(accountId: achieng.id, pin: goodPin);
    expect(await _ctl(c).mainServer(), isNull);
    expect((await _joins(c)).single.outcome?.valueString, '4');
  });

  test(
    'a second join while one runs is refused; the first still joins',
    () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final road = await SlowRoad.start(main, const Duration(seconds: 2));
      addTearDown(road.stop);
      final made = await main.invitation();
      final first = _ctl(c).joinMainServer(
        confirmPin: goodPin,
        DeviceInvitation(
          mainServer: road.base,
          code: made.code,
          certificate: made.certificate,
        ),
      );
      await expectLater(
        _ctl(c).joinMainServer(confirmPin: goodPin, await main.invitation()),
        throwsStateError,
      );
      await first;
      expect(await _ctl(c).mainServer(), road.base);
      expect((await _joins(c)).single.outcome?.valueString, '0');
    },
  );

  // Review of #27, third round: the Logout and the open-session mark
  // waited for the join, up to its deadline; an app stopped in the
  // background meanwhile had its end logged only at the next sign-in.
  test('a lock while a join waits: the Logout is written and the '
      'open-session mark cleared at once; the join is logged after', () async {
    final rig = await SessionRig.create();
    final c = await _withFirstAccount(rig);
    final achieng = _unlocked(c).account;
    final road = await SlowRoad.start(main, const Duration(seconds: 3));
    addTearDown(road.stop);
    final made = await main.invitation();
    final join = _ctl(c).joinMainServer(
      confirmPin: goodPin,
      DeviceInvitation(
        mainServer: road.base,
        code: made.code,
        certificate: made.certificate,
      ),
    );
    final joinEnded = _endedFlag(join);
    await road.held;
    final lock = _ctl(c).lockInBackground();
    await eventually(() async => await rig.registry.readOpenSession() == null);
    // Cleared while the main server still holds the join's answer.
    expect(joinEnded(), isFalse, reason: 'the mark waited for the join');
    await join;
    await lock;
    await _ctl(c).cameToForeground();
    await _ctl(c).unlock(accountId: achieng.id, pin: goodPin);
    final store = _unlocked(c).deviceStore;
    final logouts = (await store.search(resourceType: 'AuditEvent'))
        .cast<AuditEvent>()
        .where(
          (e) =>
              e.subtype?.any((s) => s.code?.valueString == '110123') ?? false,
        )
        .toList();
    expect(logouts, hasLength(1));
    final joined = (await _joins(c)).single;
    expect(joined.outcome?.valueString, '0');
    expect(
      logouts.single.recorded.valueDateTime!.isAfter(
        joined.recorded.valueDateTime!,
      ),
      isFalse,
    );
  });

  // Review of #27: an unlock must not open the store while the last
  // session, waiting for its join, still has it open.
  test('an unlock while the last store waits for a join: never two stores '
      'open at once', () async {
    final rig = await SessionRig.create();
    final c = await _withFirstAccount(rig);
    final achieng = _unlocked(c).account;
    final road = await SlowRoad.start(main, const Duration(seconds: 3));
    addTearDown(road.stop);
    final made = await main.invitation();
    final join = _ctl(c).joinMainServer(
      confirmPin: goodPin,
      DeviceInvitation(
        mainServer: road.base,
        code: made.code,
        certificate: made.certificate,
      ),
    );
    final joinEnded = _endedFlag(join);
    await road.held;
    final before = DeviceStore.openNow;
    DeviceStore.mostOpenAtOnce = before;
    final lock = _ctl(c).lockInBackground();
    await eventually(() => c.read(sessionProvider) is SessionLocked);
    // Locked while the main server still holds the join's answer.
    expect(joinEnded(), isFalse, reason: 'the lock waited for the join');
    await _ctl(c).cameToForeground();
    await _ctl(c).unlock(accountId: achieng.id, pin: goodPin);
    expect(c.read(sessionProvider), isA<SessionUnlocked>());
    await join;
    await lock;
    expect(DeviceStore.mostOpenAtOnce, before);
    expect(await _ctl(c).mainServer(), road.base);
  });

  // Review of #27: a close that failed was thrown again by every later
  // lock made while locked, and by a lock that joined it.
  test('a close that fails is reported by its own lock only', () async {
    final rig = await SessionRig.create();
    final c = await _withFirstAccount(rig);
    _accountWritesFail(rig);
    final first = _ctl(c).lockInBackground();
    final joined = _ctl(c).lockInBackground();
    await expectLater(first, throwsA(anything));
    await joined;
    expect(c.read(sessionProvider), isA<SessionLocked>());
    await _ctl(c).lockInBackground();
    await _ctl(c).lock();
  });

  // Review of #27, third round: a Logout that failed skipped the wait for
  // the join, and the store closed under it.
  test('a lock whose Logout fails still waits for the join', () async {
    final rig = await SessionRig.create();
    final c = await _withFirstAccount(rig);
    final achieng = _unlocked(c).account;
    final road = await SlowRoad.start(main, const Duration(seconds: 3));
    addTearDown(road.stop);
    final made = await main.invitation();
    final join = _ctl(c).joinMainServer(
      confirmPin: goodPin,
      DeviceInvitation(
        mainServer: road.base,
        code: made.code,
        certificate: made.certificate,
      ),
    );
    await road.held;
    final undo = _accountWritesFail(rig);
    final lock = expectLater(_ctl(c).lockInBackground(), throwsA(anything));
    await join;
    await lock;
    undo();
    await _ctl(c).cameToForeground();
    await _ctl(c).unlock(accountId: achieng.id, pin: goodPin);
    expect(await _ctl(c).mainServer(), road.base);
    expect((await _joins(c)).single.outcome?.valueString, '0');
  });

  // Review of #27, third round: an account list that could not be read
  // left the session unlocked, its key zeroed and nothing logged.
  test('a lock locks even when the account list cannot be read', () async {
    final rig = await SessionRig.create();
    final c = await _withFirstAccount(rig);
    rig.accountsFile.writeAsStringSync('not an account list');
    final before = DeviceStore.openNow;
    // Hidden and paused together: the read's failure is reported once, by
    // the first, and only after the store has closed.
    final first = _ctl(c).lockInBackground();
    final joined = _ctl(c).lockInBackground();
    await expectLater(first, throwsFormatException);
    expect(DeviceStore.openNow, before - 1);
    await joined;
    expect(c.read(sessionProvider), isA<SessionLocked>());
  });

  // Review of #27, fourth round: in the test above the close fails too
  // (the Logout needs the phone's id, kept in that list), so it would pass
  // if the read's failure were never reported. A recovery session writes
  // no Logout: its close goes well and the read's failure is all there is.
  test('a recovery session locks and reports an account list that cannot '
      'be read', () async {
    final rig = await SessionRig.create();
    final c = rig.container();
    await _ctl(c).start();
    await _ctl(
      c,
    ).createFirstAccount(work: clinicianWork, name: 'Achieng', pin: goodPin);
    final code = _unlocked(c).recoveryCode!;
    await _ctl(c).recoveryCodeRecorded();
    await _ctl(c).lock();
    await _ctl(c).recover(code);
    expect(c.read(sessionProvider), isA<SessionRecovering>());
    rig.accountsFile.writeAsStringSync('not an account list');
    final before = DeviceStore.openNow;
    await expectLater(_ctl(c).lock(), throwsFormatException);
    expect(DeviceStore.openNow, before - 1);
    expect(c.read(sessionProvider), isA<SessionLocked>());
  });

  for (final how in ['fingerprint', 'recovery code']) {
    test('a $how sign-in while the last store waits for a join: never two '
        'stores open at once', () async {
      final rig = await SessionRig.create();
      final c = rig.container();
      await _ctl(c).start();
      await _ctl(
        c,
      ).createFirstAccount(work: clinicianWork, name: 'Achieng', pin: goodPin);
      final code = _unlocked(c).recoveryCode!;
      await _ctl(c).recoveryCodeRecorded();
      final achieng = _unlocked(c).account;
      if (how == 'fingerprint') {
        await _ctl(c).enableBiometric(confirmPin: goodPin);
      }
      final road = await SlowRoad.start(main, const Duration(seconds: 3));
      addTearDown(road.stop);
      final made = await main.invitation();
      final join = _ctl(c).joinMainServer(
        confirmPin: goodPin,
        DeviceInvitation(
          mainServer: road.base,
          code: made.code,
          certificate: made.certificate,
        ),
      );
      final joinEnded = _endedFlag(join);
      await road.held;
      final before = DeviceStore.openNow;
      DeviceStore.mostOpenAtOnce = before;
      final lock = _ctl(c).lockInBackground();
      await eventually(() => c.read(sessionProvider) is SessionLocked);
      // Locked while the main server still holds the join's answer.
      expect(joinEnded(), isFalse, reason: 'the lock waited for the join');
      await _ctl(c).cameToForeground();
      if (how == 'fingerprint') {
        await _ctl(c).unlockWithBiometric(accountId: achieng.id);
        expect(c.read(sessionProvider), isA<SessionUnlocked>());
      } else {
        await _ctl(c).recover(code);
        expect(c.read(sessionProvider), isA<SessionRecovering>());
      }
      await join;
      await lock;
      expect(DeviceStore.mostOpenAtOnce, before);
    });
  }
}

/// Makes every write of the account file fail (its temporary file's path
/// taken by a folder), reads still working; returns the undoing.
void Function() _accountWritesFail(SessionRig rig) {
  final blocker = Directory('${rig.accountsFile.path}.tmp')..createSync();
  return blocker.deleteSync;
}

/// Reads, at any moment, whether [join] has ended (either way).
bool Function() _endedFlag(Future<void> join) {
  var ended = false;
  unawaited(
    join
        .then<void>((_) {}, onError: (Object _) {})
        .whenComplete(() => ended = true),
  );
  return () => ended;
}
