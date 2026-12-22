// The sync words and the Sync page's reasons (UI-EVIDENCE §16a): "Synced"
// only when nothing on the phone waits or was refused; the time alone
// today, otherwise a date with its year; why, by the first that applies;
// our own words for each refusal status, never the main server's.

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/sync/records_sync.dart';
import 'package:scarab/features/sync/screens/sync_screen.dart';
import 'package:scarab/features/sync/sync_words.dart';
import 'package:scarab/l10n/app_localizations.dart';

void main() {
  setUpAll(initializeDateFormatting);
  final l = lookupAppLocalizations(const Locale('en'));
  final now = DateTime(2026, 12, 19, 9, 30);
  final earlier = DateTime(2026, 12, 19, 8, 26);
  final yesterday = DateTime(2026, 12, 18, 17, 5);
  const server = 'https://main.example';
  final waiting = <WaitingChange>[
    (key: 'Patient/p1', versionId: '1', savedAt: earlier, savedBy: 'a'),
  ];
  final refused = <RefusedChange>[
    (
      key: 'Patient/p1',
      versionId: '1',
      savedBy: 'a',
      status: 403,
      answer: '{}',
      code: null,
      diagnostics: null,
      since: earlier,
      last: earlier,
    ),
  ];

  group('synced', () {
    test('only with a main server, not running, no problem, reached, '
        'nothing waiting and nothing refused', () {
      final ok = SyncStatus(mainServer: server, lastReached: earlier);
      expect(ok.synced, isTrue);
      expect(SyncStatus(lastReached: earlier).synced, isFalse);
      expect(
        SyncStatus(
          mainServer: server,
          lastReached: earlier,
          running: true,
        ).synced,
        isFalse,
      );
      expect(
        SyncStatus(
          mainServer: server,
          lastReached: earlier,
          problem: 'x',
        ).synced,
        isFalse,
      );
      expect(const SyncStatus(mainServer: server).synced, isFalse);
      expect(
        SyncStatus(
          mainServer: server,
          lastReached: earlier,
          toSend: waiting,
        ).synced,
        isFalse,
      );
      expect(
        SyncStatus(
          mainServer: server,
          lastReached: earlier,
          refused: refused,
        ).synced,
        isFalse,
      );
    });
  });

  group('the words', () {
    test('none before a main server is joined', () {
      expect(syncWords(l, const SyncStatus(), now), isNull);
    });

    test('Syncing while it runs', () {
      expect(
        syncWords(l, const SyncStatus(mainServer: server, running: true), now),
        'Syncing',
      );
    });

    test('Synced with the time alone today', () {
      expect(
        syncWords(l, SyncStatus(mainServer: server, lastReached: earlier), now),
        'Synced 08:26',
      );
    });

    test('a day before: the date, with its year, and the time', () {
      final w = syncWords(
        l,
        SyncStatus(mainServer: server, lastReached: yesterday),
        now,
      )!;
      expect(w, startsWith('Synced '));
      expect(w, contains('2026'));
      expect(w, contains('17:05'));
    });

    test('a change waiting: not synced, with when it last went through', () {
      expect(
        syncWords(
          l,
          SyncStatus(mainServer: server, lastReached: earlier, toSend: waiting),
          now,
        ),
        'Not synced, last synced 08:26',
      );
    });

    test('never through: Not synced', () {
      expect(
        syncWords(l, const SyncStatus(mainServer: server), now),
        'Not synced',
      );
    });
  });

  group('why', () {
    SyncStatus s({
      bool unreached = false,
      bool approval = false,
      bool withRefused = false,
    }) => SyncStatus(
      mainServer: server,
      lastReached: earlier,
      toSend: waiting,
      unreached: unreached,
      awaitingApproval: approval,
      refused: withRefused ? refused : const [],
    );

    test('none when synced or running', () {
      expect(
        syncWhy(
          SyncStatus(mainServer: server, lastReached: earlier),
          networkUp: true,
        ),
        isNull,
      );
      expect(
        syncWhy(
          const SyncStatus(mainServer: server, running: true),
          networkUp: false,
        ),
        isNull,
      );
    });

    test('out of reach first: no network, or not answering', () {
      final all = s(unreached: true, approval: true, withRefused: true);
      expect(syncWhy(all, networkUp: false), SyncWhy.noNetwork);
      expect(syncWhy(all, networkUp: true), SyncWhy.notAnswering);
    });

    test('then not approved, turned away, refused, anything else; failed '
        'when nothing is waiting', () {
      expect(
        syncWhy(s(approval: true, withRefused: true), networkUp: true),
        SyncWhy.notApproved,
      );
      expect(
        syncWhy(
          SyncStatus(
            mainServer: server,
            lastReached: earlier,
            toSend: waiting,
            turnedAway: true,
            refused: refused,
          ),
          networkUp: true,
        ),
        SyncWhy.turnedAway,
      );
      expect(syncWhy(s(withRefused: true), networkUp: true), SyncWhy.refused);
      expect(syncWhy(s(), networkUp: true), SyncWhy.notThrough);
      expect(
        syncWhy(
          SyncStatus(mainServer: server, lastReached: earlier, problem: 'x'),
          networkUp: true,
        ),
        SyncWhy.failed,
      );
    });
  });

  test('each refusal status in our words', () {
    expect(refusalWords(l, 400), l.syncWhyInvalid);
    expect(refusalWords(l, 422), l.syncWhyInvalid);
    expect(refusalWords(l, 403), l.syncWhyForbidden);
    expect(
      refusalWords(l, 403, yours: true),
      'The main server does not let you make this change.',
    );
    expect(refusalWords(l, 404), l.syncWhyMissing);
    expect(refusalWords(l, 410), l.syncWhyMissing);
    expect(refusalWords(l, 409), l.syncWhyClash);
    expect(refusalWords(l, 418), l.syncWhyOther);
    expect(
      {
        l.syncWhyInvalid,
        l.syncWhyForbidden,
        l.syncWhyMissing,
        l.syncWhyClash,
        l.syncWhyOther,
      },
      hasLength(5),
    );
  });

  test('each issue code in our words, before the status', () {
    // The status says one thing and the code another: the code wins.
    for (final c in [
      'invalid',
      'structure',
      'required',
      'value',
      'invariant',
      'code-invalid',
      'extension',
      'too-long',
      'business-rule',
    ]) {
      expect(refusalWords(l, 500, code: c), l.syncWhyInvalid, reason: c);
    }
    expect(refusalWords(l, 500, code: 'forbidden'), l.syncWhyForbidden);
    expect(
      refusalWords(l, 500, code: 'forbidden', yours: true),
      l.syncWhyForbiddenYou,
    );
    expect(refusalWords(l, 500, code: 'conflict'), l.syncWhyClash);
    // Codes that may be about another record, or about signing in: the
    // status decides (a missing value set behind a reference is 400 +
    // not-found in fhirant's bundle_handler).
    expect(refusalWords(l, 400, code: 'not-found'), l.syncWhyInvalid);
    expect(refusalWords(l, 404, code: 'not-found'), l.syncWhyMissing);
    expect(refusalWords(l, 410, code: 'deleted'), l.syncWhyMissing);
    expect(refusalWords(l, 500, code: 'duplicate'), l.syncWhyOther);
    for (final c in ['security', 'login', 'unknown', 'expired']) {
      expect(refusalWords(l, 500, code: c), l.syncWhyOther, reason: c);
    }
    // A code with no sentence of ours, or none: the status decides.
    expect(refusalWords(l, 409, code: 'exception'), l.syncWhyClash);
    expect(refusalWords(l, 403, code: 'processing'), l.syncWhyForbidden);
    expect(refusalWords(l, 500, code: 'processing'), l.syncWhyOther);
    expect(refusalWords(l, 500), l.syncWhyOther);
  });

  test("Details: the main server's code and diagnostics, else its reply as "
      'sent', () {
    RefusedChange r(String? code, String? diagnostics) => (
      key: 'Patient/p1',
      versionId: '1',
      savedBy: 'a',
      status: 403,
      answer: '{"resourceType":"OperationOutcome"}',
      code: code,
      diagnostics: diagnostics,
      since: earlier,
      last: earlier,
    );
    expect(
      answerDetails(r('forbidden', 'not authorized for PUT Patient/p1')),
      'forbidden: not authorized for PUT Patient/p1',
    );
    expect(answerDetails(r(null, 'no code')), 'no code');
    expect(
      answerDetails(r('forbidden', '  ')),
      '{"resourceType":"OperationOutcome"}',
    );
    expect(
      answerDetails(r('forbidden', null)),
      '{"resourceType":"OperationOutcome"}',
    );
  });

  test('whose account: yours, by name, or no longer on this phone', () {
    final names = {'me': 'Achieng', 'ok': 'Okello'};
    expect(accountWords(l, 'me', 'me', names), 'Your account');
    expect(accountWords(l, 'ok', 'me', names), "Okello's account");
    expect(
      accountWords(l, 'gone', 'me', names),
      'Account of someone no longer on this phone',
    );
  });

  test('whose work (occupation and specialty): yours, by name, or no '
      'longer on this phone', () {
    final names = {'me': 'Achieng', 'ok': 'Okello'};
    expect(workWords(l, 'me', 'me', names), 'Your work');
    expect(workWords(l, 'ok', 'me', names), "Okello's work");
    expect(
      workWords(l, 'gone', 'me', names),
      'Work of someone no longer on this phone',
    );
  });

  test('each kind Scarab writes in words; any other, Other record', () {
    expect(kindWords(l, 'Patient'), 'Registration');
    expect(kindWords(l, 'RelatedPerson'), 'Caregiver');
    expect(kindWords(l, 'List'), 'Patient list');
    expect(kindWords(l, 'DocumentReference'), 'Note');
    expect(kindWords(l, 'Condition'), 'Other record');
  });
}
