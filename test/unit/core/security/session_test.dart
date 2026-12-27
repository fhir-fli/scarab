import 'dart:convert';
import 'dart:typed_data';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:fhirant_db/fhirant_db.dart'
    show FhirAntDb, openStoreFile, openStoreFileRawKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/security/account_registry.dart';
import 'package:scarab/core/security/file_store_opener.dart';
import 'package:scarab/core/security/key_vault.dart';
import 'package:scarab/core/security/pin_wrap.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/shared/providers/store_provider.dart';

import '../../../helpers/helpers.dart';

/// The PIN wrap, checking at each unwrap that the try was already counted
/// on disk.
class _CountCheckingWrap extends PinWrap {
  _CountCheckingWrap(this.rig);

  final SessionRig rig;
  final List<int> countsSeen = [];

  @override
  Future<Uint8List?> unwrap({
    required List<int> wrapped,
    required String pin,
    required List<int> salt,
    required String accountId,
    required KdfParams params,
  }) async {
    final accounts = await rig.registry.read();
    countsSeen.add(accounts.firstWhere((a) => a.id == accountId).failures);
    return super.unwrap(
      wrapped: wrapped,
      pin: pin,
      salt: salt,
      accountId: accountId,
      params: params,
    );
  }
}

/// Riverpod wraps a provider's error in its own exception, so match on
/// the message the provider throws.
final Matcher _nobodySignedIn = throwsA(
  predicate((e) => '$e'.toLowerCase().contains('nobody is signed in')),
);

SessionController _ctl(ProviderContainer c) => c.read(sessionProvider.notifier);

SessionState _state(ProviderContainer c) => c.read(sessionProvider);

Future<ProviderContainer> _withFirstAccount(SessionRig rig) async {
  final c = rig.container();
  await _ctl(c).start();
  await _ctl(c)
      .createFirstAccount(work: clinicianWork, name: 'Achieng', pin: goodPin);
  return c;
}

String _onlyAccountId(ProviderContainer c) =>
    (_state(c) as SessionLocked).accounts.single.id;

