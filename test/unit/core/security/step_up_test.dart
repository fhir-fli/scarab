// The everyday sign-in asks one thing; six actions ask for both the
// phone's screen lock and the person's own PIN (Grey, 2026-12-17 and
// 2026-12-19; SessionController, "Actions that ask for both").

import 'dart:async';

import 'package:fhirant_server/fhirant_server.dart' show DeviceInvitation;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/security/account_registry.dart';
import 'package:scarab/core/security/key_vault.dart';
import 'package:scarab/core/security/roles.dart';
import 'package:scarab/core/security/session.dart';

import '../../../helpers/helpers.dart';

SessionController _ctl(ProviderContainer c) => c.read(sessionProvider.notifier);

SessionState _state(ProviderContainer c) => c.read(sessionProvider);

DeviceAccount _me(ProviderContainer c) =>
    (_state(c) as SessionUnlocked).account;

Future<ProviderContainer> _signedIn(SessionRig rig) async {
  final c = rig.container();
  await _ctl(c).start();
  await _ctl(c)
      .createFirstAccount(work: clinicianWork, name: 'Achieng', pin: goodPin);
  await _ctl(c).recoveryCodeRecorded();
  return c;
}

Future<DeviceAccount> _okello(ProviderContainer c) => _ctl(c).addAccount(
  confirmPin: goodPin,
  work: clinicianWork,
  name: 'Okello',
  pin: otherPin,
);

Future<DeviceAccount> _account(SessionRig rig, String id) async =>
    (await rig.registry.read()).firstWhere((a) => a.id == id);

/// One of the six actions, done with [pin] as the confirming PIN, and a
/// check that it was not done.
typedef _Action = ({
  String name,
  Future<void> Function(SessionRig rig, ProviderContainer c) setUp,
  Future<void> Function(ProviderContainer c, String pin) run,
  Future<void> Function(SessionRig rig, ProviderContainer c) notDone,
});

final List<_Action> _actions = [
  (
    name: 'change own PIN',
    setUp: (rig, c) async {},
    run: (c, pin) => _ctl(c).changeOwnPin('402913', confirmPin: pin),
    notDone: (rig, c) async {
      final id = _me(c).id;
      await _ctl(c).lock();
      await _ctl(c).unlock(accountId: id, pin: goodPin);
      expect(_state(c), isA<SessionUnlocked>());
    },
  ),
  (
    name: "set someone else's PIN",
    setUp: (rig, c) async => _okello(c),
    run: (c, pin) async {
      final okello = (await c.read(accountRegistryProvider).read()).firstWhere(
        (a) => a.name == 'Okello',
      );
      await _ctl(
        c,
      ).resetPin(accountId: okello.id, newPin: '402913', confirmPin: pin);
    },
    notDone: (rig, c) async {
      final okello = (await rig.registry.read()).firstWhere(
        (a) => a.name == 'Okello',
      );
      expect(okello.mustChangePin, isFalse);
      await _ctl(c).lock();
      await _ctl(c).unlock(accountId: okello.id, pin: otherPin);
      expect(_state(c), isA<SessionUnlocked>());
    },
  ),
  (
    name: 'turn on fingerprint sign-in',
    setUp: (rig, c) async {},
    run: (c, pin) => _ctl(c).enableBiometric(confirmPin: pin),
    notDone: (rig, c) async {
      expect(_me(c).biometric, isFalse);
      expect(rig.vault.secrets.containsKey(_me(c).biometricVaultName), isFalse);
    },
  ),
  (
    name: 'add a person',
    setUp: (rig, c) async {},
    run: (c, pin) => _ctl(c).addAccount(
      confirmPin: pin,
      work: clinicianWork,
      name: 'Okello',
      pin: otherPin,
    ),
    notDone: (rig, c) async {
      expect(await rig.registry.read(), hasLength(1));
    },
  ),
  (
    name: 'give someone the ability to add people',
    setUp: (rig, c) async => _okello(c),
    run: (c, pin) async {
      final okello = (await c.read(accountRegistryProvider).read()).firstWhere(
        (a) => a.name == 'Okello',
      );
      await _ctl(c).setRoles(
        okello.id,
        roles: okello.roles,
        addsPeople: true,
        confirmPin: pin,
      );
    },
    notDone: (rig, c) async {
      final okello = (await rig.registry.read()).firstWhere(
        (a) => a.name == 'Okello',
      );
      expect(okello.addsPeople, isFalse);
    },
  ),
  (
    name: 'give someone a role',
    setUp: (rig, c) async => _okello(c),
    run: (c, pin) async {
      final okello = (await c.read(accountRegistryProvider).read()).firstWhere(
        (a) => a.name == 'Okello',
      );
      await _ctl(c).setRoles(
        okello.id,
        roles: {...okello.roles, ScarabRole.protection},
        addsPeople: false,
        confirmPin: pin,
      );
    },
    notDone: (rig, c) async {
      final okello = (await rig.registry.read()).firstWhere(
        (a) => a.name == 'Okello',
      );
      expect(okello.roles, {ScarabRole.clinician});
    },
  ),
  (
    name: 'replace the recovery code',
    setUp: (rig, c) async {},
    run: (c, pin) => _ctl(c).replaceRecoveryCode(confirmPin: pin),
    notDone: (rig, c) async {
      expect((_state(c) as SessionUnlocked).recoveryCode, isNull);
      expect((await rig.registry.readRecovery())!.recorded, isTrue);
    },
  ),
  (
    name: 'join a main server',
    setUp: (rig, c) async {},
    // Nowhere to reach: the check comes before any network call.
    run: (c, pin) => _ctl(c).joinMainServer(
      const DeviceInvitation(
        mainServer: 'https://127.0.0.1:9/fhir',
        code: 'unused',
      ),
      confirmPin: pin,
    ),
    notDone: (rig, c) async {
      expect(await _ctl(c).mainServer(), isNull);
    },
  ),
];

