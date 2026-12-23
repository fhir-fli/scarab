import 'dart:convert';
import 'dart:typed_data';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/security/account_registry.dart';
import 'package:scarab/core/security/key_vault.dart';
import 'package:scarab/core/security/pin_wrap.dart';
import 'package:scarab/core/security/recovery_audit.dart';
import 'package:scarab/core/security/recovery_code.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/security/sign_in_audit.dart';

import '../../../helpers/helpers.dart';

/// Checks at each unwrap of the recovery copy that the try was already
/// counted on disk.
class _RecoveryCountCheckingWrap extends PinWrap {
  _RecoveryCountCheckingWrap(this.rig);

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
    if (accountId == RecoveryRecord.vaultName) {
      countsSeen.add((await rig.registry.readRecovery())!.failures);
    }
    return super.unwrap(
      wrapped: wrapped,
      pin: pin,
      salt: salt,
      accountId: accountId,
      params: params,
    );
  }
}

SessionController _ctl(ProviderContainer c) => c.read(sessionProvider.notifier);

SessionState _state(ProviderContainer c) => c.read(sessionProvider);

/// A device with Achieng's account; returns the container (locked) and the
/// recovery code shown at setup.
Future<(ProviderContainer, String)> _setUp(
  SessionRig rig, {
  PinWrap pinWrap = const PinWrap(),
}) async {
  final c = rig.container(pinWrap: pinWrap);
  await _ctl(c).start();
  await _ctl(c)
      .createFirstAccount(work: clinicianWork, name: 'Achieng', pin: goodPin);
  final code = (_state(c) as SessionUnlocked).recoveryCode!;
  await _ctl(c).recoveryCodeRecorded();
  await _ctl(c).lock();
  return (c, code);
}

/// Ten wrong PINs for the only account, so nobody can sign in.
Future<String> _lockOut(ProviderContainer c) async {
  final id = (_state(c) as SessionLocked).accounts.single.id;
  for (var i = 0; i < SessionController.maxFailures; i++) {
    await _ctl(c).unlock(accountId: id, pin: otherPin);
  }
  return id;
}

/// Uses [code], writes down the new one, returns it.
Future<String> _recover(ProviderContainer c, String code) async {
  await _ctl(c).recover(code);
  final s = _state(c) as SessionRecovering;
  final newCode = s.recoveryCode!;
  await _ctl(c).recoveryCodeRecorded();
  return newCode;
}

/// What the notice says happened, and to whom: read from its codes.
(RecoveryNoticeKind, String?) _notice(AuditEvent n) {
  final r = RecoveryAudit.notice(n);
  return (r.kind, r.name);
}

