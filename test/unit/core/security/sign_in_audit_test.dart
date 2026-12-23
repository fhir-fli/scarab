import 'dart:convert';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/security/account_registry.dart';
import 'package:scarab/core/security/recovery_audit.dart';
import 'package:scarab/core/security/roles.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/security/sign_in_audit.dart';

import '../../../helpers/helpers.dart';

// Sign-in audit and who can add people. Requirements:
// - HL7 EHR-S FM 2.1.1 TI.2.1.2.2 (logon), TI.2.1.2.5 (logout, how it
//   ended), TI.2.1.2.7 (denied), TI.1.2-02 (authorization changes),
//   TI.2.2.1 (indelible), TI.1.1-08 (reset is administrative), TI.1.1-09
//   (new password at next logon);
// - Grey, 2026-11-25: whoever sets up the device can add people and can
//   give that to others; only they add people or reset PINs (no "lead"
//   title, Grey 2026-12-14); every reset is
//   audited, the person is told, and they choose a new PIN at their next
//   sign-in.

SessionController _ctl(ProviderContainer c) => c.read(sessionProvider.notifier);

SessionState _state(ProviderContainer c) => c.read(sessionProvider);

DeviceStore _store(ProviderContainer c) =>
    (_state(c) as SessionUnlocked).deviceStore;

Future<ProviderContainer> _withFirstAccount(SessionRig rig) async {
  final c = rig.container();
  await _ctl(c).start();
  await _ctl(c)
      .createFirstAccount(work: clinicianWork, name: 'Achieng', pin: goodPin);
  // As on screen: setup goes no further until the code is typed back, and
  // a code on screen is not locked away (recovery_test).
  await _ctl(c).recoveryCodeRecorded();
  return c;
}

/// Every AuditEvent in the open store, oldest first.
Future<List<AuditEvent>> _events(ProviderContainer c) async {
  // The test clock stands still, so ties go by the order the store saved
  // them.
  return (await _store(c).search(resourceType: 'AuditEvent'))
      .cast<AuditEvent>()
      .toList()
    ..sort((a, b) {
      final t = a.recorded.valueDateTime!.compareTo(b.recorded.valueDateTime!);
      if (t != 0) return t;
      return a.meta!.lastUpdated!.valueDateTime!.compareTo(
        b.meta!.lastUpdated!.valueDateTime!,
      );
    });
}

bool _isLogin(AuditEvent e) =>
    e.subtype?.any((s) => s.code?.valueString == '110122') ?? false;

bool _isLogout(AuditEvent e) =>
    e.subtype?.any((s) => s.code?.valueString == '110123') ?? false;

String? _endCode(AuditEvent e) => e.subtype
    ?.where((s) => s.system?.valueString == SignInAudit.sessionEndSystem)
    .map((s) => s.code?.valueString)
    .firstOrNull;

String? _who(AuditEvent e) => e.agent.firstOrNull?.who?.reference?.valueString;

