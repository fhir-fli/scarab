// A lock that comes while a step is still using the store key or the open
// store: the step finishes with the key it started with, and logs what it
// did. The lock used to wipe the key in place at once, so a PIN set in
// that moment was locked under a key of zeros and could not open the
// store; and the step then failed on the locked session, unlogged.

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/security/key_vault.dart';
import 'package:scarab/core/security/recovery_audit.dart';
import 'package:scarab/core/security/roles.dart';
import 'package:scarab/core/security/session.dart';

import '../../../helpers/helpers.dart';

SessionController _ctl(ProviderContainer c) => c.read(sessionProvider.notifier);

SessionUnlocked _unlocked(ProviderContainer c) =>
    c.read(sessionProvider) as SessionUnlocked;

const _thirdPin = '630174';

Future<(ProviderContainer, String)> _withFirstAccount(SessionRig rig) async {
  final c = rig.container();
  await _ctl(c).start();
  await _ctl(
    c,
  ).createFirstAccount(work: clinicianWork, name: 'Achieng', pin: goodPin);
  final code = _unlocked(c).recoveryCode!;
  await _ctl(c).recoveryCodeRecorded();
  return (c, code);
}

/// The kinds of security change logged in the open store.
Future<List<RecoveryNoticeKind>> _logged(ProviderContainer c) async => [
  for (final e in (await _unlocked(
    c,
  ).deviceStore.search(resourceType: 'AuditEvent')).cast<AuditEvent>())
    RecoveryAudit.notice(e).kind,
];

/// Raises [id]'s wrong-PIN count, one change at a time, until [adding]
/// ends; returns how many times. The changes go through the session's own
/// registry, whose turns they share: the rig's makes a new registry each
/// time, with turns of its own.
Future<int> _raiseFailuresUntil(
  ProviderContainer c,
  String id,
  Future<Object?> adding,
) async {
  var done = false;
  final finished = adding.whenComplete(() => done = true);
  var raised = 0;
  while (!done) {
    await c
        .read(accountRegistryProvider)
        .update(id, (a) => a.copyWith(failures: a.failures + 1));
    raised++;
  }
  await finished;
  return raised;
}

Future<void> _expectBothKept(SessionRig rig, String id, int raised) async {
  final accounts = await rig.registry.read();
  expect(accounts.map((a) => a.name), contains('Okello'));
  expect(raised, greaterThan(0));
  expect(accounts.firstWhere((a) => a.id == id).failures, raised);
}