void main() {
  group('the code', () {
    test('is 24 base32 characters, 120 bits, each one new', () {
      final codes = {for (var i = 0; i < 200; i++) RecoveryCode.generate()};
      expect(codes, hasLength(200));
      for (final c in codes) {
        expect(c, matches(RegExp(r'^[A-Z2-7]{24}$')));
      }
      // 5 bits a character: at least the 64 NIST SP 800-63B-4 §4.2.1.1 asks.
      expect(RecoveryCode.length * 5, greaterThanOrEqualTo(64));
    });

    test('is read back as typed: case, spaces, dashes, 0/1/8', () {
      const code = 'OIBA234567ABCDEFGHIJKLMN';
      expect(RecoveryCode.normalize(RecoveryCode.format(code)), code);
      expect(
        RecoveryCode.normalize('01ba 2345-67ab cdef ghij klmn'),
        code,
      );
      expect(RecoveryCode.normalize('ABC'), isNull);
      expect(RecoveryCode.normalize('${code.substring(1)}9'), isNull);
    });

    test('is shown in groups of four', () {
      expect(
        RecoveryCode.format('ABCDEFGHIJKLMNOPQRSTUVWX'),
        'ABCD-EFGH-IJKL-MNOP-QRST-UVWX',
      );
    });
  });

  group('setup', () {
    test('the first account comes with a code, shown once', () async {
      final rig = await SessionRig.create();
      final c = rig.container();
      await _ctl(c).start();
      await _ctl(
        c,
      ).createFirstAccount(work: clinicianWork, name: 'Achieng', pin: goodPin);
      final s = _state(c) as SessionUnlocked;
      expect(RecoveryCode.normalize(s.recoveryCode!), s.recoveryCode);
      expect(rig.vault.secrets.keys, contains(RecoveryRecord.vaultName));
      expect(await rig.registry.readRecovery(), isNotNull);

      expect((await rig.registry.readRecovery())!.recorded, isFalse);
      await _ctl(c).recoveryCodeRecorded();
      expect((_state(c) as SessionUnlocked).recoveryCode, isNull);
      expect((await rig.registry.readRecovery())!.recorded, isTrue);
    });

    test('a code shown but never confirmed is marked so', () async {
      final rig = await SessionRig.create();
      final (c, _) = await _setUp(rig);
      final id = (_state(c) as SessionLocked).accounts.single.id;
      await _ctl(c).unlock(accountId: id, pin: goodPin);
      await _ctl(c).replaceRecoveryCode(
        confirmPin: goodPin,
      );
      // The app closes here, with the new code on screen.
      await _ctl(c).lock();
      expect((await rig.registry.readRecovery())!.recorded, isFalse);
    });

    test(
      'a new code on screen is not locked away; once typed back it is',
      () async {
        final rig = await SessionRig.create();
        final c = rig.container();
        await _ctl(c).start();
        await _ctl(c).createFirstAccount(
          work: clinicianWork,
          name: 'Achieng',
          pin: goodPin,
        );
        // The phone's screen times out while the code is copied out.
        await _ctl(c).lockInBackground();
        expect((_state(c) as SessionUnlocked).recoveryCode, isNotNull);
        await _ctl(c).cameToForeground();
        await _ctl(c).recoveryCodeRecorded();
        await _ctl(c).lockInBackground();
        expect(_state(c), isA<SessionLocked>());
      },
    );

    test('a replacement code is not locked away while it is made', () async {
      final rig = await SessionRig.create();
      final (c, _) = await _setUp(rig);
      final id = (_state(c) as SessionLocked).accounts.single.id;
      await _ctl(c).unlock(accountId: id, pin: goodPin);
      final replacing = _ctl(c).replaceRecoveryCode(
        confirmPin: goodPin,
      );
      await _ctl(c).lockInBackground();
      await replacing;
      expect((_state(c) as SessionUnlocked).recoveryCode, isNotNull);
      await _ctl(c).recoveryCodeRecorded();
      await _ctl(c).lockInBackground();
      expect(_state(c), isA<SessionLocked>());
    });

    test('the code is never stored, and its copy is not the key', () async {
      final rig = await SessionRig.create();
      final c = rig.container();
      await _ctl(c).start();
      await _ctl(
        c,
      ).createFirstAccount(work: clinicianWork, name: 'Achieng', pin: goodPin);
      final s = _state(c) as SessionUnlocked;
      final held = rig.vault.secrets[RecoveryRecord.vaultName]!;
      expect(held, isNot(equals(s.storeKey)));
      expect(
        base64Encode(held).contains(base64Encode(s.storeKey)),
        isFalse,
      );
      expect(
        rig.accountsFile.readAsStringSync(),
        isNot(contains(s.recoveryCode)),
      );
    });
  });

  group('using the code', () {
    test('opens recovery when nobody can sign in', () async {
      final rig = await SessionRig.create();
      final (c, code) = await _setUp(rig);
      await _lockOut(c);
      await _ctl(c).recover(RecoveryCode.format(code).toLowerCase());
      expect(_state(c), isA<SessionRecovering>());
    });

    test('put in the background before the new code is written down, it '
        'stays on screen', () async {
      final rig = await SessionRig.create();
      final (c, code) = await _setUp(rig);
      await _lockOut(c);
      final opening = _ctl(c).recover(code);
      await _ctl(c).lockInBackground();
      await opening;
      expect((_state(c) as SessionRecovering).recoveryCode, isNotNull);
      await _ctl(c).lockInBackground();
      expect((_state(c) as SessionRecovering).recoveryCode, isNotNull);
      await _ctl(c).recoveryCodeRecorded();
      await _ctl(c).lockInBackground();
      expect(_state(c), isA<SessionLocked>());
    });

    test('is single use: a new code replaces it at once', () async {
      final rig = await SessionRig.create();
      final (c, code) = await _setUp(rig);
      final newCode = await _recover(c, code);
      expect(newCode, isNot(code));
      await _ctl(c).lock();

      await _ctl(c).recover(code);
      expect(
        englishText((_state(c) as SessionLocked).message),
        startsWith('Wrong'),
      );
      await _ctl(c).recover(newCode);
      expect(_state(c), isA<SessionRecovering>());
    });

    test('a wrong code is counted on disk before it is tried', () async {
      final rig = await SessionRig.create();
      final wrap = _RecoveryCountCheckingWrap(rig);
      final (c, code) = await _setUp(rig, pinWrap: wrap);
      await _ctl(c).recover(RecoveryCode.generate());
      expect(
        englishText((_state(c) as SessionLocked).message),
        'Wrong recovery code. 9 tries left.',
      );
      await _ctl(c).recover(code);
      expect(wrap.countsSeen, [1, 2]);
    });

    test('something that cannot be a code is not counted', () async {
      final rig = await SessionRig.create();
      final (c, _) = await _setUp(rig);
      await _ctl(c).recover('12345');
      expect(
        englishText((_state(c) as SessionLocked).message),
        'A recovery code has 24 letters and digits.',
      );
      expect((await rig.registry.readRecovery())!.failures, 0);
    });

    test('ten wrong codes stop it for good, even the right one', () async {
      final rig = await SessionRig.create();
      final (c, code) = await _setUp(rig);
      for (var i = 0; i < 9; i++) {
        await _ctl(c).recover(RecoveryCode.generate());
        expect((await rig.registry.readRecovery())!.disabled, isFalse);
      }
      await _ctl(c).recover(RecoveryCode.generate());
      expect((await rig.registry.readRecovery())!.disabled, isTrue);
      expect(rig.vault.secrets.keys, isNot(contains(RecoveryRecord.vaultName)));

      await _ctl(c).recover(code);
      expect(_state(c), isA<SessionLocked>());
      expect(
        englishText((_state(c) as SessionLocked).message),
        contains('stopped'),
      );
    });

    test('a device with no recovery code record says it has none', () async {
      final rig = await SessionRig.create();
      final (c, code) = await _setUp(rig);
      await rig.registry.writeRecovery(null);
      await _ctl(c).recover(code);
      expect(
        englishText((_state(c) as SessionLocked).message),
        'This device has no recovery code.',
      );
    });

    test('its key missing with no wrong codes: says so, and changes '
        'nothing (review of #75)', () async {
      final rig = await SessionRig.create();
      final (c, code) = await _setUp(rig);
      await rig.vault.remove(RecoveryRecord.vaultName);
      for (var i = 0; i < 2; i++) {
        await _ctl(c).recover(code);
        expect(
          (_state(c) as SessionLocked).message,
          isA<RecoveryKeyMissing>(),
        );
        expect(
          englishText((_state(c) as SessionLocked).message),
          startsWith('This phone can no longer check the recovery code.'),
        );
      }
      final record = (await rig.registry.readRecovery())!;
      expect(record.disabled, isFalse);
      expect(record.failures, 0);
    });

    test('a dismissed screen-lock prompt is not a wrong code', () async {
      final rig = await SessionRig.create();
      final (c, code) = await _setUp(rig);
      rig.vault.nextFailure = const VaultCancelled();
      await _ctl(c).recover(code);
      expect(_state(c), isA<SessionLocked>());
      expect((await rig.registry.readRecovery())!.failures, 0);
    });
  });

  group('the recovery session', () {
    test('sets a new PIN for a stopped account, which then signs in', () async {
      final rig = await SessionRig.create();
      final (c, code) = await _setUp(rig);
      final id = await _lockOut(c);
      await _recover(c, code);
      await _ctl(c).recoverySetPin(accountId: id, newPin: otherPin);
      await _ctl(c).lock();

      await _ctl(c).unlock(accountId: id, pin: otherPin);
      expect(_state(c), isA<SessionUnlocked>());
    });

    test('adds a person, who can add people whatever their work says, and can '
        'sign in', () async {
      final rig = await SessionRig.create();
      final (c, code) = await _setUp(rig);
      await _recover(c, code);
      await _ctl(
        c,
      ).recoveryAddAccount(work: clinicianWork, name: 'Okello', pin: otherPin);
      await _ctl(c).lock();

      final okello = (_state(c) as SessionLocked).accounts.firstWhere(
        (a) => a.name == 'Okello',
      );
      // Only someone who can add people may use the recovery session, so
      // whoever it adds is
      // one (Grey 2026-11-25); their roles are kept.
      expect(okello.addsPeople, isTrue);
      expect(okello.roles, clinicianWork.roles);
      await _ctl(c).unlock(accountId: okello.id, pin: otherPin);
      expect(_state(c), isA<SessionUnlocked>());
    });

    test('can do nothing a signed-in person does, and the reverse', () async {
      final rig = await SessionRig.create();
      final (c, code) = await _setUp(rig);
      final id = (_state(c) as SessionLocked).accounts.single.id;
      await _recover(c, code);
      expect(
        () =>
            _ctl(c)
                .resetPin(confirmPin: goodPin, accountId: id, newPin: otherPin),
        throwsStateError,
      );
      expect(
        () => _ctl(c).addAccount(
          confirmPin: goodPin,
          work: clinicianWork,
          name: 'Okello',
          pin: otherPin,
        ),
        throwsStateError,
      );
      expect(
        () => _ctl(c).replaceRecoveryCode(confirmPin: goodPin),
        throwsStateError,
      );
      await _ctl(c).lock();

      await _ctl(c).unlock(accountId: id, pin: goodPin);
      expect(
        () => _ctl(c).recoverySetPin(accountId: id, newPin: otherPin),
        throwsStateError,
      );
    });

    test('a common PIN is refused in recovery too', () async {
      final rig = await SessionRig.create();
      final (c, code) = await _setUp(rig);
      final id = (_state(c) as SessionLocked).accounts.single.id;
      await _recover(c, code);
      await expectLater(
        _ctl(c).recoverySetPin(accountId: id, newPin: '123456'),
        throwsArgumentError,
      );
    });

    test('ends after 15 minutes without use', () async {
      final rig = await SessionRig.create();
      final (c, code) = await _setUp(rig);
      await _recover(c, code);
      rig.clock.advance(const Duration(minutes: 14, seconds: 59));
      await _ctl(c).checkLimits();
      expect(_state(c), isA<SessionRecovering>());
      rig.clock.advance(const Duration(seconds: 1));
      await _ctl(c).checkLimits();
      expect(
        englishText((_state(c) as SessionLocked).message),
        'The recovery session ended.',
      );
    });
  });

  group('notices', () {
    test('everyone is told at sign-in, until they have read it', () async {
      final rig = await SessionRig.create();
      final (c, code) = await _setUp(rig);
      final id = await _lockOut(c);
      await _recover(c, code);
      rig.clock.advance(const Duration(minutes: 1));
      await _ctl(c).recoverySetPin(accountId: id, newPin: otherPin);
      await _ctl(c).lock();

      await _ctl(c).unlock(accountId: id, pin: otherPin);
      final s = _state(c) as SessionUnlocked;
      expect(
        [for (final n in s.notices) _notice(n)],
        [
          (RecoveryNoticeKind.used, null),
          (RecoveryNoticeKind.pinSet, 'Achieng'),
        ],
      );
      await _ctl(c).acknowledgeNotices();
      expect((_state(c) as SessionUnlocked).notices, isEmpty);
      await _ctl(c).lock();

      await _ctl(c).unlock(accountId: id, pin: otherPin);
      expect((_state(c) as SessionUnlocked).notices, isEmpty);
    });

    test('a replaced code: the old stops, others are told', () async {
      final rig = await SessionRig.create();
      final (c, oldCode) = await _setUp(rig);
      final achieng = (_state(c) as SessionLocked).accounts.single.id;
      await _ctl(c).unlock(accountId: achieng, pin: goodPin);
      await _ctl(c).addAccount(
        confirmPin: goodPin,
        work: clinicianWork,
        name: 'Okello',
        pin: otherPin,
      );
      await _ctl(c).replaceRecoveryCode(
        confirmPin: goodPin,
      );
      final newCode = (_state(c) as SessionUnlocked).recoveryCode!;
      expect(newCode, isNot(oldCode));
      await _ctl(c).recoveryCodeRecorded();
      await _ctl(c).lock();

      await _ctl(c).unlock(accountId: achieng, pin: goodPin);
      expect(
        (_state(c) as SessionUnlocked).notices,
        isEmpty,
        reason: 'the one who replaced it is not told',
      );
      await _ctl(c).lock();

      final okello = (_state(c) as SessionLocked).accounts.firstWhere(
        (a) => a.name == 'Okello',
      );
      await _ctl(c).unlock(accountId: okello.id, pin: otherPin);
      expect(
        [for (final n in (_state(c) as SessionUnlocked).notices) _notice(n)],
        [(RecoveryNoticeKind.replaced, 'Achieng')],
      );
      await _ctl(c).lock();

      await _ctl(c).recover(oldCode);
      expect(
        englishText((_state(c) as SessionLocked).message),
        startsWith('Wrong'),
      );
      await _ctl(c).recover(newCode);
      expect(_state(c), isA<SessionRecovering>());
    });
  });

  group('the AuditEvent', () {
    test('has the shape of the base example and our codes', () {
      final e = RecoveryAudit.changed(
        at: DateTime.utc(2026, 11, 19, 8),
        person: const AuditPerson(
          practitionerId: 'p1',
          personId: 'urn:uuid:00000000-0000-4000-8000-000000000001',
          name: 'Achieng',
        ),
        deviceId: 'urn:uuid:00000000-0000-4000-8000-0000000000d1',
        added: false,
      ).toJson();
      expect(e['type'], {
        'system': 'http://dicom.nema.org/resources/ontology/DCM',
        'code': '110113',
        'display': 'Security Alert',
      });
      expect((e['subtype'] as List).single, containsPair('code', '110137'));
      expect(e['action'], 'E');
      expect(e['outcome'], '0');
      expect(e['recorded'], startsWith('2026-11-19T08:00:00'));
      final agent = (e['agent'] as List).single as Map<String, dynamic>;
      expect(agent['requestor'], isTrue);
      expect(
        ((agent['type'] as Map)['coding'] as List).single,
        containsPair('code', 'humanuser'),
      );
      expect((e['source'] as Map)['observer'], isNotNull);
      expect(
        ((e['entity'] as List).single as Map)['what'],
        containsPair('reference', 'Practitioner/p1'),
      );
      // Round-trips through the model.
      expect(AuditEvent.fromJson(e).toJson(), e);
    });
  });
}
