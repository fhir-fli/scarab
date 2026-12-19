// When the records sync runs, with fakes for the store and the main
// server: once when asked, once more after a run when asked during it
// (a save the running sync may have read past), never after stop, and
// stop waits for the run under way (Scarab SYNC-PLAN.md S3; the session's
// lock closes the store only after).

import 'dart:async';

import 'package:fhirant_server/fhirant_server.dart'
    show PersonSignInFailure, PersonSignInReason, PhonePerson, SyncJob;
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/sync/records_sync.dart';

const _person = PhonePerson(
  id: 'urn:uuid:00000000-0000-4000-8000-000000000001',
  name: 'Achieng',
);

/// A store that has joined [joined], and a main server whose every start
/// waits for [release] (or the call-off) and then finds a sync already
/// running (null), so no real job is needed.
class _Fake {
  _Fake({this.joined = 'https://main.example'});

  final String? joined;
  int starts = 0;
  final List<String?> recorded = [];
  Completer<void> release = Completer<void>();
  Object? throwOnStart;
  final List<PhonePerson> startedAs = [];
  bool Function()? shouldStop;
  List<WaitingChange> toSend = const [];
  Object? throwOnToSend;
  List<RefusedChange> refused = const [];

  RecordsSync sync() => RecordsSync(
    state: () async => joined == null
        ? null
        : (
            mainServer: joined!,
            lastReached: null,
            lastTried: null,
            lastError: null,
          ),
    person: _person,
    start: (person, callOff, shouldStop) async {
      starts++;
      startedAs.add(person);
      this.shouldStop = shouldStop;
      // ignore: only_throw_errors
      if (throwOnStart case final e?) throw e;
      await Future.any([release.future, callOff]);
      return null as SyncJob?;
    },
    record: (mainServer, {error}) async => recorded.add(error),
    toSend: () async {
      // ignore: only_throw_errors
      if (throwOnToSend case final e?) throw e;
      return joined == null ? null : toSend;
    },
    refusedChanges: () async => refused,
    unreached: () => false,
  );
}