void main() {
  group('the everyday sign-in', () {
    test('asks the phone for nothing: the PIN is the one thing', () async {
      final rig = await SessionRig.create();
      final c = await _signedIn(rig);
      final me = _me(c);
      await _ctl(c).lock();
      rig.vault.reads.clear();

      await _ctl(c).unlock(accountId: me.id, pin: goodPin);
      expect(_state(c), isA<SessionUnlocked>());
      expect(rig.vault.reads, [(me.signInVaultName, VaultGate.unlockedPhone)]);
    });

    test('both copies are kept, each under its own key', () async {
      final rig = await SessionRig.create();
      final c = await _signedIn(rig);
      final me = _me(c);
      expect(rig.vault.gates[me.signInVaultName], VaultGate.unlockedPhone);
      expect(rig.vault.gates[me.vaultName], VaultGate.screenLock);
      expect(
        rig.vault.secrets[me.signInVaultName],
        rig.vault.secrets[me.vaultName],
      );
    });

    test('a new PIN replaces both copies', () async {
      final rig = await SessionRig.create();
      final c = await _signedIn(rig);
      final me = _me(c);
      await _ctl(c).changeOwnPin('402913', confirmPin: goodPin);
      await _ctl(c).lock();
      await _ctl(c).unlock(accountId: me.id, pin: goodPin);
      expect(_state(c), isA<SessionLocked>());
      await _ctl(c).unlock(accountId: me.id, pin: '402913');
      expect(_state(c), isA<SessionUnlocked>());
      // And the copy behind the screen lock: the next check takes it.
      await _ctl(c).replaceRecoveryCode(confirmPin: '402913');
      expect((_state(c) as SessionUnlocked).recoveryCode, isNotNull);
    });

    test('a removed phone screen lock still ends the sign-in', () async {
      final rig = await SessionRig.create();
      final c = await _signedIn(rig);
      final me = _me(c);
      await _ctl(c).lock();
      rig.vault.nextFailure = const VaultKeyInvalidated();
      await _ctl(c).unlock(accountId: me.id, pin: goodPin);
      expect(
        englishText((_state(c) as SessionLocked).message),
        contains('removed or reset'),
      );
      expect((await _account(rig, me.id)).failures, 0);
    });
  });

  for (final a in _actions) {
    group(a.name, () {
      test('asks for the screen lock, then the PIN, and is done', () async {
        final rig = await SessionRig.create();
        final c = await _signedIn(rig);
        await a.setUp(rig, c);
        final me = _me(c);
        rig.vault.verifies.clear();

        Object? thrown;
        try {
          await a.run(c, goodPin);
        } on Object catch (e) {
          thrown = e;
        }
        // Joining reaches for a main server that is not there: the check
        // passed when the failure is the network's, not the check's.
        expect(thrown, isNot(isA<StepUpFailed>()));
        if (a.name != 'join a main server') expect(thrown, isNull);
        expect(rig.vault.verifies, [me.vaultName]);
        expect((await _account(rig, me.id)).failures, 0);
      });

      test('a wrong PIN changes nothing and is counted', () async {
        final rig = await SessionRig.create();
        final c = await _signedIn(rig);
        await a.setUp(rig, c);
        final me = _me(c);

        await expectLater(
          a.run(c, '111111'),
          throwsA(
            isA<StepUpFailed>().having(
              (e) => englishText(e.message),
              'message',
              'Wrong PIN. 9 tries left.',
            ),
          ),
        );
        expect((await _account(rig, me.id)).failures, 1);
        await a.notDone(rig, c);
      });

      test('a cancelled phone prompt changes nothing, counts nothing, '
          'says nothing', () async {
        final rig = await SessionRig.create();
        final c = await _signedIn(rig);
        await a.setUp(rig, c);
        final me = _me(c);
        rig.vault.nextFailure = const VaultCancelled();

        await expectLater(
          a.run(c, goodPin),
          throwsA(
            isA<StepUpFailed>().having((e) => e.message, 'message', null),
          ),
        );
        expect((await _account(rig, me.id)).failures, 0);
        await a.notDone(rig, c);
      });
    });
  }

  group('wrong PINs at the check', () {
    test('a right one sets the count back to zero', () async {
      final rig = await SessionRig.create();
      final c = await _signedIn(rig);
      final me = _me(c);
      for (var i = 0; i < 3; i++) {
        await expectLater(
          _ctl(c).replaceRecoveryCode(confirmPin: '111111'),
          throwsA(isA<StepUpFailed>()),
        );
      }
      expect((await _account(rig, me.id)).failures, 3);
      await _ctl(c).replaceRecoveryCode(confirmPin: goodPin);
      expect((await _account(rig, me.id)).failures, 0);
    });

    test('wrong PINs at the check carry on into sign-in: the tenth there '
        'stops the PIN', () async {
      final rig = await SessionRig.create();
      final c = await _signedIn(rig);
      final me = _me(c);
      for (var i = 0; i < 4; i++) {
        await expectLater(
          _ctl(c).replaceRecoveryCode(confirmPin: '111111'),
          throwsA(isA<StepUpFailed>()),
        );
      }
      expect((await _account(rig, me.id)).failures, 4);
      await _ctl(c).lock();
      for (var i = 0; i < 5; i++) {
        await _ctl(c).unlock(accountId: me.id, pin: '111111');
      }
      expect((await _account(rig, me.id)).failures, 9);
      expect((await _account(rig, me.id)).disabled, isFalse);
      await _ctl(c).unlock(accountId: me.id, pin: '111111');
      expect((await _account(rig, me.id)).disabled, isTrue);
      await _ctl(c).unlock(accountId: me.id, pin: goodPin);
      expect(_state(c), isA<SessionLocked>());
    });

    test('they add to the wrong PINs at sign-in, and the tenth stops the PIN '
        'and locks', () async {
      final rig = await SessionRig.create();
      final c = await _signedIn(rig);
      final me = _me(c);
      await _ctl(c).lock();
      for (var i = 0; i < 5; i++) {
        await _ctl(c).unlock(accountId: me.id, pin: '111111');
      }
      await _ctl(c).unlock(accountId: me.id, pin: goodPin);
      expect((await _account(rig, me.id)).failures, 0);
      for (var i = 0; i < 9; i++) {
        await expectLater(
          _ctl(c).enableBiometric(confirmPin: '111111'),
          throwsA(isA<StepUpFailed>()),
        );
      }
      expect(_state(c), isA<SessionUnlocked>());
      await expectLater(
        _ctl(c).enableBiometric(confirmPin: '111111'),
        throwsA(
          isA<StepUpFailed>().having(
            (e) => englishText(e.message),
            'message',
            contains('stopped working'),
          ),
        ),
      );
      // The lock runs once the action's step has ended, and its close
      // waits on the store: waited for, not a fixed number of turns (one
      // pumpEventQueue was not enough under -j 4, 2026-12-19).
      await eventually(() => _state(c) is SessionLocked);
      final stopped = await _account(rig, me.id);
      expect(stopped.disabled, isTrue);
      expect(rig.vault.secrets.keys, [RecoveryRecord.vaultName]);

      await _ctl(c).unlock(accountId: me.id, pin: goodPin);
      expect(_state(c), isA<SessionLocked>());
    });
  });

  group('roles', () {
    test('taking a role or the ability away does not ask', () async {
      final rig = await SessionRig.create();
      final c = await _signedIn(rig);
      final okello = await _okello(c);
      await _ctl(c).setRoles(
        okello.id,
        roles: okello.roles,
        addsPeople: true,
        confirmPin: goodPin,
      );
      rig.vault.verifies.clear();

      await _ctl(c).setRoles(okello.id, roles: const {}, addsPeople: false);
      expect(rig.vault.verifies, isEmpty);
      final after = await _account(rig, okello.id);
      expect(after.roles, isEmpty);
      expect(after.addsPeople, isFalse);
    });

    test('only a raise asks', () async {
      final rig = await SessionRig.create();
      final c = await _signedIn(rig);
      final before = await _okello(c);
      expect(
        SessionController.rolesChangeAsksBoth(
          before,
          roles: const {ScarabRole.clinician},
          addsPeople: true,
        ),
        isTrue,
      );
      expect(
        SessionController.rolesChangeAsksBoth(
          before,
          roles: const {ScarabRole.clinician, ScarabRole.registration},
          addsPeople: false,
        ),
        isTrue,
      );
      expect(
        SessionController.rolesChangeAsksBoth(
          before,
          roles: const {},
          addsPeople: false,
        ),
        isFalse,
      );
    });

    test('a raise with no confirming PIN throws', () async {
      final rig = await SessionRig.create();
      final c = await _signedIn(rig);
      final okello = await _okello(c);
      await expectLater(
        _ctl(c).setRoles(okello.id, roles: okello.roles, addsPeople: true),
        throwsArgumentError,
      );
      expect((await _account(rig, okello.id)).addsPeople, isFalse);
    });
  });

  test('signed in by fingerprint, the check still asks for the PIN '
      'and the screen lock', () async {
    final rig = await SessionRig.create();
    final c = await _signedIn(rig);
    final me = _me(c);
    await _ctl(c).enableBiometric(confirmPin: goodPin);
    await _ctl(c).lock();
    await _ctl(c).unlockWithBiometric(accountId: me.id);
    expect(_state(c), isA<SessionUnlocked>());
    rig.vault.verifies.clear();

    await expectLater(
      _ctl(c).replaceRecoveryCode(confirmPin: '111111'),
      throwsA(isA<StepUpFailed>()),
    );
    await _ctl(c).replaceRecoveryCode(confirmPin: goodPin);
    expect(rig.vault.verifies, [me.vaultName, me.vaultName]);
  });

  test('turning fingerprint sign-in off does not ask', () async {
    final rig = await SessionRig.create();
    final c = await _signedIn(rig);
    await _ctl(c).enableBiometric(confirmPin: goodPin);
    rig.vault.verifies.clear();
    await _ctl(c).disableBiometric();
    expect(rig.vault.verifies, isEmpty);
    expect(_me(c).biometric, isFalse);
  });

  test('a new PIN whose second copy fails to be written changes nothing: '
      'the old PIN still signs in and still verifies', () async {
    final rig = await SessionRig.create();
    final c = await _signedIn(rig);
    final me = _me(c);
    final saltBefore = (await rig.registry.read()).single.salt;
    rig.vault.failPutOf = me.signInVaultName;
    await expectLater(
      _ctl(c).changeOwnPin(otherPin, confirmPin: goodPin),
      throwsA(isA<VaultFailure>()),
    );
    expect((await rig.registry.read()).single.salt, saltBefore);
    expect(
      rig.vault.secrets[me.vaultName],
      rig.vault.secrets[me.signInVaultName],
    );
    // The old PIN verifies: not counted wrong.
    await _ctl(c).replaceRecoveryCode(confirmPin: goodPin);
    expect((await rig.registry.read()).single.failures, 0);
    await _ctl(c).recoveryCodeRecorded();
    await _ctl(c).lock();
    await _ctl(c).unlock(accountId: me.id, pin: goodPin);
    expect(_state(c), isA<SessionUnlocked>());
  });

  group("the phone's own prompt", () {
    test('taking the screen is not a leaving: the action is done and the '
        'session stays open', () async {
      final rig = await SessionRig.create();
      final c = await _signedIn(rig);
      final prompt = Completer<void>();
      rig.vault.screenLockPromptUp = prompt.future;
      // ignore: avoid_print
      print(
        'TRACE step before: final making = _ctl(c).enableBiometric(confirmPin: goodPin);',
      );
      final making = _ctl(c).enableBiometric(confirmPin: goodPin);
      // ignore: avoid_print
      print(
        'TRACE step after: final making = _ctl(c).enableBiometric(confirmPin: goodPin);',
      );
      // ignore: avoid_print
      print('TRACE step before: await pumpEventQueue();');
      await pumpEventQueue();
      // ignore: avoid_print
      print('TRACE step after: await pumpEventQueue();');
      // ignore: avoid_print
      print('TRACE step before: await _ctl(c).lockInBackground();');
      await _ctl(c).lockInBackground();
      // ignore: avoid_print
      print('TRACE step after: await _ctl(c).lockInBackground();');
      expect(_state(c), isA<SessionUnlocked>());
      // ignore: avoid_print
      print('TRACE step before: await _ctl(c).cameToForeground();');
      await _ctl(c).cameToForeground();
      // ignore: avoid_print
      print('TRACE step after: await _ctl(c).cameToForeground();');
      // ignore: avoid_print
      print('TRACE step before: prompt.complete();');
      prompt.complete();
      // ignore: avoid_print
      print('TRACE step after: prompt.complete();');
      // ignore: avoid_print
      print('TRACE step before: await making;');
      await making;
      // ignore: avoid_print
      print('TRACE step after: await making;');
      expect(_me(c).biometric, isTrue);
      expect(_state(c), isA<SessionUnlocked>());
    });

    test('left during it, the prompt ends cancelled and the session '
        'locks', () async {
      final rig = await SessionRig.create();
      final c = await _signedIn(rig);
      final prompt = Completer<void>();
      rig.vault
        ..screenLockPromptUp = prompt.future
        ..nextFailure = null;
      // ignore: avoid_print
      print(
        'TRACE step before: final making = _ctl(c).enableBiometric(confirmPin: goodPin);',
      );
      final making = _ctl(c).enableBiometric(confirmPin: goodPin);
      // ignore: avoid_print
      print(
        'TRACE step after: final making = _ctl(c).enableBiometric(confirmPin: goodPin);',
      );
      // ignore: avoid_print
      print('TRACE step before: await pumpEventQueue();');
      await pumpEventQueue();
      // ignore: avoid_print
      print('TRACE step after: await pumpEventQueue();');
      // ignore: avoid_print
      print('TRACE step before: await _ctl(c).lockInBackground();');
      await _ctl(c).lockInBackground();
      // ignore: avoid_print
      print('TRACE step after: await _ctl(c).lockInBackground();');
      expect(_state(c), isA<SessionUnlocked>());
      rig.vault.nextFailure = const VaultCancelled();
      // ignore: avoid_print
      print('TRACE step before: prompt.complete();');
      prompt.complete();
      // ignore: avoid_print
      print('TRACE step after: prompt.complete();');
      // ignore: avoid_print
      print(
        'TRACE step before: await expectLater(making, throwsA(isA<StepUpFailed>()));',
      );
      await expectLater(making, throwsA(isA<StepUpFailed>()));
      // ignore: avoid_print
      print(
        'TRACE step after: await expectLater(making, throwsA(isA<StepUpFailed>()));',
      );
      // ignore: avoid_print
      print(
        'TRACE step before: await eventually(() => _state(c) is SessionLocked);',
      );
      await eventually(() => _state(c) is SessionLocked);
      // ignore: avoid_print
      print(
        'TRACE step after: await eventually(() => _state(c) is SessionLocked);',
      );
      expect(_state(c), isA<SessionLocked>());
    });

    test('confirmed while away: the action is done, then the session '
        'locks', () async {
      final rig = await SessionRig.create();
      final c = await _signedIn(rig);
      final prompt = Completer<void>();
      rig.vault.screenLockPromptUp = prompt.future;
      // ignore: avoid_print
      print(
        'TRACE step before: final making = _ctl(c).enableBiometric(confirmPin: goodPin);',
      );
      final making = _ctl(c).enableBiometric(confirmPin: goodPin);
      // ignore: avoid_print
      print(
        'TRACE step after: final making = _ctl(c).enableBiometric(confirmPin: goodPin);',
      );
      // ignore: avoid_print
      print('TRACE step before: await pumpEventQueue();');
      await pumpEventQueue();
      // ignore: avoid_print
      print('TRACE step after: await pumpEventQueue();');
      // ignore: avoid_print
      print('TRACE step before: await _ctl(c).lockInBackground();');
      await _ctl(c).lockInBackground();
      // ignore: avoid_print
      print('TRACE step after: await _ctl(c).lockInBackground();');
      // ignore: avoid_print
      print('TRACE step before: prompt.complete();');
      prompt.complete();
      // ignore: avoid_print
      print('TRACE step after: prompt.complete();');
      // ignore: avoid_print
      print('TRACE step before: await making;');
      await making;
      // ignore: avoid_print
      print('TRACE step after: await making;');
      // ignore: avoid_print
      print(
        'TRACE step before: await eventually(() => _state(c) is SessionLocked);',
      );
      await eventually(() => _state(c) is SessionLocked);
      // ignore: avoid_print
      print(
        'TRACE step after: await eventually(() => _state(c) is SessionLocked);',
      );
      final me = (await rig.registry.read()).single;
      expect(me.biometric, isTrue);
    });

    test('a wrong PIN while away locks too', () async {
      final rig = await SessionRig.create();
      final c = await _signedIn(rig);
      final prompt = Completer<void>();
      rig.vault.screenLockPromptUp = prompt.future;
      // ignore: avoid_print
      print(
        'TRACE step before: final making = _ctl(c).enableBiometric(confirmPin: otherPin)',
      );
      final making = _ctl(c).enableBiometric(confirmPin: otherPin);
      // ignore: avoid_print
      print(
        'TRACE step after: final making = _ctl(c).enableBiometric(confirmPin: otherPin)',
      );
      // ignore: avoid_print
      print('TRACE step before: await pumpEventQueue();');
      await pumpEventQueue();
      // ignore: avoid_print
      print('TRACE step after: await pumpEventQueue();');
      // ignore: avoid_print
      print('TRACE step before: await _ctl(c).lockInBackground();');
      await _ctl(c).lockInBackground();
      // ignore: avoid_print
      print('TRACE step after: await _ctl(c).lockInBackground();');
      // ignore: avoid_print
      print('TRACE step before: prompt.complete();');
      prompt.complete();
      // ignore: avoid_print
      print('TRACE step after: prompt.complete();');
      // ignore: avoid_print
      print(
        'TRACE step before: await expectLater(making, throwsA(isA<StepUpFailed>()));',
      );
      await expectLater(making, throwsA(isA<StepUpFailed>()));
      // ignore: avoid_print
      print(
        'TRACE step after: await expectLater(making, throwsA(isA<StepUpFailed>()));',
      );
      // ignore: avoid_print
      print(
        'TRACE step before: await eventually(() => _state(c) is SessionLocked);',
      );
      await eventually(() => _state(c) is SessionLocked);
      // ignore: avoid_print
      print(
        'TRACE step after: await eventually(() => _state(c) is SessionLocked);',
      );
      expect((await rig.registry.read()).single.biometric, isFalse);
    });

    test('cancelled after the idle limit passed: no activity, so it '
        'locks', () async {
      final rig = await SessionRig.create();
      final c = await _signedIn(rig);
      final prompt = Completer<void>();
      rig.vault.screenLockPromptUp = prompt.future;
      // ignore: avoid_print
      print(
        'TRACE step before: final making = _ctl(c).enableBiometric(confirmPin: goodPin);',
      );
      final making = _ctl(c).enableBiometric(confirmPin: goodPin);
      // ignore: avoid_print
      print(
        'TRACE step after: final making = _ctl(c).enableBiometric(confirmPin: goodPin);',
      );
      // ignore: avoid_print
      print('TRACE step before: await pumpEventQueue();');
      await pumpEventQueue();
      // ignore: avoid_print
      print('TRACE step after: await pumpEventQueue();');
      // ignore: avoid_print
      print(
        'TRACE step before: rig.clock.advance(SessionController.idleLimit * 2);',
      );
      rig.clock.advance(SessionController.idleLimit * 2);
      // ignore: avoid_print
      print(
        'TRACE step after: rig.clock.advance(SessionController.idleLimit * 2);',
      );
      rig.vault.nextFailure = const VaultCancelled();
      // ignore: avoid_print
      print('TRACE step before: prompt.complete();');
      prompt.complete();
      // ignore: avoid_print
      print('TRACE step after: prompt.complete();');
      // ignore: avoid_print
      print(
        'TRACE step before: await expectLater(making, throwsA(isA<StepUpFailed>()));',
      );
      await expectLater(making, throwsA(isA<StepUpFailed>()));
      // ignore: avoid_print
      print(
        'TRACE step after: await expectLater(making, throwsA(isA<StepUpFailed>()));',
      );
      // ignore: avoid_print
      print(
        'TRACE step before: await eventually(() => _state(c) is SessionLocked);',
      );
      await eventually(() => _state(c) is SessionLocked);
      // ignore: avoid_print
      print(
        'TRACE step after: await eventually(() => _state(c) is SessionLocked);',
      );
      expect(_state(c), isA<SessionLocked>());
    });

    test('a second join asked for during the check is refused', () async {
      final rig = await SessionRig.create();
      final c = await _signedIn(rig);
      final prompt = Completer<void>();
      rig.vault.screenLockPromptUp = prompt.future;
      const code = DeviceInvitation(
        mainServer: 'https://127.0.0.1:9/fhir',
        code: 'unused',
      );
      final first = _ctl(c).joinMainServer(code, confirmPin: goodPin);
      // ignore: avoid_print
      print('TRACE step before: await pumpEventQueue();');
      await pumpEventQueue();
      // ignore: avoid_print
      print('TRACE step after: await pumpEventQueue();');
      await expectLater(
        _ctl(c).joinMainServer(code, confirmPin: goodPin),
        throwsStateError,
      );
      expect(rig.vault.verifies, hasLength(1));
      rig.vault.nextFailure = const VaultCancelled();
      // ignore: avoid_print
      print('TRACE step before: prompt.complete();');
      prompt.complete();
      // ignore: avoid_print
      print('TRACE step after: prompt.complete();');
      // ignore: avoid_print
      print(
        'TRACE step before: await expectLater(first, throwsA(isA<StepUpFailed>()));',
      );
      await expectLater(first, throwsA(isA<StepUpFailed>()));
      // ignore: avoid_print
      print(
        'TRACE step after: await expectLater(first, throwsA(isA<StepUpFailed>()));',
      );
    });

    test(
      'the idle limit waits while it is up, and starts again after',
      () async {
        final rig = await SessionRig.create();
        final c = await _signedIn(rig);
        final prompt = Completer<void>();
        rig.vault.screenLockPromptUp = prompt.future;
        // ignore: avoid_print
        print(
          'TRACE step before: final making = _ctl(c).enableBiometric(confirmPin: goodPin);',
        );
        final making = _ctl(c).enableBiometric(confirmPin: goodPin);
        // ignore: avoid_print
        print(
          'TRACE step after: final making = _ctl(c).enableBiometric(confirmPin: goodPin);',
        );
        // ignore: avoid_print
        print('TRACE step before: await pumpEventQueue();');
        await pumpEventQueue();
        // ignore: avoid_print
        print('TRACE step after: await pumpEventQueue();');
        // ignore: avoid_print
        print(
          'TRACE step before: rig.clock.advance(SessionController.idleLimit * 2);',
        );
        rig.clock.advance(SessionController.idleLimit * 2);
        // ignore: avoid_print
        print(
          'TRACE step after: rig.clock.advance(SessionController.idleLimit * 2);',
        );
        // ignore: avoid_print
        print('TRACE step before: await _ctl(c).checkLimits();');
        await _ctl(c).checkLimits();
        // ignore: avoid_print
        print('TRACE step after: await _ctl(c).checkLimits();');
        expect(_state(c), isA<SessionUnlocked>());
        // ignore: avoid_print
        print('TRACE step before: prompt.complete();');
        prompt.complete();
        // ignore: avoid_print
        print('TRACE step after: prompt.complete();');
        // ignore: avoid_print
        print('TRACE step before: await making;');
        await making;
        // ignore: avoid_print
        print('TRACE step after: await making;');
        expect(_me(c).biometric, isTrue);
        // ignore: avoid_print
        print(
          'TRACE step before: rig.clock.advance(SessionController.idleLimit);',
        );
        rig.clock.advance(SessionController.idleLimit);
        // ignore: avoid_print
        print(
          'TRACE step after: rig.clock.advance(SessionController.idleLimit);',
        );
        // ignore: avoid_print
        print('TRACE step before: await _ctl(c).checkLimits();');
        await _ctl(c).checkLimits();
        // ignore: avoid_print
        print('TRACE step after: await _ctl(c).checkLimits();');
        expect(_state(c), isA<SessionLocked>());
      },
    );
  });
}
