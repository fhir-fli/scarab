import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/security/key_vault.dart';
import 'package:scarab/core/security/pin_rules.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/security/sign_in_audit.dart';

import '../../../helpers/helpers.dart';

/// Grey, 2026-11-29: a person signs in with a PIN (digits) or a password
/// (letters allowed, called a password), and may use the phone's
/// fingerprint or face, which an organisation can turn off.
void main() {
  SessionController ctl(ProviderContainer c) =>
      c.read(sessionProvider.notifier);
  SessionState state(ProviderContainer c) => c.read(sessionProvider);

  const password = 'mango-tree-41';

  Future<ProviderContainer> withPassword(SessionRig rig) async {
    final c = rig.container();
    await ctl(c).start();
    await ctl(c).createFirstAccount(
      work: clinicianWork,
      name: 'Achieng',
      pin: password,
      kind: SecretKind.password,
    );
    return c;
  }

  Future<ProviderContainer> withPin(
    SessionRig rig, {
    bool biometricsAllowed = true,
  }) async {
    final c = rig.container(biometricsAllowed: biometricsAllowed);
    await ctl(c).start();
    await ctl(c)
        .createFirstAccount(work: clinicianWork, name: 'Achieng', pin: goodPin);
    return c;
  }

  /// Sign-in attempts (not sign-outs), in the order they were saved.
  Future<List<AuditEvent>> signIns(ProviderContainer c) async {
    final s = state(c) as SessionUnlocked;
    final events =
        (await s.deviceStore.search(
              resourceType: 'AuditEvent',
              parameters: const {
                'type': [SignInAudit.typeSearch],
              },
            ))
            .cast<AuditEvent>()
            .where(
              (e) =>
                  e.subtype?.any((x) => x.code?.valueString == '110122') ??
                  false,
            )
            .toList()
          ..sort((a, b) {
            final r = a.recorded.valueDateTime!.compareTo(
              b.recorded.valueDateTime!,
            );
            if (r != 0) return r;
            return a.meta!.lastUpdated!.valueDateTime!.compareTo(
              b.meta!.lastUpdated!.valueDateTime!,
            );
          });
    return events;
  }

  String? method(AuditEvent e) => e.entity
      ?.expand((x) => x.detail ?? const <AuditEventDetail>[])
      .where((d) => d.type.valueString == 'authentication-method')
      .map((d) => (d.valueX as FhirString?)?.valueString)
      .firstOrNull;

  group('a password', () {
    test('the account remembers it chose a password', () async {
      final rig = await SessionRig.create();
      final c = await withPassword(rig);
      expect(
        (state(c) as SessionUnlocked).account.secretKind,
        SecretKind.password,
      );
    });

    test('the password signs in after a lock', () async {
      final rig = await SessionRig.create();
      final c = await withPassword(rig);
      final id = (state(c) as SessionUnlocked).account.id;
      await ctl(c).lock();
      await ctl(c).unlock(accountId: id, pin: password);
      expect(state(c), isA<SessionUnlocked>());
    });

    test('the same word with a decomposed accent signs in', () async {
      final rig = await SessionRig.create();
      final c = rig.container();
      await ctl(c).start();
      await ctl(c).createFirstAccount(
        work: clinicianWork,
        name: 'Achieng',
        pin: 'café-noir',
        kind: SecretKind.password,
      );
      final id = (state(c) as SessionUnlocked).account.id;
      await ctl(c).lock();
      await ctl(c).unlock(accountId: id, pin: 'café-noir');
      expect(state(c), isA<SessionUnlocked>());
    });

    test('a wrong password counts like a wrong PIN', () async {
      final rig = await SessionRig.create();
      final c = await withPassword(rig);
      final id = (state(c) as SessionUnlocked).account.id;
      await ctl(c).lock();
      await ctl(c).unlock(accountId: id, pin: 'mango-tree-42');
      final locked = state(c) as SessionLocked;
      expect(locked.message, isA<WrongPin>());
      expect((locked.message! as WrongPin).left, 9);
    });

    test('a common password is refused when chosen', () async {
      final rig = await SessionRig.create();
      final c = rig.container();
      await ctl(c).start();
      await expectLater(
        ctl(c).createFirstAccount(
          work: clinicianWork,
          name: 'Achieng',
          pin: 'password1',
          kind: SecretKind.password,
        ),
        throwsArgumentError,
      );
    });

    test('the person may switch from a PIN to a password', () async {
      final rig = await SessionRig.create();
      final c = await withPin(rig);
      await ctl(
        c,
      ).changeOwnPin(confirmPin: goodPin, password, kind: SecretKind.password);
      final id = (state(c) as SessionUnlocked).account.id;
      await ctl(c).lock();
      await ctl(c).unlock(accountId: id, pin: password);
      expect(state(c), isA<SessionUnlocked>());
      expect(
        (state(c) as SessionUnlocked).account.secretKind,
        SecretKind.password,
      );
    });

    test('the sign-in is recorded as a password one', () async {
      final rig = await SessionRig.create();
      final c = await withPassword(rig);
      expect(method((await signIns(c)).last), 'password+device-screen-lock');
    });
  });

  group('fingerprint or face', () {
    test('is offered on a phone with a fingerprint and one person', () async {
      final rig = await SessionRig.create();
      final c = await withPin(rig);
      expect(await ctl(c).biometricOffer(), BiometricOffer.offered);
    });

    test('is not offered when the organisation turned it off', () async {
      final rig = await SessionRig.create();
      final c = await withPin(rig, biometricsAllowed: false);
      expect(await ctl(c).biometricOffer(), BiometricOffer.turnedOff);
      await expectLater(
        ctl(c).enableBiometric(
          confirmPin: goodPin,
        ),
        throwsStateError,
      );
    });

    test('asks for a fingerprint to be added first when none is', () async {
      final rig = await SessionRig.create(
        vault: MemoryKeyVault(biometric: BiometricAvailability.notEnrolled),
      );
      final c = await withPin(rig);
      expect(await ctl(c).biometricOffer(), BiometricOffer.notEnrolled);
    });

    test('is not offered on a phone with no sensor', () async {
      final rig = await SessionRig.create(
        vault: MemoryKeyVault(biometric: BiometricAvailability.none),
      );
      final c = await withPin(rig);
      expect(await ctl(c).biometricOffer(), BiometricOffer.noSensor);
    });

    test('turned on, it signs in without the PIN', () async {
      final rig = await SessionRig.create();
      final c = await withPin(rig);
      await ctl(c).enableBiometric(
        confirmPin: goodPin,
      );
      final id = (state(c) as SessionUnlocked).account.id;
      await ctl(c).lock();
      expect(
        ctl(c).biometricReady((state(c) as SessionLocked).accounts.single),
        isTrue,
      );
      await ctl(c).unlockWithBiometric(accountId: id);
      expect(state(c), isA<SessionUnlocked>());
      expect(method((await signIns(c)).last), 'biometric');
      // Opened through the biometric key, not the screen-lock one.
      expect(rig.vault.reads.last, ('biometric-$id', VaultGate.biometric));
    });

    test('after a fingerprint sign-in, Lock locks and wipes the key', () async {
      // On the OnePlus (2026-12-08) Lock did nothing after a fingerprint
      // sign-in: the store key came back read-only from the phone and
      // wiping it threw, after the sign-out was already logged.
      final rig = await SessionRig.create();
      final c = await withPin(rig);
      await ctl(c).enableBiometric(
        confirmPin: goodPin,
      );
      final id = (state(c) as SessionUnlocked).account.id;
      await ctl(c).lock();
      await ctl(c).unlockWithBiometric(accountId: id);
      expect(state(c), isA<SessionUnlocked>());
      final key = (state(c) as SessionUnlocked).storeKey;
      final store = (state(c) as SessionUnlocked).deviceStore;
      await ctl(c).lock();
      expect(state(c), isA<SessionLocked>());
      expect(key.every((b) => b == 0), isTrue, reason: 'key wiped');
      await ctl(c).unlock(accountId: id, pin: goodPin);
      expect(state(c), isA<SessionUnlocked>());
      expect(
        identical((state(c) as SessionUnlocked).deviceStore, store),
        isFalse,
      );
    });

    test('the PIN still signs in when it is on', () async {
      final rig = await SessionRig.create();
      final c = await withPin(rig);
      await ctl(c).enableBiometric(
        confirmPin: goodPin,
      );
      final id = (state(c) as SessionUnlocked).account.id;
      await ctl(c).lock();
      await ctl(c).unlock(accountId: id, pin: goodPin);
      expect(state(c), isA<SessionUnlocked>());
    });

    test('turned off, the biometric copy of the key is gone', () async {
      final rig = await SessionRig.create();
      final c = await withPin(rig);
      await ctl(c).enableBiometric(
        confirmPin: goodPin,
      );
      final id = (state(c) as SessionUnlocked).account.id;
      await ctl(c).disableBiometric();
      expect(rig.vault.secrets.containsKey('biometric-$id'), isFalse);
      expect((state(c) as SessionUnlocked).account.biometric, isFalse);
    });

    test('dismissing the prompt with no wrong tries says nothing', () async {
      final rig = await SessionRig.create();
      final c = await withPin(rig);
      await ctl(c).enableBiometric(
        confirmPin: goodPin,
      );
      final id = (state(c) as SessionUnlocked).account.id;
      await ctl(c).lock();
      rig.vault.nextFailure = const VaultCancelled();
      await ctl(c).unlockWithBiometric(accountId: id);
      final locked = state(c) as SessionLocked;
      expect(locked.message, isNull);
      expect(locked.accounts.single.biometricFailures, 0);
    });

    test(
      'wrong fingerprints are counted across prompts and recorded',
      () async {
        final rig = await SessionRig.create();
        final c = await withPin(rig);
        await ctl(c).enableBiometric(
          confirmPin: goodPin,
        );
        final id = (state(c) as SessionUnlocked).account.id;
        await ctl(c).lock();
        rig.vault
          ..unmatched = 3
          ..nextFailure = const VaultCancelled();
        await ctl(c).unlockWithBiometric(accountId: id);
        var locked = state(c) as SessionLocked;
        expect(locked.accounts.single.biometricFailures, 3);
        expect((locked.message! as WrongBiometric).left, 2);
        // Two more: five in all, so the PIN is needed.
        rig.vault
          ..unmatched = 2
          ..nextFailure = const VaultCancelled();
        await ctl(c).unlockWithBiometric(accountId: id);
        locked = state(c) as SessionLocked;
        expect(locked.message, isA<BiometricTooManyTries>());
        expect(ctl(c).biometricReady(locked.accounts.single), isFalse);
        // The right PIN clears it, and the five wait to be written.
        await ctl(c).unlock(accountId: id, pin: goodPin);
        final s = state(c) as SessionUnlocked;
        expect(s.account.biometricFailures, 0);
        final outcomes = (await signIns(c))
            .where((e) => method(e) == 'biometric')
            .map((e) => e.outcome?.valueString)
            .toList();
        expect(outcomes, ['4', '4', '4', '4', '8']);
      },
    );

    test("the phone's own lockout needs the PIN", () async {
      final rig = await SessionRig.create();
      final c = await withPin(rig);
      await ctl(c).enableBiometric(
        confirmPin: goodPin,
      );
      final id = (state(c) as SessionUnlocked).account.id;
      await ctl(c).lock();
      rig.vault
        ..unmatched = 1
        ..nextFailure = const VaultBiometricLockedOut();
      await ctl(c).unlockWithBiometric(accountId: id);
      final locked = state(c) as SessionLocked;
      expect(locked.message, isA<BiometricTooManyTries>());
      expect(ctl(c).biometricReady(locked.accounts.single), isFalse);
    });

    test('a new fingerprint on the phone turns it off', () async {
      final rig = await SessionRig.create();
      final c = await withPin(rig);
      await ctl(c).enableBiometric(
        confirmPin: goodPin,
      );
      final id = (state(c) as SessionUnlocked).account.id;
      await ctl(c).lock();
      rig.vault.nextFailure = const VaultBiometricChanged();
      await ctl(c).unlockWithBiometric(accountId: id);
      final locked = state(c) as SessionLocked;
      expect(locked.message, isA<BiometricChanged>());
      expect(locked.accounts.single.biometric, isFalse);
      expect(rig.vault.secrets.containsKey('biometric-$id'), isFalse);
    });

    test('adding a second person turns it off for everyone', () async {
      final rig = await SessionRig.create();
      final c = await withPin(rig);
      await ctl(c).enableBiometric(
        confirmPin: goodPin,
      );
      final me = (state(c) as SessionUnlocked).account.id;
      await ctl(c).addAccount(
        confirmPin: goodPin,
        work: clinicianWork,
        name: 'Okello',
        pin: otherPin,
      );
      final accounts = await rig.registry.read();
      expect(accounts.every((a) => !a.biometric), isTrue);
      expect(rig.vault.secrets.containsKey('biometric-$me'), isFalse);
      expect(await ctl(c).biometricOffer(), BiometricOffer.sharedDevice);
    });

    test(
      'a PIN stopped by wrong tries removes the biometric key too',
      () async {
        final rig = await SessionRig.create();
        final c = await withPin(rig);
        await ctl(c).enableBiometric(
          confirmPin: goodPin,
        );
        final id = (state(c) as SessionUnlocked).account.id;
        await ctl(c).lock();
        for (var i = 0; i < SessionController.maxFailures; i++) {
          await ctl(c).unlock(accountId: id, pin: otherPin);
        }
        expect(rig.vault.secrets.containsKey('biometric-$id'), isFalse);
        final locked = state(c) as SessionLocked;
        expect(locked.accounts.single.biometric, isFalse);
        expect(ctl(c).biometricReady(locked.accounts.single), isFalse);
      },
    );

    test(
      'turned off by the organisation after it was on, it is not used',
      () async {
        final rig = await SessionRig.create();
        final c = await withPin(rig);
        await ctl(c).enableBiometric(
          confirmPin: goodPin,
        );
        final id = (state(c) as SessionUnlocked).account.id;
        await ctl(c).lock();
        // The same device, rebuilt with biometrics off.
        final off = rig.container(biometricsAllowed: false);
        await ctl(off).start();
        final locked = state(off) as SessionLocked;
        expect(ctl(off).biometricReady(locked.accounts.single), isFalse);
        await ctl(off).unlockWithBiometric(accountId: id);
        expect(state(off), isA<SessionLocked>());
      },
    );

    // Review of 68f5104, finding 1: the app's cap of 5 must hold across
    // prompts, so each prompt is told how many tries it has left.
    test('each prompt is told how many tries are left', () async {
      final rig = await SessionRig.create();
      final c = await withPin(rig);
      await ctl(c).enableBiometric(
        confirmPin: goodPin,
      );
      final id = (state(c) as SessionUnlocked).account.id;
      await ctl(c).lock();
      rig.vault
        ..unmatched = 4
        ..nextFailure = const VaultCancelled();
      await ctl(c).unlockWithBiometric(accountId: id);
      expect(rig.vault.allowedFailures.last, 5);
      await ctl(c).unlockWithBiometric(accountId: id);
      expect(rig.vault.allowedFailures.last, 1);
    });

    test('unmatched tries before a match are recorded', () async {
      final rig = await SessionRig.create();
      final c = await withPin(rig);
      await ctl(c).enableBiometric(
        confirmPin: goodPin,
      );
      final id = (state(c) as SessionUnlocked).account.id;
      await ctl(c).lock();
      rig.vault.unmatched = 2;
      await ctl(c).unlockWithBiometric(accountId: id);
      expect(state(c), isA<SessionUnlocked>());
      final outcomes = (await signIns(c))
          .where((e) => method(e) == 'biometric')
          .map((e) => e.outcome?.valueString)
          .toList();
      expect(outcomes, ['4', '4', '0']);
    });

    test(
      'unmatched tries are counted when the prompt fails otherwise',
      () async {
        final rig = await SessionRig.create();
        final c = await withPin(rig);
        await ctl(c).enableBiometric(
          confirmPin: goodPin,
        );
        final id = (state(c) as SessionUnlocked).account.id;
        await ctl(c).lock();
        rig.vault
          ..unmatched = 3
          ..nextFailure = const VaultFailure('timeout');
        await ctl(c).unlockWithBiometric(accountId: id);
        expect(
          (state(c) as SessionLocked).accounts.single.biometricFailures,
          3,
        );
      },
    );

    test("the phone's lockout with no tries in the app is recorded", () async {
      final rig = await SessionRig.create();
      final c = await withPin(rig);
      await ctl(c).enableBiometric(
        confirmPin: goodPin,
      );
      final id = (state(c) as SessionUnlocked).account.id;
      await ctl(c).lock();
      rig.vault.nextFailure = const VaultBiometricLockedOut();
      await ctl(c).unlockWithBiometric(accountId: id);
      await ctl(c).unlock(accountId: id, pin: goodPin);
      final outcomes = (await signIns(c))
          .where((e) => method(e) == 'biometric')
          .map((e) => e.outcome?.valueString)
          .toList();
      expect(outcomes, ['8']);
    });

    // Finding 2.
    test('a build with it turned off removes the copy at start', () async {
      final rig = await SessionRig.create();
      final c = await withPin(rig);
      await ctl(c).enableBiometric(
        confirmPin: goodPin,
      );
      final id = (state(c) as SessionUnlocked).account.id;
      await ctl(c).lock();
      final off = rig.container(biometricsAllowed: false);
      await ctl(off).start();
      expect(rig.vault.secrets.containsKey('biometric-$id'), isFalse);
      expect((await rig.registry.read()).single.biometric, isFalse);
      // A later build with it on does not bring it back by itself.
      final on = rig.container();
      await ctl(on).start();
      final locked = state(on) as SessionLocked;
      expect(ctl(on).biometricReady(locked.accounts.single), isFalse);
    });

    // Finding 4.
    test(
      'adding a person in recovery records the fingerprint going off',
      () async {
        final rig = await SessionRig.create();
        final c = rig.container();
        await ctl(c).start();
        await ctl(c).createFirstAccount(
          work: clinicianWork,
          name: 'Achieng',
          pin: goodPin,
        );
        final code = (state(c) as SessionUnlocked).recoveryCode!;
        await ctl(c).recoveryCodeRecorded();
        await ctl(c).enableBiometric(
          confirmPin: goodPin,
        );
        final me = (state(c) as SessionUnlocked).account;
        await ctl(c).lock();
        await ctl(c).recover(code);
        await ctl(c).recoveryAddAccount(
          work: clinicianWork,
          name: 'Okello',
          pin: otherPin,
        );
        expect(rig.vault.secrets.containsKey('biometric-${me.id}'), isFalse);
        await ctl(c).lock();
        await ctl(c).unlock(accountId: me.id, pin: goodPin);
        final s = state(c) as SessionUnlocked;
        final changes = (await s.deviceStore.search(
          resourceType: 'AuditEvent',
          parameters: const {
            'type': ['${SignInAudit.dcm}|110113'],
          },
        )).cast<AuditEvent>();
        final off = changes.where(
          (e) =>
              (e.entity?.first.detail ?? const []).any(
                (d) => (d.valueX as FhirString?)?.valueString == 'biometricOff',
              ) &&
              e.entity?.first.what?.reference?.valueString ==
                  'Practitioner/${me.practitionerId}',
        );
        expect(off, hasLength(1));
      },
    );

    test(
      'the app ended mid-stop with the fingerprint copy left: the '
      'fingerprint is not offered, and the next PIN try finishes the stop',
      () async {
        final rig = await SessionRig.create();
        final c = await withPin(rig);
        await ctl(c).enableBiometric(confirmPin: goodPin);
        final a = (state(c) as SessionUnlocked).account;
        await ctl(c).lock();
        // The tenth wrong try is on disk and the sign-in copy is gone; the
        // app ended before the fingerprint copy went (review of #75).
        await rig.vault.remove(a.signInVaultName);
        await rig.registry.update(
          a.id,
          (x) => x.copyWith(failures: SessionController.maxFailures),
        );
        final again = rig.container();
        await ctl(again).start();
        final now = (await rig.registry.read()).single;
        expect(ctl(again).biometricReady(now), isFalse);
        await ctl(again).unlockWithBiometric(accountId: a.id);
        expect(state(again), isA<SessionLocked>());
        expect((await rig.registry.read()).single.failures, 10);
        await ctl(again).unlock(accountId: a.id, pin: goodPin);
        expect(rig.vault.secrets.containsKey(a.biometricVaultName), isFalse);
        expect((await rig.registry.read()).single.disabled, isTrue);
      },
    );

    // Finding 6.
    test(
      'a PIN found stopped on a later run removes the biometric copy',
      () async {
        final rig = await SessionRig.create();
        final c = await withPin(rig);
        await ctl(c).enableBiometric(
          confirmPin: goodPin,
        );
        final a = (state(c) as SessionUnlocked).account;
        await ctl(c).lock();
        // As if the app died after removing the PIN copies and before the
        // rest. The try that stops a PIN is counted on disk before any
        // copy goes.
        await rig.vault.remove(a.signInVaultName);
        await rig.vault.remove(a.vaultName);
        await rig.registry.update(
          a.id,
          (x) => x.copyWith(failures: SessionController.maxFailures),
        );
        final again = rig.container();
        await ctl(again).start();
        await ctl(again).unlock(accountId: a.id, pin: goodPin);
        expect(rig.vault.secrets.containsKey(a.biometricVaultName), isFalse);
        expect((await rig.registry.read()).single.biometric, isFalse);
      },
    );
  });
}
