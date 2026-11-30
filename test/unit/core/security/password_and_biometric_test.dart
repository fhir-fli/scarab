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
    await ctl(c).createFirstAccount(name: 'Achieng', pin: goodPin);
    return c;
  }

  /// Sign-in attempts (not sign-outs), in the order they were saved.
  Future<List<AuditEvent>> signIns(ProviderContainer c) async {
    final s = state(c) as SessionUnlocked;
    final events =
        (await s.store.search(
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
      await ctl(c).changeOwnPin(password, kind: SecretKind.password);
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
      await expectLater(ctl(c).enableBiometric(), throwsStateError);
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
      await ctl(c).enableBiometric();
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

    test('the PIN still signs in when it is on', () async {
      final rig = await SessionRig.create();
      final c = await withPin(rig);
      await ctl(c).enableBiometric();
      final id = (state(c) as SessionUnlocked).account.id;
      await ctl(c).lock();
      await ctl(c).unlock(accountId: id, pin: goodPin);
      expect(state(c), isA<SessionUnlocked>());
    });

    test('turned off, the biometric copy of the key is gone', () async {
      final rig = await SessionRig.create();
      final c = await withPin(rig);
      await ctl(c).enableBiometric();
      final id = (state(c) as SessionUnlocked).account.id;
      await ctl(c).disableBiometric();
      expect(rig.vault.secrets.containsKey('biometric-$id'), isFalse);
      expect((state(c) as SessionUnlocked).account.biometric, isFalse);
    });

    test('dismissing the prompt with no wrong tries says nothing', () async {
      final rig = await SessionRig.create();
      final c = await withPin(rig);
      await ctl(c).enableBiometric();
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
        await ctl(c).enableBiometric();
        final id = (state(c) as SessionUnlocked).account.id;
        await ctl(c).lock();
        rig.vault.nextFailure = const VaultCancelled(failures: 3);
        await ctl(c).unlockWithBiometric(accountId: id);
        var locked = state(c) as SessionLocked;
        expect(locked.accounts.single.biometricFailures, 3);
        expect((locked.message! as WrongBiometric).left, 2);
        // Two more: five in all, so the PIN is needed.
        rig.vault.nextFailure = const VaultCancelled(failures: 2);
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
      await ctl(c).enableBiometric();
      final id = (state(c) as SessionUnlocked).account.id;
      await ctl(c).lock();
      rig.vault.nextFailure = const VaultBiometricLockedOut(failures: 1);
      await ctl(c).unlockWithBiometric(accountId: id);
      final locked = state(c) as SessionLocked;
      expect(locked.message, isA<BiometricTooManyTries>());
      expect(ctl(c).biometricReady(locked.accounts.single), isFalse);
    });

    test('a new fingerprint on the phone turns it off', () async {
      final rig = await SessionRig.create();
      final c = await withPin(rig);
      await ctl(c).enableBiometric();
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
      await ctl(c).enableBiometric();
      final me = (state(c) as SessionUnlocked).account.id;
      await ctl(c).addAccount(name: 'Okello', pin: otherPin);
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
        await ctl(c).enableBiometric();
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
        await ctl(c).enableBiometric();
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
  });
}