void main() {
  group('sign-in and sign-out are audited', () {
    test('signing in writes a Login with outcome 0 and the person', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final me = (_state(c) as SessionUnlocked).account;
      final logins = (await _events(c)).where(_isLogin).toList();
      expect(logins, hasLength(1));
      expect(logins.single.type.code?.valueString, '110114');
      expect(logins.single.outcome?.valueString, '0');
      expect(_who(logins.single), 'Practitioner/${me.practitionerId}');
    });

    test('a wrong PIN is recorded as a failed Login when the store next '
        'opens', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final id = (_state(c) as SessionUnlocked).account.id;
      await _ctl(c).lock();
      await _ctl(c).unlock(accountId: id, pin: '111111');
      expect(await rig.registry.readPending(), hasLength(1));
      await _ctl(c).unlock(accountId: id, pin: goodPin);
      final outcomes = [
        for (final e in await _events(c))
          if (_isLogin(e)) e.outcome?.valueString,
      ];
      expect(outcomes, ['0', '4', '0']);
      expect(await rig.registry.readPending(), isEmpty);
    });

    test('the wrong PIN that stops a PIN is a serious failure', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final achieng = (_state(c) as SessionUnlocked).account;
      final okello = await _ctl(c).addAccount(
        confirmPin: goodPin,
        work: clinicianWork,
        name: 'Okello',
        pin: otherPin,
      );
      await _ctl(c).lock();
      for (var i = 0; i < 10; i++) {
        await _ctl(c).unlock(accountId: achieng.id, pin: '111111');
      }
      await _ctl(c).unlock(accountId: okello.id, pin: otherPin);
      final failed = [
        for (final e in await _events(c))
          if (_isLogin(e) && e.outcome?.valueString != '0')
            e.outcome?.valueString,
      ];
      expect(failed, [...List.filled(9, '4'), '8']);
    });

    test('a sign-in key the phone no longer holds, with no wrong tries: a '
        'true message, nothing removed or disabled, a serious failure '
        'logged', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final achieng = (_state(c) as SessionUnlocked).account;
      final okello = await _ctl(c).addAccount(
        confirmPin: goodPin,
        work: clinicianWork,
        name: 'Okello',
        pin: otherPin,
      );
      await _ctl(c).lock();
      // As after an iPhone backup is restored on another phone: the
      // account list is back, the keys are not.
      await rig.vault.remove(achieng.signInVaultName);
      final kept = {...rig.vault.secrets.keys};
      for (var i = 0; i < 2; i++) {
        await _ctl(c).unlock(accountId: achieng.id, pin: goodPin);
        final message = (_state(c) as SessionLocked).message;
        expect(message, isA<PinKeyMissing>());
        expect((message! as PinKeyMissing).name, 'Achieng');
      }
      final after = (await rig.registry.read()).firstWhere(
        (a) => a.id == achieng.id,
      );
      expect(after.disabled, isFalse);
      expect(after.failures, 0);
      expect(rig.vault.secrets.keys.toSet(), kept);
      await _ctl(c).unlock(accountId: okello.id, pin: otherPin);
      final failed = [
        for (final e in await _events(c))
          if (_isLogin(e) && e.outcome?.valueString != '0') e,
      ];
      expect([for (final e in failed) e.outcome?.valueString], ['8', '8']);
      expect(
        [for (final e in failed) _who(e)],
        everyElement('Practitioner/${achieng.practitionerId}'),
      );
      expect(
        failed.first.outcomeDesc?.valueString,
        'This phone no longer holds the key for this sign-in',
      );
    });

    test('how each session ended is recorded', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final id = (_state(c) as SessionUnlocked).account.id;
      await _ctl(c).lock();
      await _ctl(c).unlock(accountId: id, pin: goodPin);
      rig.clock.advance(SessionController.idleLimit);
      await _ctl(c).checkLimits();
      await _ctl(c).unlock(accountId: id, pin: goodPin);
      for (var i = 0; i < 13; i++) {
        rig.clock.advance(const Duration(hours: 1));
        _ctl(c).touch();
        await _ctl(c).checkLimits();
        if (_state(c) is SessionLocked) break;
      }
      await _ctl(c).unlock(accountId: id, pin: goodPin);
      final ends = [
        for (final e in await _events(c))
          if (_isLogout(e)) _endCode(e),
      ];
      expect(ends, ['signed-out', 'idle-timeout', 'overall-timeout']);
    });

    test('put in the background: locked, and recorded as such', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final id = (_state(c) as SessionUnlocked).account.id;
      await _ctl(c).lockInBackground();
      expect(_state(c), isA<SessionLocked>());
      expect((_state(c) as SessionLocked).message, isNull);
      // Past the idle limit while the phone slept, the idle limit is why.
      await _ctl(c).cameToForeground();
      await _ctl(c).unlock(accountId: id, pin: goodPin);
      rig.clock.advance(SessionController.idleLimit);
      await _ctl(c).lockInBackground();
      await _ctl(c).cameToForeground();
      await _ctl(c).unlock(accountId: id, pin: goodPin);
      final ends = [
        for (final e in await _events(c))
          if (_isLogout(e)) _endCode(e),
      ];
      expect(ends, ['background', 'idle-timeout']);
    });

    test('hidden, paused and the timer at once end the session once', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final id = (_state(c) as SessionUnlocked).account.id;
      final store = (_state(c) as SessionUnlocked).deviceStore;
      rig.clock.advance(SessionController.idleLimit);
      await Future.wait([
        _ctl(c).lockInBackground(),
        _ctl(c).lockInBackground(),
        _ctl(c).checkLimits(),
      ]);
      expect(_state(c), isA<SessionLocked>());
      await expectLater(
        store.read(resourceType: 'Patient', id: 'p1'),
        throwsA(anything),
      );
      await _ctl(c).cameToForeground();
      await _ctl(c).unlock(accountId: id, pin: goodPin);
      expect(
        [
          for (final e in await _events(c))
            if (_isLogout(e)) _endCode(e),
        ],
        ['idle-timeout'],
      );
    });

    test('a sign-in that finishes out of sight is locked again', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final id = (_state(c) as SessionUnlocked).account.id;
      await _ctl(c).lock();
      final signingIn = _ctl(c).unlock(accountId: id, pin: goodPin);
      await _ctl(c).lockInBackground();
      await signingIn;
      expect(_state(c), isA<SessionLocked>());
      // Back on screen before it finished: it stays open.
      final again = _ctl(c).unlock(accountId: id, pin: goodPin);
      await _ctl(c).lockInBackground();
      await _ctl(c).cameToForeground();
      await again;
      expect(_state(c), isA<SessionUnlocked>());
      expect(
        [
          for (final e in await _events(c))
            if (_isLogout(e)) _endCode(e),
        ],
        ['signed-out', 'background'],
      );
    });

    test(
      'a session the app never closed is recorded at the next sign-in',
      () async {
        final rig = await SessionRig.create();
        final c = await _withFirstAccount(rig);
        final id = (_state(c) as SessionUnlocked).account.id;
        // The app is killed: a new container on the same files, no lock.
        final again = rig.container();
        await _ctl(again).start();
        await _ctl(again).unlock(accountId: id, pin: goodPin);
        final ends = [
          for (final e in await _events(again))
            if (_isLogout(e)) _endCode(e),
        ];
        expect(ends, ['not-recorded']);
        expect((await rig.registry.readOpenSession())?.accountId, id);
      },
    );

    test('no PIN is ever written into an AuditEvent', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final achieng = (_state(c) as SessionUnlocked).account;
      final okello = await _ctl(c).addAccount(
        confirmPin: goodPin,
        work: clinicianWork,
        name: 'Okello',
        pin: otherPin,
      );
      await _ctl(
        c,
      ).resetPin(confirmPin: goodPin, accountId: okello.id, newPin: '402913');
      await _ctl(c).changeOwnPin(confirmPin: goodPin, '630174');
      await _ctl(c).lock();
      await _ctl(c).unlock(accountId: achieng.id, pin: '111111');
      await _ctl(c).unlock(accountId: achieng.id, pin: '630174');
      final text = jsonEncode([
        for (final e in await _events(c)) e.toJson(),
      ]);
      for (final pin in [goodPin, otherPin, '402913', '630174', '111111']) {
        expect(text.contains(pin), isFalse, reason: pin);
      }
    });

    test('an AuditEvent cannot be changed or deleted', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final e = (await _events(c)).first;
      expect(
        () =>
            _store(c)
                .delete(resourceType: 'AuditEvent', id: e.id!.valueString!),
        throwsStateError,
      );
      expect(() => _store(c).update(e), throwsStateError);
    });
  });

  group('who can add people', () {
    test(
      'whoever sets up the device can add people; people they add cannot',
      () async {
        final rig = await SessionRig.create();
        final c = await _withFirstAccount(rig);
        expect((_state(c) as SessionUnlocked).account.addsPeople, isTrue);
        final okello = await _ctl(c).addAccount(
          confirmPin: goodPin,
          work: clinicianWork,
          name: 'Okello',
          pin: otherPin,
        );
        expect(okello.addsPeople, isFalse);
      },
    );

    test('someone who cannot add people cannot add people, reset PINs or '
        'replace the recovery code', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final achieng = (_state(c) as SessionUnlocked).account;
      final okello = await _ctl(c).addAccount(
        confirmPin: goodPin,
        work: clinicianWork,
        name: 'Okello',
        pin: otherPin,
      );
      await _ctl(c).lock();
      await _ctl(c).unlock(accountId: okello.id, pin: otherPin);
      expect(
        () => _ctl(c).addAccount(
          confirmPin: goodPin,
          work: clinicianWork,
          name: 'Wanjiru',
          pin: '402913',
        ),
        throwsStateError,
      );
      expect(
        () => _ctl(c).resetPin(
          confirmPin: goodPin,
          accountId: achieng.id,
          newPin: '402913',
        ),
        throwsStateError,
      );
      expect(
        () =>
            _ctl(c).setRoles(okello.id, roles: okello.roles, addsPeople: true),
        throwsStateError,
      );
      // The recovery code can set anyone's PIN, and its paper is kept by
      // whoever wrote it down; replacing it would leave that person's
      // paper useless and the new code with someone else.
      expect(
        () => _ctl(c).replaceRecoveryCode(
          confirmPin: goodPin,
        ),
        throwsStateError,
      );
    });

    test(
      'someone who can add people can give that to another, who can then '
      'reset PINs',
      () async {
        final rig = await SessionRig.create();
        final c = await _withFirstAccount(rig);
        final achieng = (_state(c) as SessionUnlocked).account;
        final okello = await _ctl(c).addAccount(
          confirmPin: goodPin,
          work: clinicianWork,
          name: 'Okello',
          pin: otherPin,
        );
        await _ctl(c).setRoles(
          okello.id,
          roles: okello.roles,
          addsPeople: true,
          confirmPin: goodPin,
        );
        await _ctl(c).lock();
        await _ctl(c).unlock(accountId: okello.id, pin: otherPin);
        await _ctl(c).resetPin(
          confirmPin: otherPin,
          accountId: achieng.id,
          newPin: '402913',
        );
        await _ctl(c).lock();
        await _ctl(c).unlock(accountId: achieng.id, pin: '402913');
        expect(_state(c), isA<SessionUnlocked>());
      },
    );
  });

  group('roles and occupation (ACCESS-ROLES "Roles"; people-v1)', () {
    const nurse = Work(
      roles: {ScarabRole.clinician},
      occupation: Occupation.isco('2221', 'Nursing Professionals'),
    );
    const clerk = Work(
      roles: {ScarabRole.registration},
      occupation: Occupation.isco('4132', 'Data Entry Clerks'),
    );

    String? detail(AuditEvent e, String type) => e.entity?.single.detail
        ?.where((d) => d.type.valueString == type)
        .map((d) => (d.valueX as FhirString).valueString)
        .singleOrNull;

    List<String> subtypes(AuditEvent e) => [
      for (final s in e.subtype ?? const <Coding>[]) s.code!.valueString!,
    ];

    test('the one who sets up the phone keeps their roles and can add people '
        'even with none', () async {
      final rig = await SessionRig.create();
      final c = rig.container();
      await _ctl(c).start();
      await _ctl(c).createFirstAccount(
        work: const Work(
          roles: {},
          occupation: Occupation.isco('1342', 'Health Services Managers'),
        ),
        name: 'Achieng',
        pin: goodPin,
      );
      final me = (_state(c) as SessionUnlocked).account;
      expect(me.addsPeople, isTrue);
      expect(me.roles, isEmpty);
      expect(me.occupation.code, '1342');
    });

    test(
      'a person added with no role is refused; adding people alone counts',
      () async {
        final rig = await SessionRig.create();
        final c = await _withFirstAccount(rig);
        const none = Work(
          roles: {},
          occupation: Occupation.isco('3344', 'Medical Secretaries'),
        );
        expect(
          () => _ctl(c).addAccount(
            confirmPin: goodPin,
            work: none,
            name: 'Okello',
            pin: otherPin,
          ),
          throwsArgumentError,
        );
        final okello = await _ctl(c).addAccount(
          confirmPin: goodPin,
          work: const Work(
            roles: {},
            occupation: Occupation.isco('1342', 'Health Services Managers'),
            addsPeople: true,
          ),
          name: 'Okello',
          pin: otherPin,
        );
        expect(okello.addsPeople, isTrue);
      },
    );

    test('adding a person logs what they hold and their occupation', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      await _ctl(c).addAccount(
        confirmPin: goodPin,
        work: clerk,
        name: 'Okello',
        pin: otherPin,
      );
      final added = (await _events(c)).last;
      expect(subtypes(added), ['110137']);
      expect(detail(added, SignInAudit.rolesDetailType), 'registration');
      expect(
        detail(added, SignInAudit.occupationDetailType),
        '4132 Data Entry Clerks',
      );
    });

    test('someone who can add people gives and takes roles: logged as '
        'Security Roles Changed '
        'with what they hold after, and the others are told', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final achieng = (_state(c) as SessionUnlocked).account;
      final okello = await _ctl(c).addAccount(
        confirmPin: goodPin,
        work: clerk,
        name: 'Okello',
        pin: otherPin,
      );
      await _ctl(c).setRoles(
        okello.id,
        roles: {ScarabRole.clinician, ScarabRole.registration},
        addsPeople: true,
        confirmPin: goodPin,
      );
      final stored = (await rig.registry.read()).firstWhere(
        (a) => a.id == okello.id,
      );
      expect(stored.roles, {ScarabRole.clinician, ScarabRole.registration});
      expect(stored.addsPeople, isTrue);

      final e = (await _events(c)).last;
      expect(e.type.code?.valueString, '110113');
      expect(subtypes(e), ['110136']);
      expect(e.subtype!.single.display?.valueString, 'Security Roles Changed');
      expect(detail(e, SignInAudit.changeDetailType), 'rolesChanged');
      expect(
        detail(e, SignInAudit.rolesDetailType),
        'addsPeople clinician registration',
      );
      expect(e.entity!.single.what?.display?.valueString, 'Okello');
      expect(e.agent.single.name?.valueString, 'Achieng');

      // Taking a role away is logged the same way.
      await _ctl(c).setRoles(
        okello.id,
        roles: {ScarabRole.clinician},
        addsPeople: true,
      );
      expect(
        detail((await _events(c)).last, SignInAudit.rolesDetailType),
        'addsPeople clinician',
      );

      // Okello, now able to add people, can take that away from Achieng.
      await _ctl(c).lock();
      await _ctl(c).unlock(accountId: okello.id, pin: otherPin);
      await _ctl(c).setRoles(
        achieng.id,
        roles: achieng.roles,
        addsPeople: false,
      );
      await _ctl(c).lock();
      await _ctl(c).unlock(accountId: achieng.id, pin: goodPin);
      final s = _state(c) as SessionUnlocked;
      expect(s.account.addsPeople, isFalse);
      expect(
        [for (final n in s.notices) RecoveryAudit.notice(n)]
            .map((n) => (n.kind, n.by, n.name)),
        contains((RecoveryNoticeKind.workChangedBy, 'Okello', 'Achieng')),
      );
    });

    test(
      'the last who can add people cannot lose it; with two, either can',
      () async {
        final rig = await SessionRig.create();
        final c = await _withFirstAccount(rig);
        final achieng = (_state(c) as SessionUnlocked).account;
        expect(
          () => _ctl(c)
              .setRoles(achieng.id, roles: achieng.roles, addsPeople: false),
          throwsA(isA<LastWhoAddsPeople>()),
        );
        expect((await rig.registry.read()).single.addsPeople, isTrue);
        final okello = await _ctl(c).addAccount(
          confirmPin: goodPin,
          work: nurse,
          name: 'Okello',
          pin: otherPin,
        );
        await _ctl(c).setRoles(
          okello.id,
          roles: okello.roles,
          addsPeople: true,
          confirmPin: goodPin,
        );
        await _ctl(c)
            .setRoles(achieng.id, roles: achieng.roles, addsPeople: false);
        final adders = [
          for (final a in await rig.registry.read())
            if (a.addsPeople) a.name,
        ];
        expect(adders, ['Okello']);
      },
    );

    test(
      "taking someone's only role is logged, and the log reads back",
      () async {
        final rig = await SessionRig.create();
        final c = await _withFirstAccount(rig);
        final okello = await _ctl(c).addAccount(
          confirmPin: goodPin,
          work: nurse,
          name: 'Okello',
          pin: otherPin,
        );
        await _ctl(c).setRoles(okello.id, roles: {}, addsPeople: false);
        final e = (await _events(c)).last;
        expect(detail(e, SignInAudit.changeDetailType), 'rolesChanged');
        expect(detail(e, SignInAudit.rolesDetailType), 'none');
        expect(AuditEvent.fromJson(e.toJson()).toJson(), e.toJson());
      },
    );

    test(
      'someone locked out of their PIN does not count as the other who can '
      'add people',
      () async {
        final rig = await SessionRig.create();
        final c = await _withFirstAccount(rig);
        final achieng = (_state(c) as SessionUnlocked).account;
        final okello = await _ctl(c).addAccount(
          confirmPin: goodPin,
          work: nurse,
          name: 'Okello',
          pin: otherPin,
        );
        await _ctl(c).setRoles(
          okello.id,
          roles: okello.roles,
          addsPeople: true,
          confirmPin: goodPin,
        );
        await rig.registry.update(okello.id, (a) => a.copyWith(disabled: true));
        expect(
          () => _ctl(c)
              .setRoles(achieng.id, roles: achieng.roles, addsPeople: false),
          throwsA(isA<LastWhoAddsPeople>()),
        );
      },
    );

    test('nothing changed is nothing logged', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final okello = await _ctl(c).addAccount(
        confirmPin: goodPin,
        work: nurse,
        name: 'Okello',
        pin: otherPin,
      );
      final before = (await _events(c)).length;
      await _ctl(
        c,
      ).setRoles(okello.id, roles: {ScarabRole.clinician}, addsPeople: false);
      await _ctl(c).setOccupation(okello.id, nurse.occupation);
      expect((await _events(c)).length, before);
    });

    test(
      'someone who cannot add people cannot change roles or occupations',
      () async {
        final rig = await SessionRig.create();
        final c = await _withFirstAccount(rig);
        final achieng = (_state(c) as SessionUnlocked).account;
        final okello = await _ctl(c).addAccount(
          confirmPin: goodPin,
          work: nurse,
          name: 'Okello',
          pin: otherPin,
        );
        await _ctl(c).lock();
        await _ctl(c).unlock(accountId: okello.id, pin: otherPin);
        expect(
          () => _ctl(c).setRoles(okello.id, roles: {}, addsPeople: true),
          throwsStateError,
        );
        expect(
          () => _ctl(c).setOccupation(achieng.id, clerk.occupation),
          throwsStateError,
        );
        expect(
          (await rig.registry.read()).where((a) => a.addsPeople).length,
          1,
        );
      },
    );

    test('an occupation changed is logged as a security attribute; one in '
        'their own words has no code', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final okello = await _ctl(c).addAccount(
        confirmPin: goodPin,
        work: nurse,
        name: 'Okello',
        pin: otherPin,
      );
      await _ctl(c).setOccupation(
        okello.id,
        const Occupation.other('Interpreter'),
      );
      final e = (await _events(c)).last;
      expect(subtypes(e), ['110137']);
      expect(detail(e, SignInAudit.changeDetailType), 'occupationChanged');
      expect(detail(e, SignInAudit.occupationDetailType), 'Interpreter');
      final stored = (await rig.registry.read()).firstWhere(
        (a) => a.id == okello.id,
      );
      expect(stored.occupation.code, isNull);
      expect(stored.occupation.title, 'Interpreter');
    });

    test('the person acting carries their roles and occupation in '
        "agent.role: Scarab's roles, then ISCO-08", () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      await _ctl(c).addAccount(
        confirmPin: goodPin,
        work: nurse,
        name: 'Okello',
        pin: otherPin,
      );
      final role = (await _events(c)).last.agent.single.role!;
      expect(
        [
          for (final r in role)
            (
              r.coding!.single.system!.valueString,
              r.coding!.single.code!.valueString,
            ),
        ],
        [
          (ScarabRole.system, 'addsPeople'),
          (ScarabRole.system, 'clinician'),
          ('urn:oid:2.16.840.1.113883.2.9.6.2.7', '2211'),
        ],
      );
    });
  });

  group('a PIN set by someone who can add people', () {
    test('its owner must choose a new one at their next sign-in, and is told '
        'who set it', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final okello = await _ctl(c).addAccount(
        confirmPin: goodPin,
        work: clinicianWork,
        name: 'Okello',
        pin: otherPin,
      );
      await _ctl(
        c,
      ).resetPin(confirmPin: goodPin, accountId: okello.id, newPin: '402913');
      await _ctl(c).lock();
      await _ctl(c).unlock(accountId: okello.id, pin: '402913');
      final s = _state(c) as SessionUnlocked;
      expect(s.account.mustChangePin, isTrue);
      final notices = [for (final n in s.notices) RecoveryAudit.notice(n)];
      expect(
        notices.map((n) => (n.kind, n.by, n.name)),
        contains((RecoveryNoticeKind.pinResetBy, 'Achieng', 'Okello')),
      );

      await _ctl(c).changeOwnPin(confirmPin: '402913', '630174');
      expect((_state(c) as SessionUnlocked).account.mustChangePin, isFalse);
      await _ctl(c).lock();
      await _ctl(c).unlock(accountId: okello.id, pin: '402913');
      expect(_state(c), isA<SessionLocked>());
      await _ctl(c).unlock(accountId: okello.id, pin: '630174');
      expect(_state(c), isA<SessionUnlocked>());
    });

    test('someone who can add people resetting their own PIN need not change '
        'it again', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final me = (_state(c) as SessionUnlocked).account;
      await _ctl(c)
          .resetPin(confirmPin: goodPin, accountId: me.id, newPin: '402913');
      await _ctl(c).lock();
      await _ctl(c).unlock(accountId: me.id, pin: '402913');
      expect((_state(c) as SessionUnlocked).account.mustChangePin, isFalse);
    });

    test('choosing your own PIN tells nobody; adding a person tells the '
        'others', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final achieng = (_state(c) as SessionUnlocked).account;
      final okello = await _ctl(c).addAccount(
        confirmPin: goodPin,
        work: clinicianWork,
        name: 'Okello',
        pin: otherPin,
      );
      await _ctl(c).setRoles(
        okello.id,
        roles: okello.roles,
        addsPeople: true,
        confirmPin: goodPin,
      );
      await _ctl(c).lock();
      await _ctl(c).unlock(accountId: okello.id, pin: otherPin);
      await _ctl(c).changeOwnPin(confirmPin: otherPin, '630174');
      await _ctl(c).addAccount(
        confirmPin: '630174',
        work: clinicianWork,
        name: 'Wanjiru',
        pin: '402913',
      );
      await _ctl(c).lock();
      await _ctl(c).unlock(accountId: achieng.id, pin: goodPin);
      final kinds = [
        for (final n in (_state(c) as SessionUnlocked).notices)
          RecoveryAudit.notice(n).kind,
      ];
      expect(kinds, [RecoveryNoticeKind.addedBy]);
    });
  });

  test(
    'a person just added is not shown what happened before they joined',
    () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      await _ctl(c).replaceRecoveryCode(
        confirmPin: goodPin,
      );
      await _ctl(c).recoveryCodeRecorded();
      final okello = await _ctl(c).addAccount(
        confirmPin: goodPin,
        work: clinicianWork,
        name: 'Okello',
        pin: otherPin,
      );
      await _ctl(c).lock();
      await _ctl(c).unlock(accountId: okello.id, pin: otherPin);
      expect((_state(c) as SessionUnlocked).notices, isEmpty);
    },
  );

  test(
    'the account list keeps waiting events across a crash mid-write',
    () async {
      final rig = await SessionRig.create();
      await rig.registry.addPending(
        PendingSignInEvent(
          kind: PendingSignInKind.wrongPin,
          accountId: 'a',
          at: DateTime.utc(2026, 11, 25),
        ),
      );
      final again = AccountRegistry(rig.accountsFile);
      expect(
        (await again.readPending()).single.kind,
        PendingSignInKind.wrongPin,
      );
    },
  );
}
