// When the records sync runs, with fakes for the store and the main
// server: once when asked, once more after a run when asked during it
// (a save the running sync may have read past), never after stop, and
// stop waits for the run under way (Scarab SYNC-PLAN.md S3; the session's
// lock closes the store only after).

import 'dart:async';
import 'dart:io' show SocketException;
import 'dart:math' show Random;

import 'package:fhirant_server/fhirant_server.dart'
    show
        LiveApplied,
        LiveClosed,
        LiveConnected,
        LiveEvent,
        LiveSyncNeeded,
        LiveSyncReason,
        LiveSynced,
        NudgeChanged,
        NudgeConnected,
        NudgeEnded,
        NudgeEvent,
        PersonSignInFailure,
        PersonSignInReason,
        PhonePerson,
        SyncJob,
        SyncReport;
import 'package:flutter/foundation.dart' show FlutterError, FlutterErrorDetails;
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

  /// Each live updates opened, newest last.
  final List<StreamController<LiveEvent>> lives = [];

  /// Completes each live cancel; held open until completed, to show stop
  /// waits for it.
  Completer<void>? holdCancel;
  int cancels = 0;

  /// Holds each live open until completed.
  Completer<void>? holdOpen;

  /// The try count each reopen wait was asked for, in order.
  final List<int> waits = [];

  /// The network coming back: add to it to fire.
  final wake = StreamController<void>.broadcast();

  /// Each listening for approval opened, newest last.
  final List<StreamController<NudgeEvent>> nudges = [];
  int nudgeCancels = 0;

  /// Holds each read of the sync state until completed.
  Completer<void>? holdState;
  Object? throwOnState;

  RecordsSync sync({Duration reopenAfter = Duration.zero}) => RecordsSync(
    live: (person, callOff) async {
      await holdOpen?.future;
      final c = StreamController<LiveEvent>(
        onCancel: () async {
          cancels++;
          await holdCancel?.future;
        },
      );
      lives.add(c);
      return c.stream;
    },
    watchApprovals: (callOff) async {
      final c = StreamController<NudgeEvent>(onCancel: () => nudgeCancels++);
      nudges.add(c);
      return c.stream;
    },
    reopenAfter: (tries) {
      waits.add(tries);
      return reopenAfter;
    },
    wake: wake.stream,
    state: () async {
      await holdState?.future;
      // ignore: only_throw_errors
      if (throwOnState case final e?) throw e;
      return joined == null
          ? null
          : (
              mainServer: joined!,
              lastReached: null,
              lastTried: null,
              lastError: null,
            );
    },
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
  group('draft notes that lost in a sync', () {
    final at = DateTime.utc(2026, 12, 31, 8);
    WaitingChange waiting(String key, String version, {String? by}) =>
        (key: key, versionId: version, savedAt: at, savedBy: by ?? _person.id);

    test('a note of the person\u2019s with unsent versions that the main '
        'server settled against the phone is kept, with its first and last '
        'unsent version, until dealt with', () async {
      final f = _Fake()
        ..release.complete()
        ..toSend = [
          waiting('DocumentReference/mine', '2'),
          waiting('DocumentReference/mine', '3'),
          waiting('DocumentReference/others', '2', by: 'urn:uuid:other'),
          waiting('DocumentReference/won', '2'),
          waiting('Patient/p1', '2'),
        ];
      final s = f.sync()..request();
      await s.idle;
      await s.openLiveNow();
      f.toSend = const [];
      f.lives.last.add(
        LiveSynced(
          SyncReport()
            ..conflicts.addAll([
              'DocumentReference/mine date: kept here',
              'DocumentReference/mine content: kept here',
              'DocumentReference/others content: kept here',
              'DocumentReference/won content: kept from below',
              'DocumentReference/sent content: kept here',
              'Patient/p1 name: kept here',
            ]),
        ),
      );
      await pumpEventQueue();
      const lost = (key: 'DocumentReference/mine', first: '2', last: '3');
      expect(s.lostDrafts.value, [lost]);
      // The next sync, which reports nothing, leaves it.
      f.lives.last.add(LiveSynced(SyncReport()));
      await pumpEventQueue();
      expect(s.lostDrafts.value, [lost]);
      s.draftHandled(lost);
      expect(s.lostDrafts.value, isEmpty);
      await s.stop();
    });
  });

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

  group('live updates', () {
    test('bound: shown as live; ended by a broken line: shown as not, and '
        'opened again', () async {
      final f = _Fake();
      final s = f.sync();
      await s.openLiveNow();
      expect(f.lives, hasLength(1));
      f.lives.last.add(const LiveConnected());
      await pumpEventQueue();
      expect(s.status.value.live, isTrue);
      f.lives.last.add(
        const LiveSyncNeeded(LiveSyncReason.serverClosed, 'closed'),
      );
      await f.lives.last.close();
      await pumpEventQueue();
      expect(s.status.value.live, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(f.lives, hasLength(2));
      await s.stop();
    });

    for (final reason in [
      LiveSyncReason.gap,
      LiveSyncReason.heartbeatsMissed,
      LiveSyncReason.serverClosed,
      LiveSyncReason.syncFailed,
      LiveSyncReason.unreachable,
    ]) {
      test('ended with ${reason.name}: opened again', () async {
        final f = _Fake();
        final s = f.sync();
        await s.openLiveNow();
        f.lives.last.add(LiveSyncNeeded(reason, reason.name));
        await f.lives.last.close();
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(f.lives, hasLength(2));
        await s.stop();
      });
    }

    for (final reason in [
      LiveSyncReason.refused,
      LiveSyncReason.accessEnded,
    ]) {
      test('ended with ${reason.name}: not opened again by itself', () async {
        final f = _Fake();
        final s = f.sync();
        await s.openLiveNow();
        f.lives.last.add(LiveSyncNeeded(reason, reason.name));
        await f.lives.last.close();
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(f.lives, hasLength(1));
        // Nor by a sync that did not reach the main server.
        f.release.complete();
        s.request();
        await s.idle;
        await pumpEventQueue();
        expect(f.lives, hasLength(1));
        await s.stop();
      });
    }

    test('each reopen waits longer; their sync, or the network coming '
        'back, starts the waits again', () async {
      final f = _Fake();
      final s = f.sync();
      await s.openLiveNow();
      Future<void> breakLine() async {
        final live = f.lives.last
          ..add(const LiveSyncNeeded(LiveSyncReason.gap, 'gap'));
        await live.close();
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }

      await breakLine();
      await breakLine();
      await breakLine();
      expect(f.waits, [0, 1, 2]);
      f.lives.last.add(LiveSynced(SyncReport()));
      await pumpEventQueue();
      await breakLine();
      expect(f.waits, [0, 1, 2, 0]);
      await breakLine();
      f.wake.add(null);
      await pumpEventQueue();
      await breakLine();
      expect(f.waits, [0, 1, 2, 0, 1, 0]);
      f.release.complete();
      await s.stop();
    });

    test('what is read after an update: stop waits for it, and a fault in '
        'it is reported, not thrown', () async {
      final errors = <FlutterErrorDetails>[];
      final before = FlutterError.onError;
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = before);
      final f = _Fake();
      final s = f.sync();
      await s.openLiveNow();
      f.holdState = Completer<void>();
      f.lives.last.add(LiveApplied(const ['Patient/p1'], _emptyReport));
      await pumpEventQueue();
      var stopped = false;
      final stopping = s.stop().then((_) => stopped = true);
      await pumpEventQueue();
      expect(stopped, isFalse);
      f.throwOnState = StateError('store closed');
      f.holdState!.complete();
      await stopping;
      expect(errors.single.exception, isA<StateError>());
    });

    test('a save while live updates end, waiting for what they write: no '
        'problem shown, and it goes up once they have ended', () async {
      final f = _Fake()
        ..release.complete()
        ..holdCancel = Completer<void>();
      final s = f.sync(reopenAfter: const Duration(seconds: 10));
      await s.openLiveNow();
      final live = f.lives.last
        ..add(const LiveSyncNeeded(LiveSyncReason.refused, 'no'));
      unawaited(live.close());
      await pumpEventQueue();
      s.request();
      await pumpEventQueue();
      expect(f.starts, 1);
      expect(f.recorded, isEmpty);
      expect(s.status.value.problem, isNull);
      f.holdCancel!.complete();
      await pumpEventQueue();
      await s.idle;
      expect(f.starts, 2);
      await s.stop();
    });

    test('ended on their own while a sync of theirs still writes: stop '
        'waits for it before the store closes', () async {
      final f = _Fake()..holdCancel = Completer<void>();
      final s = f.sync(reopenAfter: const Duration(seconds: 1));
      await s.openLiveNow();
      final live = f.lives.last
        ..add(const LiveSyncNeeded(LiveSyncReason.serverClosed, 'closed'));
      unawaited(live.close());
      await pumpEventQueue();
      expect(f.cancels, 1);
      var stopped = false;
      final stopping = s.stop().then((_) => stopped = true);
      await pumpEventQueue();
      expect(stopped, isFalse);
      f.holdCancel!.complete();
      await stopping;
      expect(f.lives, hasLength(1));
    });

    test(
      'a save held for an update goes up when live updates end instead',
      () async {
        final f = _Fake()..release.complete();
        final s = f.sync();
        await s.openLiveNow();
        s.request();
        await pumpEventQueue();
        expect(f.starts, 1);
        // A held save is one due: idle waits for it.
        var idle = false;
        final waiting = s.idle.then((_) => idle = true);
        await pumpEventQueue();
        expect(idle, isFalse);
        f.lives.last.add(
          const LiveSyncNeeded(LiveSyncReason.accessEnded, 'ended'),
        );
        await f.lives.last.close();
        await waiting;
        expect(f.starts, 2);
        await s.stop();
      },
    );

    test('stopped while they are being opened: opened, then cancelled at '
        'once, and stop waits for it', () async {
      final f = _Fake()..holdOpen = Completer<void>();
      final s = f.sync();
      unawaited(s.openLiveNow());
      await pumpEventQueue();
      var stopped = false;
      final stopping = s.stop().then((_) => stopped = true);
      await pumpEventQueue();
      expect(stopped, isFalse);
      f.holdOpen!.complete();
      await stopping;
      expect(f.lives, hasLength(1));
      expect(f.cancels, 1);
    });

    test('closed here (signed out): not opened again', () async {
      final f = _Fake();
      final s = f.sync();
      await s.openLiveNow();
      f.lives.last.add(const LiveClosed());
      await f.lives.last.close();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(f.lives, hasLength(1));
      await s.stop();
    });

    test('a record kept here because it changed here goes up once an '
        'update is taken', () async {
      final f = _Fake()..release.complete();
      final s = f.sync();
      await s.openLiveNow();
      f.lives.last.add(
        LiveApplied(const [], SyncReport()..retryLater.add('Patient/p1')),
      );
      await pumpEventQueue();
      expect(f.starts, 1);
      await s.stop();
    });

    test('an update taken with nothing waiting starts no sync, and the Sync '
        'page is read again', () async {
      final f = _Fake()..release.complete();
      final s = f.sync();
      await s.openLiveNow();
      f.lives.last.add(LiveApplied(const ['Patient/p1'], _emptyReport));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(f.starts, 0);
      expect(s.status.value.mainServer, 'https://main.example');
      await s.stop();
    });

    test('a save while live updates hold the store shows no problem, and '
        'goes up after the update is taken', () async {
      final f = _Fake()..release.complete();
      final s = f.sync();
      await s.openLiveNow();
      // The fake's start finds a sync running (null), as a save's does
      // while an update is being taken.
      s.request();
      await pumpEventQueue();
      expect(f.starts, 1);
      expect(s.status.value.problem, isNull);
      expect(f.recorded, isEmpty);
      f.lives.last.add(LiveApplied(const ['Patient/p2'], _emptyReport));
      await pumpEventQueue();
      expect(f.starts, 2);
      await s.stop();
    });

    test(
      'after the live sync ran, what it did is shown and recorded',
      () async {
        final f = _Fake();
        final s = f.sync();
        await s.openLiveNow();
        f.lives.last.add(LiveSynced(SyncReport()));
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(f.recorded, [null]);
        expect(s.status.value.problem, isNull);
        await s.stop();
      },
    );

    test('stop cancels live updates and waits for the cancel; nothing opens '
        'after', () async {
      final f = _Fake()..holdCancel = Completer<void>();
      final s = f.sync(reopenAfter: const Duration(milliseconds: 20));
      await s.openLiveNow();
      var stopped = false;
      final stopping = s.stop().then((_) => stopped = true);
      await pumpEventQueue();
      expect(f.cancels, 1);
      expect(stopped, isFalse);
      f.holdCancel!.complete();
      await stopping;
      await s.openLiveNow();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(f.lives, hasLength(1));
    });

    test('a broken line while stopping opens nothing', () async {
      final f = _Fake();
      final s = f.sync(reopenAfter: const Duration(milliseconds: 20));
      await s.openLiveNow();
      final live = f.lives.last
        ..add(const LiveSyncNeeded(LiveSyncReason.serverClosed, 'closed'));
      unawaited(live.close());
      await s.stop();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(f.lives, hasLength(1));
    });

    test("the wait before opening again starts as Socket.IO's (500-1500 ms, "
        'then 1000-3000 ms), doubles, and is at most 64 s', () {
      final random = Random(7);
      for (var i = 0; i < 2000; i++) {
        int ms(int tries) =>
            RecordsSync.reopenWait(tries, random).inMilliseconds;
        expect(ms(0), inInclusiveRange(500, 1500));
        expect(ms(1), inInclusiveRange(1000, 3000));
        expect(ms(2), inInclusiveRange(2000, 6000));
        expect(ms(5), inInclusiveRange(16000, 48000));
        expect(ms(6), inInclusiveRange(32000, 64000));
        expect(ms(7), inInclusiveRange(64000, 64000));
        expect(ms(40), 64000);
      }
    });
  });

  group('waiting for approval', () {
    PersonSignInFailure waiting() =>
        PersonSignInFailure('waiting', reason: PersonSignInReason.waiting);

    /// Lets the listening's open and its events run.
    Future<void> settle() async {
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    test(
      'listens while she waits; each nudge syncs; approved, it stops',
      () async {
        final f = _Fake()..throwOnStart = waiting();
        final s = f.sync()..request();
        await s.idle;
        await settle();
        expect(f.nudges, hasLength(1));
        expect(s.watchingApprovals, isTrue);

        // Bound: whatever was decided before is asked about now.
        f.nudges.single.add(const NudgeConnected());
        await settle();
        await s.idle;
        expect(f.starts, 2);

        // Approved: the nudge's sync no longer finds her waiting.
        f
          ..throwOnStart = null
          ..release.complete();
        f.nudges.single.add(const NudgeChanged());
        await settle();
        await s.idle;
        await settle();
        expect(f.starts, 3);
        expect(s.status.value.awaitingApproval, isFalse);
        expect(s.watchingApprovals, isFalse);
        expect(f.nudgeCancels, 1);
        expect(f.nudges, hasLength(1), reason: 'not opened again');
      },
    );

    test('not waiting: never listens', () async {
      final f = _Fake()..release.complete();
      final s = f.sync()..request();
      await s.idle;
      await settle();
      expect(f.nudges, isEmpty);
    });

    test('a line that broke opens again after the growing wait', () async {
      final f = _Fake()..throwOnStart = waiting();
      final s = f.sync()..request();
      await s.idle;
      await settle();
      f.nudges.single.add(
        const NudgeEnded(LiveSyncReason.heartbeatsMissed, 'quiet'),
      );
      await settle();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await settle();
      expect(f.nudges, hasLength(2));
      expect(f.waits, contains(0));
      expect(s.watchingApprovals, isTrue);
      await s.stop();
    });

    test('the main server said no: not opened again until a sync finds her '
        'waiting', () async {
      final f = _Fake()..throwOnStart = waiting();
      final s = f.sync()..request();
      await s.idle;
      await settle();
      f.nudges.single.add(
        const NudgeEnded(LiveSyncReason.refused, 'not registered'),
      );
      await settle();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await settle();
      expect(f.nudges, hasLength(1));
      expect(s.watchingApprovals, isFalse);

      s.request();
      await s.idle;
      await settle();
      expect(f.nudges, hasLength(2));
      await s.stop();
    });

    test('a sync refused for another reason, or not reaching the main '
        'server, keeps the listening; it still opens again after', () async {
      final f = _Fake()..throwOnStart = waiting();
      final s = f.sync()..request();
      await s.idle;
      await settle();
      // A 429 from the sign-in: fhirant reason "other".
      f.throwOnStart = PersonSignInFailure('Too many requests');
      s.request();
      await s.idle;
      await settle();
      expect(s.watchingApprovals, isTrue);
      // Not reached at all.
      f.throwOnStart = const SocketException('no route');
      s.request();
      await s.idle;
      await settle();
      expect(s.watchingApprovals, isTrue);
      // The main server went away: the listening ends, and opens again.
      f.nudges.single.add(
        const NudgeEnded(LiveSyncReason.unreachable, 'gone'),
      );
      await settle();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await settle();
      expect(f.nudges, hasLength(2));
      await s.stop();
    });

    test('binding does not start the waits again; a change does', () async {
      final f = _Fake()..throwOnStart = waiting();
      final s = f.sync()..request();
      await s.idle;
      await settle();
      for (var i = 0; i < 3; i++) {
        f.nudges.last
          ..add(const NudgeConnected())
          ..add(const NudgeEnded(LiveSyncReason.serverClosed, 'closed'));
        await settle();
        await s.idle;
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await settle();
      }
      expect(f.waits, [0, 1, 2]);
      f.nudges.last
        ..add(const NudgeChanged())
        ..add(const NudgeEnded(LiveSyncReason.serverClosed, 'closed'));
      await settle();
      await s.idle;
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await settle();
      expect(f.waits, [0, 1, 2, 0]);
      await s.stop();
    });

    test('the phone removed there: not opened again', () async {
      final f = _Fake()..throwOnStart = waiting();
      final s = f.sync()..request();
      await s.idle;
      await settle();
      f.nudges.single.add(
        const NudgeEnded(LiveSyncReason.accessEnded, 'removed'),
      );
      await settle();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await settle();
      expect(f.nudges, hasLength(1));
      expect(s.watchingApprovals, isFalse);
      await s.stop();
    });

    test('stop ends the listening', () async {
      final f = _Fake()..throwOnStart = waiting();
      final s = f.sync()..request();
      await s.idle;
      await settle();
      await s.stop();
      expect(f.nudgeCancels, 1);
      expect(s.watchingApprovals, isFalse);
    });
  });
}

final _emptyReport = SyncReport();
