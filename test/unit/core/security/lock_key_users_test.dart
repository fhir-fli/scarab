// A lock that comes while a step is still using the store key or the open
// store: the step finishes with the key it started with, and logs what it
// did. The lock used to wipe the key in place at once, so a PIN set in
// that moment was locked under a key of zeros and could not open the
// store; and the step then failed on the locked session, unlogged.

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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

void main() {
  test('a PIN chosen as the phone locks opens the store', () async {
    final rig = await SessionRig.create();
    final (c, _) = await _withFirstAccount(rig);
    final achieng = _unlocked(c).account;
    await Future.wait([_ctl(c).changeOwnPin(otherPin), _ctl(c).lock()]);
    await _ctl(c).unlock(accountId: achieng.id, pin: otherPin);
    expect(c.read(sessionProvider), isA<SessionUnlocked>());
    expect(await _logged(c), contains(RecoveryNoticeKind.ownPin));
  });

  test("a colleague's PIN set as the phone locks opens the store", () async {
    final rig = await SessionRig.create();
    final (c, _) = await _withFirstAccount(rig);
    final achieng = _unlocked(c).account;
    final okello = await _ctl(
      c,
    ).addAccount(work: clinicianWork, name: 'Okello', pin: otherPin);
    await Future.wait([
      _ctl(c).resetPin(accountId: okello.id, newPin: _thirdPin),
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
    await _ctl(c).enableBiometric();
    final added = _ctl(
      c,
    ).addAccount(work: clinicianWork, name: 'Okello', pin: otherPin);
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
    await Future.wait([_ctl(c).replaceRecoveryCode(), _ctl(c).lock()]);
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
      await Future.wait([_ctl(c).enableBiometric(), _ctl(c).lock()]);
      await _ctl(c).unlockWithBiometric(accountId: achieng.id);
      expect(c.read(sessionProvider), isA<SessionUnlocked>());
      expect(await _logged(c), contains(RecoveryNoticeKind.ownSetting));
    },
  );

  test('roles changed as the phone locks are kept and logged', () async {
    final rig = await SessionRig.create();
    final (c, _) = await _withFirstAccount(rig);
    final achieng = _unlocked(c).account;
    final okello = await _ctl(
      c,
    ).addAccount(work: clinicianWork, name: 'Okello', pin: otherPin);
    await Future.wait([
      _ctl(c).setRoles(
        okello.id,
        roles: {ScarabRole.clinician, ScarabRole.registration},
        addsPeople: false,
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
      await _ctl(c).enableBiometric();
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

  group('the idle and overall limits wait for a new recovery code', () {
    test('while it is being made: it is shown, and opens the store', () async {
      final rig = await SessionRig.create();
      final (c, _) = await _withFirstAccount(rig);
      final making = _ctl(c).replaceRecoveryCode();
      rig.clock.advance(SessionController.idleLimit * 2);
      await Future.wait([making, _ctl(c).checkLimits()]);
      final code = _unlocked(c).recoveryCode;
      expect(code, isNotNull);
      await _ctl(c).lock();
      await _ctl(c).recover(code!);
      expect(c.read(sessionProvider), isA<SessionRecovering>());
    });

    test(
      'while it is on screen; once written down, they apply again',
      () async {
        final rig = await SessionRig.create();
        final (c, _) = await _withFirstAccount(rig);
        await _ctl(c).replaceRecoveryCode();
        rig.clock.advance(SessionController.overallLimit);
        await _ctl(c).checkLimits();
        expect(_unlocked(c).recoveryCode, isNotNull);
        await _ctl(c).recoveryCodeRecorded();
        rig.clock.advance(SessionController.idleLimit);
        await _ctl(c).checkLimits();
        expect(c.read(sessionProvider), isA<SessionLocked>());
      },
    );
  });
}