void main() {
  test('asked once, it syncs once', () async {
    final f = _Fake()..release.complete();
    final s = f.sync()..request();
    await s.idle;
    expect(f.starts, 1);
    expect(f.recorded, hasLength(1));
  });

  test('it syncs as the person signed in, and no one else', () async {
    final f = _Fake()..release.complete();
    final s = f.sync()..request();
    await s.idle;
    expect(f.startedAs, [_person]);
  });

  test('after a run it shows every change still to send, with who saved '
      'it and when', () async {
    final saved = DateTime.utc(2026, 12, 18, 8, 26);
    final f = _Fake()
      ..release.complete()
      ..toSend = [
        (
          key: 'Observation/1',
          versionId: '2',
          savedAt: saved,
          savedBy: 'urn:uuid:other',
        ),
      ];
    final s = f.sync()..request();
    await s.idle;
    expect(s.status.value.toSend.single.key, 'Observation/1');
    expect(s.status.value.toSend.single.savedBy, 'urn:uuid:other');
    expect(s.status.value.toSend.single.savedAt, saved);
  });

  test('asked again while it runs, it syncs once more after, however often '
      'asked', () async {
    final f = _Fake();
    final s = f.sync()..request();
    await pumpEventQueue();
    expect(f.starts, 1);
    s
      ..request()
      ..request()
      ..request();
    f.release.complete();
    await s.idle;
    expect(f.starts, 2);
  });

  test('with no main server joined, nothing is started or recorded', () async {
    final f = _Fake(joined: null);
    final s = f.sync()..request();
    await s.idle;
    expect(f.starts, 0);
    expect(f.recorded, isEmpty);
    expect(s.status.value.mainServer, isNull);
  });

  test('stop calls off the run under way and waits for it to end', () async {
    final f = _Fake();
    final s = f.sync()..request();
    await pumpEventQueue();
    expect(f.starts, 1);
    // Never released: only the call-off ends the start.
    expect(f.shouldStop!(), isFalse);
    await s.stop().timeout(const Duration(seconds: 5));
    expect(f.recorded, hasLength(1));
    expect(f.recorded.single, startsWith('Stopped when the phone locked'));
    // Asked before each write (fhirant's shouldStop): no write after stop.
    expect(f.shouldStop!(), isTrue);
  });

  test('after stop, asking starts nothing, even one already due', () async {
    final f = _Fake();
    final s = f.sync()..request();
    await pumpEventQueue();
    s.request(); // one more due
    await s.stop();
    s.request();
    await s.idle;
    expect(f.starts, 1);
  });

  test(
    'nobody able to sign in there: the sync says why, and is not running',
    () async {
      final f = _Fake()
        ..throwOnStart = PersonSignInFailure('Nobody on this phone can sync');
      final s = f.sync()..request();
      await s.idle;
      expect(s.status.value.running, isFalse);
      expect(s.status.value.problem, 'Nobody on this phone can sync');
      expect(f.recorded, ['Nobody on this phone can sync']);
    },
  );

  test(
    'waiting for approval there is told by the code fhirant gives, for her or '
    'for all; any other refusal is not; and it clears with the next run',
    () async {
      Future<bool> waitingAfter(PersonSignInFailure failure) async {
        final f = _Fake()..throwOnStart = failure;
        final s = f.sync()..request();
        await s.idle;
        return s.status.value.awaitingApproval;
      }

      PersonSignInFailure refusal(PersonSignInReason reason) =>
          PersonSignInFailure('refused', reason: reason);
      expect(await waitingAfter(refusal(PersonSignInReason.waiting)), isTrue);
      for (final other in PersonSignInReason.values) {
        if (other == PersonSignInReason.waiting) continue;
        expect(await waitingAfter(refusal(other)), isFalse, reason: '$other');
      }
      // Hers, in the failure's list of people, is the one that counts.
      expect(
        await waitingAfter(
          // The whole refusal's own reason: "other", fhirant's default.
          PersonSignInFailure(
            'refused',
            people: {_person.id: refusal(PersonSignInReason.waiting)},
          ),
        ),
        isTrue,
      );
      expect(
        await waitingAfter(
          PersonSignInFailure(
            'refused',
            reason: PersonSignInReason.waiting,
            people: {_person.id: refusal(PersonSignInReason.refused)},
          ),
        ),
        isFalse,
      );
      // Approved meanwhile: the next run clears it.
      final f = _Fake()..throwOnStart = refusal(PersonSignInReason.waiting);
      final s = f.sync()..request();
      await s.idle;
      expect(s.status.value.awaitingApproval, isTrue);
      f
        ..throwOnStart = null
        ..release.complete();
      s.request();
      await s.idle;
      expect(s.status.value.awaitingApproval, isFalse);
    },
  );

  test(
    'turned away there (refused or deactivated) is told by code, for her '
    'or for all; no other reason is; and it clears with the next run',
    () async {
      Future<bool> turnedAwayAfter(PersonSignInFailure failure) async {
        final f = _Fake()..throwOnStart = failure;
        final s = f.sync()..request();
        await s.idle;
        return s.status.value.turnedAway;
      }

      PersonSignInFailure refusal(PersonSignInReason reason) =>
          PersonSignInFailure('refused', reason: reason);
      const away = {
        PersonSignInReason.refused,
        PersonSignInReason.deactivated,
      };
      for (final reason in PersonSignInReason.values) {
        expect(
          await turnedAwayAfter(refusal(reason)),
          away.contains(reason),
          reason: '$reason',
        );
      }
      expect(
        await turnedAwayAfter(
          PersonSignInFailure(
            'refused',
            people: {_person.id: refusal(PersonSignInReason.deactivated)},
          ),
        ),
        isTrue,
      );
      final f = _Fake()..throwOnStart = refusal(PersonSignInReason.refused);
      final s = f.sync()..request();
      await s.idle;
      expect(s.status.value.turnedAway, isTrue);
      f
        ..throwOnStart = null
        ..release.complete();
      s.request();
      await s.idle;
      expect(s.status.value.turnedAway, isFalse);
    },
  );

  test('a run that failed on a fault in the code is still recorded, and '
      'ends', () async {
    final f = _Fake()..throwOnStart = StateError('a fault');
    final s = f.sync()..request();
    await s.idle;
    expect(s.status.value.running, isFalse);
    expect(s.status.value.problem, contains('a fault'));
    expect(f.recorded, [contains('a fault')]);
  });

  test('changes waiting that cannot be read: the run still ends, and is '
      'recorded with why', () async {
    final f = _Fake()
      ..release.complete()
      ..throwOnToSend = StateError('a record here cannot be read');
    final s = f.sync()..request();
    await s.idle;
    expect(s.status.value.running, isFalse);
    expect(f.recorded, hasLength(1));
    expect(s.status.value.problem, isNotNull);
  });

  test('it shows itself running while it runs', () async {
    final f = _Fake();
    final s = f.sync()..request();
    await pumpEventQueue();
    expect(s.status.value.running, isTrue);
    expect(s.status.value.mainServer, 'https://main.example');
    f.release.complete();
    await s.idle;
    expect(s.status.value.running, isFalse);
  });
}
