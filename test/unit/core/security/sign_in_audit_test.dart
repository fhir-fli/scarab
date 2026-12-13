import 'dart:convert';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/security/account_registry.dart';
import 'package:scarab/core/security/recovery_audit.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/security/sign_in_audit.dart';

import '../../../helpers/helpers.dart';

// Sign-in audit and leads. Requirements:
// - HL7 EHR-S FM 2.1.1 TI.2.1.2.2 (logon), TI.2.1.2.5 (logout, how it
//   ended), TI.2.1.2.7 (denied), TI.1.2-02 (authorization changes),
//   TI.2.2.1 (indelible), TI.1.1-08 (reset is administrative), TI.1.1-09
//   (new password at next logon);
// - Grey, 2026-11-25: whoever sets up the device is its lead; a lead can
//   make others leads; only leads add people or reset PINs; every reset is
//   audited, the person is told, and they choose a new PIN at their next
//   sign-in.

SessionController _ctl(ProviderContainer c) => c.read(sessionProvider.notifier);

SessionState _state(ProviderContainer c) => c.read(sessionProvider);

FhirStore _store(ProviderContainer c) => (_state(c) as SessionUnlocked).store;

Future<ProviderContainer> _withFirstAccount(SessionRig rig) async {
  final c = rig.container();
  await _ctl(c).start();
  await _ctl(c).createFirstAccount(name: 'Achieng', pin: goodPin);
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
      final okello = await _ctl(c).addAccount(name: 'Okello', pin: otherPin);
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
      final store = (_state(c) as SessionUnlocked).store;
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
      final okello = await _ctl(c).addAccount(name: 'Okello', pin: otherPin);
      await _ctl(c).resetPin(accountId: okello.id, newPin: '402913');
      await _ctl(c).changeOwnPin('630174');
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

  group('leads', () {
    test(
      'whoever sets up the device is its lead; people they add are not',
      () async {
        final rig = await SessionRig.create();
        final c = await _withFirstAccount(rig);
        expect((_state(c) as SessionUnlocked).account.lead, isTrue);
        final okello = await _ctl(c).addAccount(name: 'Okello', pin: otherPin);
        expect(okello.lead, isFalse);
      },
    );

    test('someone who is not a lead cannot add people, reset PINs or '
        'replace the recovery code', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final achieng = (_state(c) as SessionUnlocked).account;
      final okello = await _ctl(c).addAccount(name: 'Okello', pin: otherPin);
      await _ctl(c).lock();
      await _ctl(c).unlock(accountId: okello.id, pin: otherPin);
      expect(
        () => _ctl(c).addAccount(name: 'Wanjiru', pin: '402913'),
        throwsStateError,
      );
      expect(
        () => _ctl(c).resetPin(accountId: achieng.id, newPin: '402913'),
        throwsStateError,
      );
      expect(() => _ctl(c).makeLead(okello.id), throwsStateError);
      // The recovery code can set anyone's PIN, and its paper is kept by
      // the lead who wrote it down; replacing it would leave the lead's
      // paper useless and the new code with someone else.
      expect(() => _ctl(c).replaceRecoveryCode(), throwsStateError);
    });

    test(
      'a lead can make another person a lead, who can then reset PINs',
      () async {
        final rig = await SessionRig.create();
        final c = await _withFirstAccount(rig);
        final achieng = (_state(c) as SessionUnlocked).account;
        final okello = await _ctl(c).addAccount(name: 'Okello', pin: otherPin);
        await _ctl(c).makeLead(okello.id);
        await _ctl(c).lock();
        await _ctl(c).unlock(accountId: okello.id, pin: otherPin);
        await _ctl(c).resetPin(accountId: achieng.id, newPin: '402913');
        await _ctl(c).lock();
        await _ctl(c).unlock(accountId: achieng.id, pin: '402913');
        expect(_state(c), isA<SessionUnlocked>());
      },
    );

    test(
      'a device made before leads existed: its first account is the lead',
      () async {
        final rig = await SessionRig.create();
        final c = await _withFirstAccount(rig);
        await _ctl(c).addAccount(name: 'Okello', pin: otherPin);
        await _ctl(c).lock();
        final json = jsonDecode(
          rig.accountsFile.readAsStringSync(),
        ) as Map<String, dynamic>;
        for (final a in json['accounts'] as List<dynamic>) {
          (a as Map<String, dynamic>).remove('lead');
        }
        rig.accountsFile.writeAsStringSync(jsonEncode(json));
        final accounts = await rig.registry.read();
        expect([for (final a in accounts) a.lead], [true, false]);
      },
    );
  });

  group('a PIN set by a lead', () {
    test('its owner must choose a new one at their next sign-in, and is told '
        'who set it', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final okello = await _ctl(c).addAccount(name: 'Okello', pin: otherPin);
      await _ctl(c).resetPin(accountId: okello.id, newPin: '402913');
      await _ctl(c).lock();
      await _ctl(c).unlock(accountId: okello.id, pin: '402913');
      final s = _state(c) as SessionUnlocked;
      expect(s.account.mustChangePin, isTrue);
      final notices = [for (final n in s.notices) RecoveryAudit.notice(n)];
      expect(
        notices.map((n) => (n.kind, n.by, n.name)),
        contains((RecoveryNoticeKind.pinResetBy, 'Achieng', 'Okello')),
      );

      await _ctl(c).changeOwnPin('630174');
      expect((_state(c) as SessionUnlocked).account.mustChangePin, isFalse);
      await _ctl(c).lock();
      await _ctl(c).unlock(accountId: okello.id, pin: '402913');
      expect(_state(c), isA<SessionLocked>());
      await _ctl(c).unlock(accountId: okello.id, pin: '630174');
      expect(_state(c), isA<SessionUnlocked>());
    });

    test('a lead resetting their own PIN need not change it again', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final me = (_state(c) as SessionUnlocked).account;
      await _ctl(c).resetPin(accountId: me.id, newPin: '402913');
      await _ctl(c).lock();
      await _ctl(c).unlock(accountId: me.id, pin: '402913');
      expect((_state(c) as SessionUnlocked).account.mustChangePin, isFalse);
    });

    test('choosing your own PIN tells nobody; adding a person tells the '
        'others', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final achieng = (_state(c) as SessionUnlocked).account;
      final okello = await _ctl(c).addAccount(name: 'Okello', pin: otherPin);
      await _ctl(c).makeLead(okello.id);
      await _ctl(c).lock();
      await _ctl(c).unlock(accountId: okello.id, pin: otherPin);
      await _ctl(c).changeOwnPin('630174');
      await _ctl(c).addAccount(name: 'Wanjiru', pin: '402913');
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
      await _ctl(c).replaceRecoveryCode();
      await _ctl(c).recoveryCodeRecorded();
      final okello = await _ctl(c).addAccount(name: 'Okello', pin: otherPin);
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