void main() {
  group('start', () {
    test('a phone without a screen lock stores nothing', () async {
      final rig = await SessionRig.create(
        vault: MemoryKeyVault(
          statusToReport: const VaultStatus(
            screenLockSet: false,
            securityLevel: VaultSecurityLevel.strongBox,
          ),
        ),
      );
      final c = rig.container();
      await _ctl(c).start();
      expect(_state(c), isA<SessionUnavailable>());
      expect(
        () => _ctl(c).createFirstAccount(
          work: clinicianWork,
          name: 'Achieng',
          pin: goodPin,
        ),
        throwsStateError,
      );
      expect(rig.storeFile.existsSync(), isFalse);
    });

    test('a key held only in software is refused', () async {
      final rig = await SessionRig.create(
        vault: MemoryKeyVault(
          statusToReport: const VaultStatus(
            screenLockSet: true,
            securityLevel: VaultSecurityLevel.software,
          ),
        ),
      );
      final c = rig.container();
      await _ctl(c).start();
      expect(_state(c), isA<SessionUnavailable>());
    });

    test('a new device asks for its first account', () async {
      final rig = await SessionRig.create();
      final c = rig.container();
      await _ctl(c).start();
      expect(_state(c), isA<SessionNeedsFirstAccount>());
    });

    test(
      'a new device starts making its hardware keys as first setup '
      'shows, so setup does not wait for them after the second PIN',
      () async {
        final rig = await SessionRig.create();
        final c = rig.container();
        await _ctl(c).start();
        expect(_state(c), isA<SessionNeedsFirstAccount>());
        expect(rig.vault.prepares, 1);
        expect(rig.vault.screenLockPairMade, isTrue);
      },
    );

    test('a device that already has people makes no keys at start', () async {
      final rig = await SessionRig.create();
      final c = rig.container();
      await _ctl(c).start();
      await _ctl(c).createFirstAccount(
        work: clinicianWork,
        name: 'Achieng',
        pin: goodPin,
      );
      final fresh = rig.container();
      await _ctl(fresh).start();
      expect(_state(fresh), isA<SessionLocked>());
      expect(rig.vault.prepares, 1);
    });

    test('a phone the vault cannot be used on makes no keys', () async {
      final rig = await SessionRig.create(
        vault: MemoryKeyVault(
          statusToReport: const VaultStatus(
            screenLockSet: false,
            securityLevel: VaultSecurityLevel.strongBox,
          ),
        ),
      );
      final c = rig.container();
      await _ctl(c).start();
      expect(_state(c), isA<SessionUnavailable>());
      expect(rig.vault.prepares, 0);
    });

    test('keys that fail to be made early still leave first setup working: '
        'the first store makes them', () async {
      final rig = await SessionRig.create(vault: _FailingPrepareVault());
      final c = rig.container();
      await _ctl(c).start();
      expect(_state(c), isA<SessionNeedsFirstAccount>());
      expect(rig.vault.screenLockPairMade, isFalse);
      await _ctl(c).createFirstAccount(
        work: clinicianWork,
        name: 'Achieng',
        pin: goodPin,
      );
      expect(rig.vault.screenLockPairMade, isTrue);
      expect(_state(c), isNot(isA<SessionNeedsFirstAccount>()));
    });
  });

  group('first account', () {
    test('a common PIN is refused and nothing is made', () async {
      final rig = await SessionRig.create();
      final c = rig.container();
      await _ctl(c).start();
      await expectLater(
        _ctl(c).createFirstAccount(
          work: clinicianWork,
          name: 'Achieng',
          pin: '123456',
        ),
        throwsArgumentError,
      );
      expect(rig.storeFile.existsSync(), isFalse);
      expect(rig.accountsFile.existsSync(), isFalse);
      expect(rig.vault.secrets, isEmpty);
    });

    test('signs the person in, with their Practitioner in the store', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final s = _state(c) as SessionUnlocked;
      expect(s.account.name, 'Achieng');
      final p = await s.deviceStore.read(
        resourceType: 'Practitioner',
        id: s.account.practitionerId,
      );
      expect((p! as Practitioner).name!.single.text!.valueString, 'Achieng');
      expect(await rig.registry.read(), hasLength(1));
    });

    test(
      'the vault holds the key locked under the PIN, never the key itself',
      () async {
        final rig = await SessionRig.create();
        final c = await _withFirstAccount(rig);
        final s = _state(c) as SessionUnlocked;
        final held = rig.vault.secrets[s.account.vaultName]!;
        expect(held, isNot(equals(s.storeKey)));
        expect(
          base64Encode(held).contains(base64Encode(s.storeKey)),
          isFalse,
        );
        expect(rig.accountsFile.readAsStringSync(), isNot(contains(goodPin)));
      },
    );

    test('a failed vault write leaves no store behind', () async {
      final rig = await SessionRig.create();
      final c = rig.container();
      await _ctl(c).start();
      // Setting up shows no prompt, so the write cannot be cancelled; it
      // can be refused.
      rig.vault.nextPutFailure = const VaultFailure('disk full');
      await expectLater(
        _ctl(c).createFirstAccount(
          work: clinicianWork,
          name: 'Achieng',
          pin: goodPin,
        ),
        throwsA(isA<VaultFailure>()),
      );
      expect(rig.storeFile.existsSync(), isFalse);
      expect(rig.accountsFile.existsSync(), isFalse);
      expect(_state(c), isA<SessionNeedsFirstAccount>());
    });
  });

  group('the store at rest', () {
    test('is not a readable SQLite file', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      await _ctl(c).lock();
      final head = rig.storeFile.readAsBytesSync().sublist(0, 16);
      expect(
        ascii.decode(head, allowInvalid: true),
        isNot('SQLite format 3\x00'),
      );
    });

    test('will not open under another key', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      await _ctl(c).lock();
      await expectLater(
        FileStoreOpener(
          rig.storeFile,
        ).open(Uint8List.fromList(List.filled(32, 7))),
        _notADatabase,
      );
    });

    // The store key is used as its own 32 bytes, with no key derivation
    // (DeviceStore.openFile). Opened here by fhirant's raw-key opener, not
    // Scarab's: the store opens under the bytes raw, and not under the same
    // bytes as a passphrase (base64url or hex), which SQLCipher would
    // stretch into another key.
    test(
      'opens under the store key itself, not a passphrase made of it',
      () async {
        final rig = await SessionRig.create();
        final c = await _withFirstAccount(rig);
        final key = Uint8List.fromList((_state(c) as SessionUnlocked).storeKey);
        await _ctl(c).lock();

        final raw = FhirAntDb(openStoreFileRawKey(rig.storeFile, key));
        addTearDown(raw.close);
        await raw.initialize();
        await raw.close();

        final hex = key.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
        for (final passphrase in [base64Url.encode(key), hex]) {
          final db = FhirAntDb(openStoreFile(rig.storeFile, passphrase));
          addTearDown(db.close);
          await expectLater(db.initialize(), _notADatabase);
          await db.close();
        }
      },
    );

    test('opens again under the PIN, with what was written', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final first = _state(c) as SessionUnlocked;
      await first.deviceStore.create(Patient(id: 'p1'.toFhirId));
      final id = first.account.id;
      await _ctl(c).lock();

      await _ctl(c).unlock(accountId: id, pin: goodPin);
      final again = _state(c) as SessionUnlocked;
      expect(
        await again.deviceStore.read(resourceType: 'Patient', id: 'p1'),
        isNotNull,
      );
    });
  });

  group('wrong PINs', () {
    test(
      'a wrong PIN keeps the lock and says how many tries are left',
      () async {
        final rig = await SessionRig.create();
        final c = await _withFirstAccount(rig);
        await _ctl(c).lock();
        final id = _onlyAccountId(c);

        await _ctl(c).unlock(accountId: id, pin: otherPin);
        final s = _state(c) as SessionLocked;
        expect(englishText(s.message), 'Wrong PIN. 9 tries left.');
        expect((await rig.registry.read()).single.failures, 1);
      },
    );

    test('each try is counted on disk before the PIN is tested', () async {
      final rig = await SessionRig.create();
      final wrap = _CountCheckingWrap(rig);
      final c = rig.container(pinWrap: wrap);
      await _ctl(c).start();
      await _ctl(
        c,
      ).createFirstAccount(work: clinicianWork, name: 'Achieng', pin: goodPin);
      await _ctl(c).lock();
      final id = _onlyAccountId(c);

      await _ctl(c).unlock(accountId: id, pin: otherPin);
      await _ctl(c).unlock(accountId: id, pin: goodPin);
      expect(wrap.countsSeen, [1, 2]);
      expect((await rig.registry.read()).single.failures, 0);
    });

    test('a right PIN sets the count back to zero', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      await _ctl(c).lock();
      final id = _onlyAccountId(c);
      for (var i = 0; i < 9; i++) {
        await _ctl(c).unlock(accountId: id, pin: otherPin);
      }
      await _ctl(c).unlock(accountId: id, pin: goodPin);
      expect(_state(c), isA<SessionUnlocked>());
      expect((await rig.registry.read()).single.failures, 0);
    });

    test(
      'the tenth wrong PIN stops the PIN, even the right one after',
      () async {
        final rig = await SessionRig.create();
        final c = await _withFirstAccount(rig);
        await _ctl(c).lock();
        final id = _onlyAccountId(c);
        for (var i = 0; i < 9; i++) {
          await _ctl(c).unlock(accountId: id, pin: otherPin);
          expect((await rig.registry.read()).single.disabled, isFalse);
        }
        await _ctl(c).unlock(accountId: id, pin: otherPin);
        final account = (await rig.registry.read()).single;
        expect(account.disabled, isTrue);
        // The PIN's locked key is gone; only the recovery code's copy is left.
        expect(rig.vault.secrets.keys, [RecoveryRecord.vaultName]);

        await _ctl(c).unlock(accountId: id, pin: goodPin);
        expect(_state(c), isA<SessionLocked>());
        expect(
          englishText((_state(c) as SessionLocked).message),
          contains('stopped working'),
        );
      },
    );

    test(
      'resetting the count in the account list does not bring it back',
      () async {
        final rig = await SessionRig.create();
        final c = await _withFirstAccount(rig);
        await _ctl(c).lock();
        final id = _onlyAccountId(c);
        for (var i = 0; i < 10; i++) {
          await _ctl(c).unlock(accountId: id, pin: otherPin);
        }
        final edited = (await rig.registry.read())
            .map((a) => a.copyWith(failures: 0, disabled: false))
            .toList();
        await rig.registry.write(edited);

        final fresh = rig.container();
        await _ctl(fresh).start();
        await _ctl(fresh).unlock(accountId: id, pin: goodPin);
        // Still locked: the PIN's key went at the stop, and nothing in the
        // list brings it back. With the count reset the phone cannot tell
        // this from a key lost another way, so it says the key is missing
        // (PinKeyMissing) and leaves the list as it found it.
        expect(_state(fresh), isA<SessionLocked>());
        expect(
          (_state(fresh) as SessionLocked).message,
          isA<PinKeyMissing>(),
        );
        expect(rig.vault.secrets.keys, [RecoveryRecord.vaultName]);
      },
    );

    test('dismissing the phone screen lock is not a wrong PIN', () async {
      // The everyday sign-in no longer asks for it (step_up_test.dart); the
      // checks before the biggest actions do.
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      rig.vault.nextFailure = const VaultCancelled();
      await expectLater(
        _ctl(c).changeOwnPin('402913', confirmPin: goodPin),
        throwsA(isA<StepUpFailed>()),
      );
      expect(_state(c), isA<SessionUnlocked>());
      expect((await rig.registry.read()).single.failures, 0);
    });

    test('a removed phone screen lock is reported, not counted', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      await _ctl(c).lock();
      final id = _onlyAccountId(c);
      rig.vault.nextFailure = const VaultKeyInvalidated();
      await _ctl(c).unlock(accountId: id, pin: goodPin);
      expect(
        englishText((_state(c) as SessionLocked).message),
        contains('removed or reset'),
      );
      expect((await rig.registry.read()).single.failures, 0);
    });

    test(
      'a vault failure is reported, not counted, and not left hanging',
      () async {
        final rig = await SessionRig.create();
        final c = await _withFirstAccount(rig);
        await _ctl(c).lock();
        final id = _onlyAccountId(c);
        rig.vault.nextFailure = const VaultFailure('keystore busy');
        await _ctl(c).unlock(accountId: id, pin: goodPin);
        expect(
          englishText((_state(c) as SessionLocked).message),
          "The phone's key store failed: keystore busy",
        );
        expect((await rig.registry.read()).single.failures, 0);
      },
    );
  });

  group('colleagues', () {
    test('a colleague added by someone signed in can sign in', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final okello = await _ctl(c).addAccount(
        confirmPin: goodPin,
        work: clinicianWork,
        name: 'Okello',
        pin: otherPin,
      );
      await _ctl(c).lock();
      await _ctl(c).unlock(accountId: okello.id, pin: otherPin);
      final s = _state(c) as SessionUnlocked;
      expect(s.account.name, 'Okello');
      expect(s.account.practitionerId, isNot(okello.id));
    });

    test("one person's PIN does not open another's account", () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final okello = await _ctl(c).addAccount(
        confirmPin: goodPin,
        work: clinicianWork,
        name: 'Okello',
        pin: otherPin,
      );
      await _ctl(c).lock();
      await _ctl(c).unlock(accountId: okello.id, pin: goodPin);
      expect(_state(c), isA<SessionLocked>());
    });

    test('nobody can add a person while the app is locked', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      await _ctl(c).lock();
      expect(
        () => _ctl(c).addAccount(
          confirmPin: goodPin,
          work: clinicianWork,
          name: 'Okello',
          pin: otherPin,
        ),
        throwsStateError,
      );
    });

    test('a colleague sets a new PIN for a stopped account', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final achieng = (_state(c) as SessionUnlocked).account;
      final okello = await _ctl(c).addAccount(
        confirmPin: goodPin,
        work: clinicianWork,
        name: 'Okello',
        pin: otherPin,
      );
      // Only someone who can add people resets a PIN (Grey, 2026-11-25).
      await _ctl(c).setRoles(
        okello.id,
        roles: okello.roles,
        addsPeople: true,
        confirmPin: goodPin,
      );
      await _ctl(c).lock();
      for (var i = 0; i < 10; i++) {
        await _ctl(c).unlock(accountId: achieng.id, pin: '111111');
      }
      expect(
        (await rig.registry.read())
            .firstWhere((a) => a.id == achieng.id)
            .disabled,
        isTrue,
      );

      await _ctl(c).unlock(accountId: okello.id, pin: otherPin);
      await _ctl(
        c,
      ).resetPin(confirmPin: otherPin, accountId: achieng.id, newPin: '402913');
      await _ctl(c).lock();

      await _ctl(c).unlock(accountId: achieng.id, pin: goodPin);
      expect(_state(c), isA<SessionLocked>());
      await _ctl(c).unlock(accountId: achieng.id, pin: '402913');
      expect((_state(c) as SessionUnlocked).account.name, 'Achieng');
      expect((_state(c) as SessionUnlocked).account.mustChangePin, isTrue);
    });
  });

  group('time limits', () {
    test('locks after 15 minutes without a touch', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      // The first recovery code written down: no limit locks while it
      // is on screen (checkLimits).
      await _ctl(c).recoveryCodeRecorded();
      rig.clock.advance(const Duration(minutes: 14, seconds: 59));
      await _ctl(c).checkLimits();
      expect(_state(c), isA<SessionUnlocked>());
      rig.clock.advance(const Duration(seconds: 1));
      await _ctl(c).checkLimits();
      expect(
        englishText((_state(c) as SessionLocked).message),
        'Locked after 15 minutes without use.',
      );
    });

    test('a touch restarts the 15 minutes', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      // The first recovery code written down: no limit locks while it
      // is on screen (checkLimits).
      await _ctl(c).recoveryCodeRecorded();
      rig.clock.advance(const Duration(minutes: 10));
      _ctl(c).touch();
      rig.clock.advance(const Duration(minutes: 10));
      await _ctl(c).checkLimits();
      expect(_state(c), isA<SessionUnlocked>());
      rig.clock.advance(const Duration(minutes: 5));
      await _ctl(c).checkLimits();
      expect(_state(c), isA<SessionLocked>());
    });

    test('asks for the PIN again after 12 hours however busy', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      // The first recovery code written down: no limit locks while it
      // is on screen (checkLimits).
      await _ctl(c).recoveryCodeRecorded();
      for (var m = 10; m < 12 * 60; m += 10) {
        rig.clock.advance(const Duration(minutes: 10));
        _ctl(c).touch();
        await _ctl(c).checkLimits();
        expect(_state(c), isA<SessionUnlocked>(), reason: 'at $m minutes');
      }
      rig.clock.advance(const Duration(minutes: 10));
      _ctl(c).touch();
      await _ctl(c).checkLimits();
      expect(
        englishText((_state(c) as SessionLocked).message),
        'Signed out after 12 hours. Sign in again.',
      );
    });
  });

  group('locking', () {
    test('forgets the key and closes the store', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final s = _state(c) as SessionUnlocked;
      await _ctl(c).lock();
      expect(s.storeKey.every((b) => b == 0), isTrue);
      await expectLater(
        s.deviceStore.read(resourceType: 'Patient', id: 'p1'),
        throwsA(anything),
      );
    });

    test('takes the store away from every screen', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      expect(c.read(fhirStoreProvider), isNotNull);
      await _ctl(c).lock();
      expect(() => c.read(fhirStoreProvider), _nobodySignedIn);
      expect(() => c.read(currentPractitionerIdProvider), _nobodySignedIn);
    });
  });
}

/// SQLite's answer to a wrong key: the file reads as no database
/// (SQLITE_NOTADB, "file is not a database"), and not some other error.
final Matcher _notADatabase = throwsA(
  predicate<Object>(
    (e) => e.toString().contains('file is not a database'),
    'fails as "file is not a database"',
  ),
);

/// A vault whose early key-making fails, as on a phone whose security chip
/// refuses it; stores still work and make the key pair themselves.
class _FailingPrepareVault extends MemoryKeyVault {
  @override
  Future<void> prepare() async {
    prepares++;
    throw const VaultFailure('keystore busy');
  }
}