void main() {
  test('a PIN chosen as the phone locks opens the store', () async {
    final rig = await SessionRig.create();
    final (c, _) = await _withFirstAccount(rig);
    final achieng = _unlocked(c).account;
    await Future.wait([
      _ctl(c).changeOwnPin(confirmPin: goodPin, otherPin),
      _ctl(c).lock(),
    ]);
    await _ctl(c).unlock(accountId: achieng.id, pin: otherPin);
    expect(c.read(sessionProvider), isA<SessionUnlocked>());
    expect(await _logged(c), contains(RecoveryNoticeKind.ownPin));
  });

  test("a colleague's PIN set as the phone locks opens the store", () async {
    final rig = await SessionRig.create();
    final (c, _) = await _withFirstAccount(rig);
    final achieng = _unlocked(c).account;
    final okello =
        await _ctl(
          c,
        ).addAccount(
          confirmPin: goodPin,
          work: clinicianWork,
          name: 'Okello',
          pin: otherPin,
        );
    await Future.wait([
      _ctl(
        c,
      ).resetPin(confirmPin: goodPin, accountId: okello.id, newPin: _thirdPin),
      _ctl(c).lock(),
    ]);
    await _ctl(c).unlock(accountId: okello.id, pin: _thirdPin);
    expect(c.read(sessionProvider), isA<SessionUnlocked>());
    await _ctl(c).lock();
    await _ctl(c).unlock(accountId: achieng.id, pin: goodPin);
    expect(await _logged(c), contains(RecoveryNoticeKind.pinResetBy));
  });

  test('a person added as the phone locks can sign in, and the addition '
      'is logged', () async {
    final rig = await SessionRig.create();
    final (c, _) = await _withFirstAccount(rig);
    final achieng = _unlocked(c).account;
    // Fingerprint sign-in on: adding a second person turns it off, and
    // logs that too.
    await _ctl(c).enableBiometric(
      confirmPin: goodPin,
    );
    final added =
        _ctl(
          c,
        ).addAccount(
          confirmPin: goodPin,
          work: clinicianWork,
          name: 'Okello',
          pin: otherPin,
        );
    await Future.wait([added, _ctl(c).lock()]);
    await _ctl(c).unlock(accountId: (await added).id, pin: otherPin);
    expect(c.read(sessionProvider), isA<SessionUnlocked>());
    await _ctl(c).lock();
    await _ctl(c).unlock(accountId: achieng.id, pin: goodPin);
    final logged = await _logged(c);
    expect(logged, contains(RecoveryNoticeKind.addedBy));
    expect(
      logged.where((k) => k == RecoveryNoticeKind.ownSetting),
      hasLength(2),
    );
    expect(_unlocked(c).account.biometric, isFalse);
  });

  test('a recovery code made as the Lock button is pressed is lost, not '
      'thrown: the people screen shows it not written down', () async {
    final rig = await SessionRig.create();
    final (c, oldCode) = await _withFirstAccount(rig);
    await Future.wait([
      _ctl(c).replaceRecoveryCode(
        confirmPin: goodPin,
      ),
      _ctl(c).lock(),
    ]);
    expect(c.read(sessionProvider), isA<SessionLocked>());
    expect((await rig.registry.readRecovery())!.recorded, isFalse);
    await _ctl(c).recover(oldCode);
    expect(c.read(sessionProvider), isNot(isA<SessionRecovering>()));
  });

  test(
    'fingerprint sign-in turned on as the phone locks opens the store',
    () async {
      final rig = await SessionRig.create();
      final (c, _) = await _withFirstAccount(rig);
      final achieng = _unlocked(c).account;
      await Future.wait([
        _ctl(c).enableBiometric(
          confirmPin: goodPin,
        ),
        _ctl(c).lock(),
      ]);
      await _ctl(c).unlockWithBiometric(accountId: achieng.id);
      expect(c.read(sessionProvider), isA<SessionUnlocked>());
      expect(await _logged(c), contains(RecoveryNoticeKind.ownSetting));
    },
  );

  test('roles changed as the phone locks are kept and logged', () async {
    final rig = await SessionRig.create();
    final (c, _) = await _withFirstAccount(rig);
    final achieng = _unlocked(c).account;
    final okello =
        await _ctl(
          c,
        ).addAccount(
          confirmPin: goodPin,
          work: clinicianWork,
          name: 'Okello',
          pin: otherPin,
        );
    await Future.wait([
      _ctl(c).setRoles(
        okello.id,
        roles: {ScarabRole.clinician, ScarabRole.registration},
        addsPeople: false,
        confirmPin: goodPin,
      ),
      _ctl(c).lock(),
    ]);
    await _ctl(c).unlock(accountId: achieng.id, pin: goodPin);
    final now = (await rig.registry.read()).firstWhere(
      (a) => a.id == okello.id,
    );
    expect(now.roles, {ScarabRole.clinician, ScarabRole.registration});
    expect(await _logged(c), contains(RecoveryNoticeKind.workChangedBy));
  });

  test('fingerprint sign-in turned off as the phone locks is off and '
      'logged', () async {
    final rig = await SessionRig.create();
    final (c, _) = await _withFirstAccount(rig);
    final achieng = _unlocked(c).account;
    await _ctl(c).enableBiometric(
      confirmPin: goodPin,
    );
    await Future.wait([_ctl(c).disableBiometric(), _ctl(c).lock()]);
    await _ctl(c).unlock(accountId: achieng.id, pin: goodPin);
    expect(_unlocked(c).account.biometric, isFalse);
    expect(
      (await _logged(c)).where((k) => k == RecoveryNoticeKind.ownSetting),
      hasLength(2),
    );
  });

  test('an occupation changed as the phone locks is kept and logged', () async {
    final rig = await SessionRig.create();
    final (c, _) = await _withFirstAccount(rig);
    final achieng = _unlocked(c).account;
    final okello =
        await _ctl(
          c,
        ).addAccount(
          confirmPin: goodPin,
          work: clinicianWork,
          name: 'Okello',
          pin: otherPin,
        );
    const nurse = Occupation.isco('2221', 'Nursing Professionals');
    await Future.wait([
      _ctl(c).setOccupation(okello.id, nurse),
      _ctl(c).lock(),
    ]);
    await _ctl(c).unlock(accountId: achieng.id, pin: goodPin);
    final now = (await rig.registry.read()).firstWhere(
      (a) => a.id == okello.id,
    );
    expect(now.occupation.sameAs(nurse), isTrue);
    expect(await _logged(c), contains(RecoveryNoticeKind.workChangedBy));
  });

  test('notices read as the phone locks are not shown again', () async {
    final rig = await SessionRig.create();
    final (c, _) = await _withFirstAccount(rig);
    final okello =
        await _ctl(
          c,
        ).addAccount(
          confirmPin: goodPin,
          work: clinicianWork,
          name: 'Okello',
          pin: otherPin,
        );
    await _ctl(c)
        .resetPin(confirmPin: goodPin, accountId: okello.id, newPin: _thirdPin);
    await _ctl(c).lock();
    await _ctl(c).unlock(accountId: okello.id, pin: _thirdPin);
    expect(_unlocked(c).notices, isNotEmpty);
    await Future.wait([_ctl(c).acknowledgeNotices(), _ctl(c).lock()]);
    await _ctl(c).unlock(accountId: okello.id, pin: _thirdPin);
    expect(_unlocked(c).notices, isEmpty);
  });

  // Review of #29: the check that someone can still add people read the
  // list in one turn and wrote in another, so two changes at once could
  // each see the other still able to.
  test('two people losing the ability to add people at once: one is '
      'refused', () async {
    final rig = await SessionRig.create();
    final (c, _) = await _withFirstAccount(rig);
    final achieng = _unlocked(c).account;
    final okello = await _ctl(c).addAccount(
      confirmPin: goodPin,
      work: const Work(
        roles: {ScarabRole.clinician},
        occupation: Occupation.isco('2211', 'Generalist Medical Practitioners'),
        addsPeople: true,
      ),
      name: 'Okello',
      pin: otherPin,
    );
    final outcomes = await Future.wait([
      for (final id in [achieng.id, okello.id])
        _ctl(c)
            .setRoles(id, roles: {ScarabRole.clinician}, addsPeople: false)
            .then<Object?>((_) => null, onError: (Object e) => e),
    ]);
    expect(outcomes.whereType<LastWhoAddsPeople>(), hasLength(1));
    expect(
      (await rig.registry.read()).where((a) => a.addsPeople),
      hasLength(1),
    );
  });

  group('in a recovery session', () {
    test('a PIN set as the phone locks opens the store', () async {
      final rig = await SessionRig.create();
      final (c, code) = await _withFirstAccount(rig);
      final achieng = _unlocked(c).account;
      await _ctl(c).lock();
      await _ctl(c).recover(code);
      await _ctl(c).recoveryCodeRecorded();
      await Future.wait([
        _ctl(c).recoverySetPin(accountId: achieng.id, newPin: otherPin),
        _ctl(c).lock(),
      ]);
      await _ctl(c).unlock(accountId: achieng.id, pin: otherPin);
      expect(c.read(sessionProvider), isA<SessionUnlocked>());
    });

    test('a person added as the phone locks can sign in', () async {
      final rig = await SessionRig.create();
      final (c, code) = await _withFirstAccount(rig);
      await _ctl(c).enableBiometric(
        confirmPin: goodPin,
      );
      await _ctl(c).lock();
      await _ctl(c).recover(code);
      await _ctl(c).recoveryCodeRecorded();
      await Future.wait([
        _ctl(c).recoveryAddAccount(
          name: 'Okello',
          pin: otherPin,
          work: clinicianWork,
        ),
        _ctl(c).lock(),
      ]);
      final accounts = await rig.registry.read();
      final okello = accounts.firstWhere((a) => a.name == 'Okello');
      // Fingerprint sign-in went off with a second person on the phone.
      expect(accounts.where((a) => a.biometric), isEmpty);
      await _ctl(c).unlock(accountId: okello.id, pin: otherPin);
      expect(c.read(sessionProvider), isA<SessionUnlocked>());
      expect(
        (await _logged(c)).where((k) => k == RecoveryNoticeKind.ownSetting),
        hasLength(2),
      );
    });
  });

  // Each add writes the account file in one turn: read in one turn and
  // written in another, a change made between the two was lost. Here the
  // wrong-PIN count is raised over and over while the person is added;
  // every raise must be kept.
  test('a person added while the account file changes: both kept', () async {
    final rig = await SessionRig.create();
    final (c, _) = await _withFirstAccount(rig);
    // Raised on someone else: the check before adding sets the count of
    // the person adding back to zero, as a right PIN does.
    final wanjiru = await _ctl(c).addAccount(
      confirmPin: goodPin,
      work: clinicianWork,
      name: 'Wanjiru',
      pin: _thirdPin,
    );
    final raised = await _raiseFailuresUntil(
      c,
      wanjiru.id,
      _ctl(c).addAccount(
        confirmPin: goodPin,
        work: clinicianWork,
        name: 'Okello',
        pin: otherPin,
      ),
    );
    await _expectBothKept(rig, wanjiru.id, raised);
  });

  test('a person added in recovery while the account file changes: both '
      'kept', () async {
    final rig = await SessionRig.create();
    final (c, code) = await _withFirstAccount(rig);
    final achieng = _unlocked(c).account;
    await _ctl(c).lock();
    await _ctl(c).recover(code);
    await _ctl(c).recoveryCodeRecorded();
    final raised = await _raiseFailuresUntil(
      c,
      achieng.id,
      _ctl(
        c,
      ).recoveryAddAccount(name: 'Okello', pin: otherPin, work: clinicianWork),
    );
    await _expectBothKept(rig, achieng.id, raised);
  });

  // A step that fails still ends: a lock waiting on it closes the store,
  // and the next sign-in opens it. Were its end skipped, the close would
  // wait forever and every sign-in with it.
  test(
    'a step that fails as the phone locks lets the next sign-in in',
    () async {
      final rig = await SessionRig.create();
      final (c, _) = await _withFirstAccount(rig);
      final achieng = _unlocked(c).account;
      // Past "Verify it's you", the step's one vault write (the recovery
      // record, behind the screen lock) is refused. A write shows no
      // prompt, so it cannot be cancelled; a refusal of any kind reaches
      // Dart as a VaultFailure (platform_key_vault.dart).
      rig.vault.nextPutFailure = const VaultFailure('refused');
      final making = _ctl(c).replaceRecoveryCode(
        confirmPin: goodPin,
      );
      await Future.wait([
        expectLater(making, throwsA(isA<VaultFailure>())),
        _ctl(c).lock().timeout(const Duration(seconds: 10)),
      ]);
      await _ctl(c)
          .unlock(accountId: achieng.id, pin: goodPin)
          .timeout(const Duration(seconds: 10));
      expect(c.read(sessionProvider), isA<SessionUnlocked>());
    },
  );

  group('the idle and overall limits wait for a new recovery code', () {
    test('while it is being made: it is shown, and opens the store', () async {
      final rig = await SessionRig.create();
      final (c, _) = await _withFirstAccount(rig);
      final making = _ctl(c).replaceRecoveryCode(
        confirmPin: goodPin,
      );
      rig.clock.advance(SessionController.idleLimit * 2);
      await Future.wait([making, _ctl(c).checkLimits()]);
      final code = _unlocked(c).recoveryCode;
      expect(code, isNotNull);
      await _ctl(c).lock();
      await _ctl(c).recover(code!);
      expect(c.read(sessionProvider), isA<SessionRecovering>());
    });

    test('while it is on screen; once written down, an overall limit '
        'passed meanwhile locks at once', () async {
      final rig = await SessionRig.create();
      final (c, _) = await _withFirstAccount(rig);
      await _ctl(c).replaceRecoveryCode(
        confirmPin: goodPin,
      );
      rig.clock.advance(SessionController.overallLimit);
      await _ctl(c).checkLimits();
      expect(_unlocked(c).recoveryCode, isNotNull);
      await _ctl(c).recoveryCodeRecorded();
      await _ctl(c).checkLimits();
      expect(c.read(sessionProvider), isA<SessionLocked>());
    });

    test('while it is on screen; once written down, the idle limit starts '
        'again from then', () async {
      final rig = await SessionRig.create();
      final (c, _) = await _withFirstAccount(rig);
      await _ctl(c).replaceRecoveryCode(
        confirmPin: goodPin,
      );
      rig.clock.advance(SessionController.idleLimit * 2);
      await _ctl(c).checkLimits();
      expect(_unlocked(c).recoveryCode, isNotNull);
      await _ctl(c).recoveryCodeRecorded();
      await _ctl(c).checkLimits();
      expect(c.read(sessionProvider), isA<SessionUnlocked>());
      rig.clock.advance(SessionController.idleLimit);
      await _ctl(c).checkLimits();
      expect(c.read(sessionProvider), isA<SessionLocked>());
    });

    // Review of #29: a limit that came due while the code was being made
    // set no timer, and a code that then failed to be made left the
    // session open with none.
    test(
      'a code that fails to be made: a limit passed meanwhile locks',
      () async {
        final rig = await SessionRig.create();
        final (c, _) = await _withFirstAccount(rig);
        rig.vault.nextPutFailure = const VaultFailure('disk full');
        final making = _ctl(c).replaceRecoveryCode(
          confirmPin: goodPin,
        );
        // The overall limit: confirming the screen lock is a touch, which
        // starts the idle limit again.
        rig.clock.advance(SessionController.overallLimit);
        await _ctl(c).checkLimits();
        expect(c.read(sessionProvider), isA<SessionUnlocked>());
        await expectLater(making, throwsA(isA<VaultFailure>()));
        await eventually(() => c.read(sessionProvider) is SessionLocked);
      },
    );

    // Review of #29: two codes asked for at once (a double tap) shared one
    // flag, so the first failing cleared it while the second was still
    // being made, and a limit passed meanwhile locked the second away
    // unseen.
    test('two codes asked for at once, the first failing: the second is '
        'shown', () async {
      final rig = await SessionRig.create();
      final (c, _) = await _withFirstAccount(rig);
      rig.vault.nextPutFailure = const VaultFailure('disk full');
      final first = _ctl(c).replaceRecoveryCode(
        confirmPin: goodPin,
      );
      final second = _ctl(c).replaceRecoveryCode(
        confirmPin: goodPin,
      );
      rig.clock.advance(SessionController.idleLimit * 2);
      await _ctl(c).checkLimits();
      await expectLater(first, throwsA(isA<VaultFailure>()));
      await second;
      expect(_unlocked(c).recoveryCode, isNotNull);
    });
  });
}
