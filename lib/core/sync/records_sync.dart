import 'dart:async';

import 'package:fhirant_server/fhirant_server.dart'
    show PersonSignInFailure, PhonePerson, SyncJob;
import 'package:flutter/foundation.dart';

/// Where this phone's records stand with the main server it joined, as
/// the store keeps it (the store's `syncState`): when they last went
/// through, when a sync was last tried, and why that try failed.
typedef MainServerSyncState = ({
  String mainServer,
  DateTime? lastReached,
  DateTime? lastTried,
  String? lastError,
});

/// What the Sync screen reads (Scarab SYNC-PLAN.md S5, on branch
/// sync-plan; the Settings line
/// "Last reached <time> · N changes waiting to be sent", Miami screens'
/// join-v2 draft).
@immutable
class SyncStatus {
  const SyncStatus({
    this.mainServer,
    this.running = false,
    this.lastReached,
    this.lastTried,
    this.problem,
    this.waiting = const [],
    this.refused = const [],
    this.settled = const [],
  });

  /// The main server this phone joined, or null when it has joined none
  /// (then nothing is synced).
  final String? mainServer;

  /// Whether a sync is running now.
  final bool running;

  /// When the records last went through to the main server.
  final DateTime? lastReached;

  /// When a sync was last tried.
  final DateTime? lastTried;

  /// Why the last sync did not get through, or null when it did: nobody
  /// on the phone can sign in there yet, the main server cannot be
  /// reached, a request ran out of time.
  final String? problem;

  /// From the last sync this session: records held back here because who
  /// saved them cannot send them up yet (`Type/id: why`): not yet approved
  /// at the main server, not recorded, or not allowed to write them there.
  final List<String> waiting;

  /// Records the main server or this phone refused to write, with the
  /// answer; tried again at the next sync.
  final List<String> refused;

  /// Fields both sides changed, each settled by the main server
  /// (`Type/id field: kept here|kept from below`, "here" being the main
  /// server).
  final List<String> settled;
}

/// The records sync of one signed-in session (Scarab SYNC-PLAN.md S3): a
/// sync with the main server when the session opens and after each save,
/// as the people on the phone; no timer. A save while a sync runs is sent
/// by one more sync right after, since the running one may have read past
/// it. Ended with the session by [stop]: the session's requests are called
/// off, and the store is closed only once the sync has ended.
class RecordsSync {
  RecordsSync({
    required this._state,
    required this._people,
    required this._start,
    required this._record,
  });

  /// Where the records stand, as the store keeps it.
  final Future<MainServerSyncState?> Function() _state;

  /// The people on the phone, the one signed in first.
  final Future<List<PhonePerson>> Function() _people;

  /// Starts one sync as the people, its requests called off when the
  /// future given completes.
  final Future<SyncJob?> Function(List<PhonePerson>, Future<void>) _start;

  /// Records a sync's end in the store, with why it failed.
  final Future<void> Function(String mainServer, {String? error}) _record;

  /// What the Sync screen reads.
  ValueListenable<SyncStatus> get status => _status;
  final ValueNotifier<SyncStatus> _status = ValueNotifier(const SyncStatus());

  final _callOff = Completer<void>();
  Future<void>? _running;
  var _again = false;
  var _stopped = false;

  /// Syncs now, or once more after the sync running now. Nothing once
  /// [stop] was called.
  void request() {
    if (_stopped) return;
    if (_running != null) {
      _again = true;
      return;
    }
    _running = _runs()
        .catchError((Object e, StackTrace s) {
          FlutterError.reportError(
            FlutterErrorDetails(
              exception: e,
              stack: s,
              library: 'scarab records sync',
            ),
          );
        })
        .whenComplete(() => _running = null);
  }

  /// Ends syncing for this session: calls off the requests under way and
  /// completes once the sync running now, if any, has ended. Never fails.
  Future<void> stop() async {
    _stopped = true;
    if (!_callOff.isCompleted) _callOff.complete();
    await _running;
  }

  /// Completes once no sync runs, nor one more is due.
  Future<void> get idle async {
    for (var r = _running; r != null; r = _running) {
      await r;
    }
  }

  Future<void> _runs() async {
    do {
      _again = false;
      await _once();
    } while (_again && !_stopped);
  }

  Future<void> _once() async {
    final before = await _state();
    if (before == null) {
      _status.value = const SyncStatus();
      return;
    }
    _status.value = _from(before, running: true, last: _status.value);
    String? problem;
    SyncJob? job;
    try {
      job = await _start(await _people(), _callOff.future);
      if (job == null) {
        problem = 'Another sync of this phone is still running.';
        // Tried again with the next save or sign-in.
      } else {
        await job.done;
        problem = job.error;
      }
    } on PersonSignInFailure catch (e) {
      problem = e.message;
    } on Object catch (e, s) {
      // A run that failed is recorded whatever failed it; one that failed
      // on a fault in the code is also reported as one.
      problem = '$e';
      if (e is Error) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: e,
            stack: s,
            library: 'scarab records sync',
          ),
        );
      }
    }
    if (_stopped && problem != null) {
      problem = 'Stopped when the phone locked: $problem';
    }
    await _record(before.mainServer, error: problem);
    final after = await _state() ?? before;
    final report = job?.report;
    _status.value = SyncStatus(
      mainServer: after.mainServer,
      lastReached: after.lastReached,
      lastTried: after.lastTried,
      problem: problem,
      waiting: List.unmodifiable(report?.waiting ?? const <String>[]),
      refused: List.unmodifiable(report?.failures ?? const <String>[]),
      settled: List.unmodifiable(report?.conflicts ?? const <String>[]),
    );
  }

  static SyncStatus _from(
    MainServerSyncState s, {
    required bool running,
    required SyncStatus last,
  }) => SyncStatus(
    mainServer: s.mainServer,
    running: running,
    lastReached: s.lastReached,
    lastTried: s.lastTried,
    problem: s.lastError,
    waiting: last.waiting,
    refused: last.refused,
    settled: last.settled,
  );
}
