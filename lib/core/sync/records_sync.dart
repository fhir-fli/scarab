import 'dart:async';
import 'dart:io' show SocketException, TlsException;
import 'dart:math' show Random, min;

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
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' show ClientException;

/// Where this phone's records stand with the main server it joined, as
/// the store keeps it (the store's `syncState`): when a sync with it last
/// completed (fhirant's `lastCompleted`), when a sync was last tried, and
/// why that try failed.
typedef MainServerSyncState = ({
  String mainServer,
  DateTime? lastReached,
  DateTime? lastTried,
  String? lastError,
});

/// A change saved on this phone that has not gone up to the main server
/// yet (fhirant `WaitingChange`): the record (`Type/id`), its version here,
/// when it was saved, and who saved it (a person's id; null when not
/// recorded).
typedef WaitingChange = ({
  String key,
  String versionId,
  DateTime savedAt,
  String? savedBy,
});

/// A change of this phone the main server refused, kept until it goes
/// through and tried again at every sync (fhirant `SyncRefusal`, #185): the
/// record (`Type/id`), its version here, who saved it (null when not
/// recorded), the main server's status and answer, when it was first
/// refused and when last. Kept only for a 4xx about that one change, other
/// than 401, 408, 412 and 429.
typedef RefusedChange = ({
  String key,
  String versionId,
  String? savedBy,
  int status,
  String answer,
  String? code,
  String? diagnostics,
  DateTime since,
  DateTime last,
});

/// A draft note this phone had saved that lost, whole, to a later save
/// from another device when a sync sent it up (hipaa-program
/// REQUEST-scarab item 17 d): the record (`DocumentReference/id`), and the
/// first and last of this phone's versions of it that had not gone up
/// when that sync began. The version before [first] is the one both
/// devices started from; the main server's is the record as it is here
/// now. All three are in this phone's history of the record.
typedef LostDraft = ({String key, String first, String last});

/// What the sync status words and the Sync page read (sync-v1, agreed by
/// Grey 2026-12-18 with Miami screens: "Synced 08:26", "Not synced, last
/// synced 07:15", "Sending"; the Sync page lists the refused changes, then
/// each waiting change with when it was saved and by whom).
@immutable
class SyncStatus {
  const SyncStatus({
    this.mainServer,
    this.running = false,
    this.lastReached,
    this.lastTried,
    this.problem,
    this.unreached = false,
    this.awaitingApproval = false,
    this.turnedAway = false,
    this.toSend = const [],
    this.refused = const [],
    this.settled = const [],
    this.live = false,
  });

  /// Whether live updates from the main server are coming in now: the
  /// socket is bound (fhirant LiveConnected) and has not ended.
  final bool live;

  /// The main server this phone joined, or null when it has joined none
  /// (then nothing is synced).
  final String? mainServer;

  /// Whether a sync is running now.
  final bool running;

  /// When a sync with the main server last completed (fhirant
  /// `MainServerSync.lastCompleted`): when the phone last heard from it.
  /// Changes it refused or still holds do not stop a sync completing, so
  /// this is not "all sent": [synced] says that.
  final DateTime? lastReached;

  /// When a sync was last tried.
  final DateTime? lastTried;

  /// Why the last sync did not get through, or null when it did: nobody
  /// on the phone can sign in there yet, the main server cannot be
  /// reached, a request ran out of time.
  final String? problem;

  /// Whether the last sync failed because the main server could not be
  /// reached at all: no connection, no TLS handshake, or no answer in
  /// time, before it said anything. Not a refusal, nor a sign-in it
  /// turned down.
  final bool unreached;

  /// Whether everything on this phone is on the main server as of the
  /// last sync, which went through: nothing waiting, whoever saved it, and
  /// nothing refused. A change another person saved waits for them to
  /// sign in, and still keeps this false: losing the phone would lose it
  /// (FHIRant 2026-12-19; UI-EVIDENCE §16a). Never true while a sync runs.
  bool get synced =>
      mainServer != null &&
      !running &&
      problem == null &&
      lastReached != null &&
      toSend.isEmpty &&
      refused.isEmpty;

  /// Whether the main server has not yet let the signed-in person in:
  /// someone who can add people there has still to approve them on this
  /// phone (fhirant's PersonSignInReason.waiting, by code, not by words).
  final bool awaitingApproval;

  /// Whether the main server turned the signed-in person away on this
  /// phone: refused or deactivated there (fhirant's PersonSignInReason
  /// refused and deactivated, by code).
  final bool turnedAway;

  /// Every change saved on this phone not yet at the main server, whoever
  /// saved it, read from the store after each sync, the first at sign-in:
  /// a person's own are sent while they are signed in, and the others'
  /// wait here for them.
  final List<WaitingChange> toSend;

  /// The changes the main server refused, kept on the phone until they go
  /// through (fhirant #185). Each is also among [toSend]: shown apart.
  final List<RefusedChange> refused;

  /// Fields both sides changed, each settled by the main server
  /// (`Type/id field: kept here|kept from below`, "here" being the main
  /// server).
  final List<String> settled;
}

/// The records sync of one signed-in session (Scarab SYNC-PLAN.md S3): a
/// sync with the main server when the session opens and after each save,
/// as the person signed in (Grey 2026-12-18: a person is synced only while
/// signed in); no sync on a timer (SYNC-PLAN S3). Also each time [wake]
/// fires: the network coming back, S3's "catch up on reconnect". A save
/// while a sync runs is sent by one more sync right after, since the
/// running one may have read past it. Ended with the session by [stop]:
/// the session's requests are called off, live updates are cancelled, and
/// the store is closed only once both have ended.
///
/// Live updates (SYNC-PLAN F2, fhirant `MainServerSync.live`, #203): after
/// a sync that reached the main server, the open socket brings down each
/// record as it changes there. fhirant never reconnects by itself; here,
/// when they end:
/// - the line broke, a number was skipped, the sync it runs failed, or
///   the main server could not be reached (gap, heartbeatsMissed,
///   serverClosed, syncFailed, unreachable): opened again after a wait
///   that grows, with some randomness, from Socket.IO's client defaults
///   (1 s doubling, randomization 0.5, no limit on tries) to at most 64 s
///   ([reopenWait]); the network coming back starts the waits again;
/// - the main server said no, or the person's access ended (refused,
///   accessEnded): another try would be refused the same way, and would
///   spend the main server's 10 sign-ins a minute, so they open again
///   only after a sync that reached it, or the network coming back;
/// - closed here (LiveClosed): not opened again.
///
/// Approval (fhirant `MainServerSync.watchApprovals`, #208; Grey
/// 2026-12-24): while a sync finds the person waiting for the main server
/// to approve them on this phone, the phone listens there as itself. Each
/// nudge (bound, or something changed) runs a sync, whose sign-in says
/// what was decided; a sync that reaches the main server and finds them
/// no longer waiting stops the listening. It ends and opens again as live
/// updates do: after the same growing wait, except when the main server
/// said no or the phone was removed. The nudge says nothing of who or
/// what, so it cannot approve anyone (HL7 Subscriptions Backport,
/// "empty" payloads).
///
/// A save is sent at once as before; one made while an update is being
/// taken (the store's sync lease held) goes up once it is taken.
class RecordsSync {
  RecordsSync({
    required this._state,
    required this._person,
    required this._start,
    required this._record,
    required this._toSend,
    required this._refusedChanges,
    required this._unreached,
    Stream<void>? wake,
    this._live,
    this._watchApprovals,
    Duration Function(int tries)? reopenAfter,
  }) : _reopenAfter = reopenAfter ?? _reopenWait {
    _woken = wake?.listen((_) {
      _liveTries = 0;
      _nudgeTries = 0;
      request();
    });
  }

  /// Listens, as this phone, for any change to who may sign in on it at
  /// the main server it joined, or null when it has joined none; its
  /// requests are called off when the future given completes.
  final Future<Stream<NudgeEvent>?> Function(Future<void> callOff)?
  _watchApprovals;

  /// The listening for approval, while open.
  StreamSubscription<NudgeEvent>? _nudgeRun;

  /// The listening being opened, or null.
  Future<void>? _nudgeOpening;

  /// Opens the listening again after it ended.
  Timer? _nudgeReopen;

  /// Ends in a row that another try may mend.
  var _nudgeTries = 0;

  /// Whether the person was waiting for approval when last the main server
  /// said: set by a sync that finds them waiting, cleared by one that signs
  /// them in or finds them turned away, and left alone by any other end.
  /// The status shown is not used: a run that could not reach the main
  /// server clears its flag (review, 2026-12-24).
  var _waiting = false;

  /// Whether the listening for approval is open now: for tests.
  @visibleForTesting
  bool get watchingApprovals => _nudgeRun != null;

  /// Opens live updates for the person, or null when the phone has joined
  /// no main server; cancelled when the future given completes.
  final Future<Stream<LiveEvent>?> Function(
    PhonePerson person,
    Future<void> callOff,
  )?
  _live;

  /// How long to wait before opening live updates again after the
  /// [tries]th end in a row that another try may mend.
  final Duration Function(int tries) _reopenAfter;

  /// Socket.IO's client defaults for the start and the randomness:
  /// reconnectionDelay 1000 ms, doubled each try, randomizationFactor 0.5
  /// (socket.io/docs/v4/client-options, read 2026-12-22: "1st attempt
  /// 500-1500 ms, 2nd 1000-3000 ms"). The most is [maxReopenWait], not
  /// Socket.IO's 5000 ms: a reopen may sign in again, and the main server
  /// allows 10 sign-ins a minute from one address, counting failed ones
  /// (fhirant authMaxRequests, shelf_rate_limiter counts every request;
  /// FHIRant session 2026-12-22). Capped at 5 s, retries reach 12 a
  /// minute.
  static Duration _reopenWait(int tries) => reopenWait(tries, _random);

  /// Google Cloud's typical most for a truncated exponential backoff,
  /// "32 or 64 seconds" (docs.cloud.google.com/model-armor/retry-strategy,
  /// read 2026-12-22). With 64 s, at most 7 tries fall in the first
  /// minute (0.5 + 1 + 2 + 4 + 8 + 16 + 32 s at the shortest), then about
  /// one a minute.
  static const maxReopenWait = Duration(seconds: 64);

  /// [_reopenWait] with the randomness given, for tests.
  @visibleForTesting
  static Duration reopenWait(int tries, Random random) {
    final ms = 1000.0 * (1 << min(tries, 20));
    final deviation = random.nextDouble() * 0.5 * ms;
    final jittered = random.nextBool() ? ms - deviation : ms + deviation;
    return Duration(
      milliseconds: min(jittered, maxReopenWait.inMilliseconds).round(),
    );
  }

  static final _random = Random();

  /// Opens live updates now, as a sync that reached the main server does:
  /// for tests, whose fake syncs reach nothing.
  @visibleForTesting
  Future<void> openLiveNow() => _openLive();

  /// The live updates open now; cancelled by [stop], dropped when they end.
  // ignore: cancel_subscriptions
  StreamSubscription<LiveEvent>? _liveRun;

  /// Live updates being opened (the store asked for them), or null.
  Future<void>? _liveOpening;

  /// The cancel of live updates that ended (their last event): it
  /// completes once nothing of them writes (fhirant), so [stop] waits for
  /// it before the store closes.
  Future<void>? _liveEnding;

  /// What the Sync page reads after an update or a live sync
  /// ([_afterLive]), one after another; [stop] waits for it, so nothing
  /// reads or writes the store after it closes (second review of live
  /// updates, 2026-12-22).
  Future<void> _liveAfter = Future.value();

  Timer? _reopen;
  var _liveTries = 0;

  /// Each status read after live updates gets a number; only the latest
  /// writes the status.
  var _liveReads = 0;

  /// A save's sync found the store's sync lease held by an update being
  /// taken: it goes up once that is taken.
  var _sendAfterTaken = false;

  /// Completes when a save held for live updates ([_sendAfterTaken]) has
  /// been asked for, so [idle] waits for it too.
  Completer<void>? _heldSent;

  void _sendHeld() {
    _sendAfterTaken = false;
    request();
    _heldSent?.complete();
    _heldSent = null;
  }

  /// The network's news; ends with [stop].
  StreamSubscription<void>? _woken;

  /// Where the records stand, as the store keeps it.
  final Future<MainServerSyncState?> Function() _state;

  /// The person signed in.
  final PhonePerson _person;

  /// Starts one sync as the person, its requests called off when the
  /// future given completes, and stopped before its next write once the
  /// function given answers true.
  final Future<SyncJob?> Function(
    PhonePerson person,
    Future<void> callOff,
    bool Function() shouldStop,
  )
  _start;

  /// The changes not yet at the main server, or null when the phone has
  /// joined none.
  final Future<List<WaitingChange>?> Function() _toSend;

  /// The changes the main server refused, kept here; empty when the phone
  /// has joined none.
  final Future<List<RefusedChange>> Function() _refusedChanges;

  /// Whether the run that just ended could not reach the main server once
  /// under way (the store's own record of its requests).
  final bool Function() _unreached;

  /// How many of the signed-in person's changes are waiting and could
  /// still go: theirs not yet at the main server, less those it refused
  /// (another try gets nothing for those; they stay on the Sync page).
  /// Read from the store now, not from the last run.
  Future<int> stillToSend() async {
    final waiting = await _toSend() ?? const <WaitingChange>[];
    final refused = {
      for (final r in await _refusedChanges())
        '${r.key}/_history/${r.versionId}',
    };
    return _mine(waiting).difference(refused).length;
  }

  /// The signed-in person's changes the main server has refused, each as
  /// its version's key. Read from the store now.
  Future<Set<String>> refusedOfMine() async => {
    for (final r in await _refusedChanges())
      if (r.savedBy == _person.id) '${r.key}/_history/${r.versionId}',
  };

  /// Syncs now, or once more after the sync running now, and completes
  /// with where things stand once no sync runs nor one more is due. After
  /// [stop], starts nothing.
  Future<SyncStatus> sendNow() async {
    request();
    await idle;
    return _status.value;
  }

  /// Records a sync's end in the store, with why it failed.
  final Future<void> Function(String mainServer, {String? error}) _record;

  /// What the Sync screen reads.
  ValueListenable<SyncStatus> get status => _status;
  final ValueNotifier<SyncStatus> _status = ValueNotifier(const SyncStatus());

  /// The signed-in person's draft notes that lost to another device's
  /// later save in a sync, each kept until [draftHandled]: a record of
  /// any other type that loses is taken whole, as agreed (Grey
  /// 2026-12-15), but a draft's losing words are words typed, and are
  /// put back by parts (draft_rebuild.dart; Grey 2026-12-31).
  ///
  /// [SyncStatus.settled] cannot serve: it holds the last sync's clashes
  /// only, and the next sync empties it (measured 2026-12-30: told in the
  /// sync that settled it, gone after the next).
  ValueListenable<List<LostDraft>> get lostDrafts => _lostDrafts;
  final ValueNotifier<List<LostDraft>> _lostDrafts = ValueNotifier(const []);

  /// [draft] has been dealt with: no longer among [lostDrafts].
  void draftHandled(LostDraft draft) {
    _lostDrafts.value = List.unmodifiable([
      for (final d in _lostDrafts.value)
        if (d != draft) d,
    ]);
  }

  /// The signed-in person's notes with versions not yet sent, as last
  /// read: record to its first and last unsent version.
  final Map<String, ({String first, String last})> _unsentNotes = {};

  /// Reads [_unsentNotes] from [waiting] (records in key order, versions
  /// oldest first: fhirant `changesWaiting`). Not changed when the list
  /// could not be read.
  void _rememberNotes(List<WaitingChange>? waiting) {
    if (waiting == null) return;
    _unsentNotes.clear();
    for (final w in waiting) {
      if (!w.key.startsWith('DocumentReference/')) continue;
      if (w.savedBy != _person.id) continue;
      final first = _unsentNotes[w.key]?.first ?? w.versionId;
      _unsentNotes[w.key] = (first: first, last: w.versionId);
    }
  }

  static final _keptHere = RegExp(r'^(DocumentReference/\S+) .*: kept here$');

  /// Adds to [lostDrafts] each note in [report] that the main server
  /// settled against this phone (`kept here`, "here" being the main
  /// server) and that had unsent versions of the signed-in person's when
  /// the sync began. Called before the unsent versions are read again.
  void _noteLost(SyncReport? report) {
    if (report == null || _stopped) return;
    final lost = [..._lostDrafts.value];
    for (final line in report.conflicts) {
      final key = _keptHere.firstMatch(line)?.group(1);
      final unsent = _unsentNotes[key];
      if (key == null || unsent == null) continue;
      if (lost.any((d) => d.key == key && d.last == unsent.last)) continue;
      lost.add((key: key, first: unsent.first, last: unsent.last));
    }
    if (lost.length != _lostDrafts.value.length) {
      _lostDrafts.value = List.unmodifiable(lost);
    }
  }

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
    _reopen?.cancel();
    final nudges = _closeNudges();
    _heldSent?.complete();
    _heldSent = null;
    unawaited(_woken?.cancel());
    if (!_callOff.isCompleted) _callOff.complete();
    // fhirant: the cancel completes once nothing of it is writing and the
    // store's sync lease is released.
    await _liveOpening;
    final run = _liveRun;
    _liveRun = null;
    await run?.cancel();
    await _liveEnding;
    await _liveAfter;
    await nudges;
    await _running;
  }

  /// Completes once no sync runs, nor one more is due.
  /// A save held while live updates take an update counts as one due.
  Future<void> get idle async {
    while (true) {
      if (_running case final r?) {
        await r;
      } else if (_heldSent case final h? when !_stopped) {
        await h.future;
      } else {
        return;
      }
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
    // The person's own changes this run is to send: any still waiting
    // after it ended were not taken by the main server.
    final (waitingBefore, _) = await _readToSend();
    _rememberNotes(waitingBefore);
    final mine = _mine(waitingBefore);
    String? problem;
    var unreached = false;
    var awaitingApproval = false;
    var turnedAway = false;
    SyncJob? job;
    try {
      job = await _start(_person, _callOff.future, () => _stopped);
      // fhirant signs the people in before anything else: past here, she
      // was signed in, so she is not waiting.
      _waiting = false;
      if (job == null && (_liveRun != null || _liveEnding != null)) {
        // Live updates hold the lease, taking an update or running their
        // own sync, or are ending and waiting for those to stop: sent once
        // that ends (the person's own sync sends their changes too).
        _sendAfterTaken = true;
        _heldSent ??= Completer<void>();
        _status.value = _from(before, running: false, last: _status.value);
        return;
      }
      if (job == null) {
        problem = 'Another sync of this phone is still running.';
        // Tried again with the next save or sign-in.
      } else {
        await job.done;
        problem = job.error;
      }
    } on PersonSignInFailure catch (e) {
      problem = e.message;
      final reason = e.people[_person.id]?.reason ?? e.reason;
      awaitingApproval = reason == PersonSignInReason.waiting;
      turnedAway =
          reason == PersonSignInReason.refused ||
          reason == PersonSignInReason.deactivated;
      // Any other refusal (a 429 or 5xx from the sign-in, fhirant reason
      // "other") says nothing of approval: as it was.
      if (awaitingApproval) _waiting = true;
      if (turnedAway) _waiting = false;
    } on Object catch (e, s) {
      // Before the main server said anything: package:http's IO client
      // throws ClientException for a connection that fails or is called
      // off; dart:io's SocketException and TlsException may come through
      // as they are.
      unreached =
          e is ClientException ||
          e is SocketException ||
          e is TlsException ||
          e is TimeoutException;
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
    _noteLost(job?.report);
    final (toSend, unread) = await _readToSend();
    _rememberNotes(toSend);
    if (problem == null && unread != null) {
      problem = 'The changes waiting on this phone could not be read: $unread';
    } else if (problem == null && job != null) {
      problem = _notThrough(job, mine.intersection(_mine(toSend)));
    }
    if (_stopped && problem != null) {
      problem = 'Stopped when the phone locked: $problem';
    }
    await _record(before.mainServer, error: problem);
    final after = await _state() ?? before;
    final report = job?.report;
    final refused = await _readRefused();
    _status.value = SyncStatus(
      mainServer: after.mainServer,
      lastReached: after.lastReached,
      lastTried: after.lastTried,
      problem: problem,
      unreached: (unreached || (problem != null && _unreached())) && !_stopped,
      awaitingApproval: awaitingApproval,
      turnedAway: turnedAway,

      toSend: List.unmodifiable(toSend ?? const <WaitingChange>[]),
      refused: List.unmodifiable(refused),
      settled: List.unmodifiable(report?.conflicts ?? const <String>[]),
      live: _status.value.live,
    );
    // Reached the main server: live updates open, if they are not.
    if (job != null && job.error == null && !unreached) {
      unawaited(_openLive());
    }
    // Waiting for approval: listen for it. Signed in, or turned away: no
    // longer. Anything else (not reached, refused for another reason, a
    // fault) says nothing of approval: as it was (review, 2026-12-24).
    if (_waiting) {
      unawaited(_openNudges());
    } else {
      unawaited(_closeNudges());
    }
  }

  /// Opens the listening for approval, unless it is open or opening, or
  /// this session has ended.
  Future<void> _openNudges() {
    final watch = _watchApprovals;
    if (watch == null || _stopped || _nudgeRun != null) return Future.value();
    if (_nudgeOpening != null) return Future.value();
    _nudgeReopen?.cancel();
    final opening = _nudgeOpening = _openNudgesWith(watch);
    return opening.whenComplete(() => _nudgeOpening = null);
  }

  Future<void> _openNudgesWith(
    Future<Stream<NudgeEvent>?> Function(Future<void>) watch,
  ) async {
    try {
      final stream = await watch(_callOff.future);
      if (stream == null) return;
      if (_stopped) {
        await stream.listen((_) {}).cancel();
        return;
      }
      late final StreamSubscription<NudgeEvent> run;
      run = stream.listen(
        (e) => _onNudge(run, e),
        onError: (Object e, StackTrace s) => FlutterError.reportError(
          FlutterErrorDetails(
            exception: e,
            stack: s,
            library: 'scarab approval nudges',
          ),
        ),
        // Ended with no last event (not fhirant's way): as a broken line.
        onDone: () => _nudgesEnded(run, null),
      );
      _nudgeRun = run;
    } on Object catch (e, s) {
      // Could not be opened: tried again by the next sync that finds the
      // person waiting.
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: e,
          stack: s,
          library: 'scarab approval nudges',
        ),
      );
    }
  }

  void _onNudge(StreamSubscription<NudgeEvent> run, NudgeEvent e) {
    switch (e) {
      case NudgeConnected():
        // Whatever was decided before it was bound is not told: ask now.
        // The waits do not start again here, as live updates' do not on
        // LiveConnected: a main server that drops each socket just after
        // binding would otherwise be asked again every second or so, each
        // round two sign-ins of its 10 a minute (review, 2026-12-24).
        request();
      case NudgeChanged():
        // The main server is answering: the waits start again.
        _nudgeTries = 0;
        request();
      case NudgeEnded():
        _nudgesEnded(run, e);
    }
  }

  void _nudgesEnded(StreamSubscription<NudgeEvent> run, NudgeEnded? end) {
    if (!identical(_nudgeRun, run)) return;
    _nudgeRun = null;
    unawaited(run.cancel());
    if (_stopped) return;
    switch (end?.reason) {
      case LiveSyncReason.refused || LiveSyncReason.accessEnded:
        // The main server said no: opened again by the next sync that
        // finds the person waiting.
        return;
      case _:
        if (!_waiting) return;
        _nudgeReopen?.cancel();
        _nudgeReopen = Timer(_reopenAfter(_nudgeTries++), _openNudges);
    }
  }

  /// Ends the listening for approval, and completes once it has ended.
  Future<void> _closeNudges() async {
    _nudgeReopen?.cancel();
    await _nudgeOpening;
    final run = _nudgeRun;
    _nudgeRun = null;
    await run?.cancel();
  }

  /// Opens live updates, unless they are open or opening, or this session
  /// has ended.
  Future<void> _openLive() {
    final live = _live;
    if (live == null || _stopped || _liveRun != null) return Future.value();
    if (_liveOpening != null || _liveEnding != null) return Future.value();
    _reopen?.cancel();
    final opening = _liveOpening = _open(live);
    return opening.whenComplete(() => _liveOpening = null);
  }

  Future<void> _open(
    Future<Stream<LiveEvent>?> Function(PhonePerson, Future<void>) live,
  ) async {
    try {
      final stream = await live(_person, _callOff.future);
      if (stream == null) return;
      if (_stopped) {
        // Made as the session ended: listened to and cancelled at once, so
        // fhirant ends it and closes its clients.
        await stream.listen((_) {}).cancel();
        return;
      }
      _liveRun = stream.listen(
        _onLive,
        onError: (Object e, StackTrace s) => FlutterError.reportError(
          FlutterErrorDetails(
            exception: e,
            stack: s,
            library: 'scarab live updates',
          ),
        ),
        // Ended with no last event (not fhirant's way): as a broken line.
        onDone: () => _liveEnded(null),
      );
    } on Object catch (e, s) {
      // Could not be opened (the store's join could not be read): tried
      // again after the next sync that reaches the main server.
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: e,
          stack: s,
          library: 'scarab live updates',
        ),
      );
    }
  }

  void _onLive(LiveEvent e) {
    switch (e) {
      case LiveConnected():
        _status.value = _with(_status.value, live: true);
      case LiveSynced(:final report):
        _liveTries = 0;
        _queueAfterLive(report, synced: true);
      case LiveApplied(:final report):
        _queueAfterLive(report, synced: false);
      case LiveSyncNeeded() || LiveClosed():
        // Their last event. Cancelled now, as fhirant's own `await for`
        // break does: the cancel completes once the sync they ran and the
        // update being taken have stopped, which the stream's end does
        // not wait for; [stop] waits for it.
        final run = _liveRun;
        _liveRun = null;
        if (run == null) return;
        _liveEnding = run.cancel().whenComplete(() {
          _liveEnding = null;
          _liveEnded(e);
        });
    }
  }

  void _queueAfterLive(SyncReport report, {required bool synced}) {
    _liveAfter = _liveAfter.then(
      (_) => _afterLive(report, synced: synced).catchError((
        Object e,
        StackTrace s,
      ) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: e,
            stack: s,
            library: 'scarab live updates',
          ),
        );
      }),
    );
  }

  /// After live updates ran their sync ([synced]) or took an update: a
  /// save that waited, or a record kept here because it changed here
  /// (fhirant `retryLater`), goes up now; what the Sync page reads is read
  /// again, unless a sync runs, which reads it as it ends.
  Future<void> _afterLive(SyncReport report, {required bool synced}) async {
    if (_stopped) return;
    // Live updates' own sync sends the person's changes too: a draft of
    // theirs that lost in it is noted before anything else is read.
    _noteLost(report);
    final read = ++_liveReads;
    bool stale() => _stopped || _running != null || read != _liveReads;
    if (_sendAfterTaken || report.retryLater.isNotEmpty) {
      _sendHeld();
      return;
    }
    if (stale()) return;
    final state = await _state();
    if (state == null || stale()) return;
    final (toSend, unread) = await _readToSend();
    if (stale()) return;
    _rememberNotes(toSend);
    final refused = await _readRefused();
    if (stale()) return;
    final last = _status.value;
    var problem = last.problem;
    if (synced) {
      problem = unread != null
          ? 'The changes waiting on this phone could not be read: $unread'
          : _notThroughReport(report, _mine(toSend));
      await _record(state.mainServer, error: problem);
      if (stale()) return;
    }
    final after = await _state() ?? state;
    if (stale()) return;
    _status.value = SyncStatus(
      mainServer: after.mainServer,
      lastReached: after.lastReached,
      lastTried: after.lastTried,
      problem: problem,
      unreached: !synced && last.unreached,
      awaitingApproval: !synced && last.awaitingApproval,
      turnedAway: !synced && last.turnedAway,
      toSend: List.unmodifiable(toSend ?? last.toSend),
      refused: List.unmodifiable(refused),
      settled: List.unmodifiable(
        synced ? report.conflicts : last.settled,
      ),
      live: _status.value.live,
    );
  }

  void _liveEnded(LiveEvent? end) {
    _liveRun = null;
    _status.value = _with(_status.value, live: false);
    if (_stopped) return;
    // A save held for an update being taken goes up now: no update will
    // be taken to send it.
    if (_sendAfterTaken) _sendHeld();
    switch (end) {
      case LiveClosed():
        return;
      case LiveSyncNeeded(
        reason: LiveSyncReason.refused || LiveSyncReason.accessEnded,
      ):
        // The main server said no: opened again by the next sync that
        // reaches it.
        return;
      case _:
        _reopen?.cancel();
        _reopen = Timer(_reopenAfter(_liveTries++), _openLive);
    }
  }

  static SyncStatus _with(SyncStatus s, {required bool live}) => SyncStatus(
    mainServer: s.mainServer,
    running: s.running,
    lastReached: s.lastReached,
    lastTried: s.lastTried,
    problem: s.problem,
    unreached: s.unreached,
    awaitingApproval: s.awaitingApproval,
    turnedAway: s.turnedAway,
    toSend: s.toSend,
    refused: s.refused,
    settled: s.settled,
    live: live,
  );

  /// The changes not yet sent, or null when the phone has joined no main
  /// server; and why they could not be read, when they could not (a record
  /// here that cannot be read: fhirant's sync records that as a failure,
  /// its list of waiting changes throws). A run whose list cannot be read
  /// still ends and is recorded (review 2026-12-18: it was left showing
  /// "Sending", with nothing recorded).
  Future<(List<WaitingChange>?, Object?)> _readToSend() async {
    try {
      return (await _toSend(), null);
    } on Object catch (e) {
      return (null, e);
    }
  }

  /// The kept refusals; none when they cannot be read, the run's own
  /// problem saying what went wrong.
  Future<List<RefusedChange>> _readRefused() async {
    try {
      return await _refusedChanges();
    } on Object {
      return const [];
    }
  }

  /// The signed-in person's changes in [waiting], by record and version.
  Set<String> _mine(List<WaitingChange>? waiting) => {
    for (final w in waiting ?? const <WaitingChange>[])
      if (w.savedBy == _person.id) '${w.key}/_history/${w.versionId}',
  };

  /// Why a run that ended without an error did not get all of the
  /// signed-in person's changes through, or null when it did: [left] are
  /// theirs that were waiting when it began and still are (the main
  /// server refused them; holds them back, their role not allowed to
  /// write them there, fhirant's 403; or had the record changed while it
  /// was sent, fhirant's 412, sent again at the next sync). Such a run is
  /// recorded as failed, so the status never reads "Synced" while a change
  /// of theirs is refused or held (sync-v1, Grey 2026-12-18). Changes
  /// others on the phone saved wait for them as decided, and fail no run.
  /// The reasons come from this run's report.
  String? _notThrough(SyncJob job, Set<String> left) =>
      _notThroughReport(job.report, left);

  /// As [_notThrough], from a sync's [r]eport.
  String? _notThroughReport(SyncReport r, Set<String> left) {
    final person = [
      for (final p in r.people.values)
        if (!p.signedIn) '${p.name}: ${p.why ?? 'not signed in'}',
    ];
    if (left.isEmpty && r.failures.isEmpty && person.isEmpty) return null;
    bool theirs(String line) =>
        left.any((k) => line.startsWith(k.split('/_history/').first));
    final held = [
      for (final w in r.waiting)
        if (theirs(w)) w,
    ];
    final later = [
      for (final w in r.retryLater)
        if (theirs(w)) w,
    ];
    final n = left.length;
    return [
      if (n > 0)
        '$n of your ${n == 1 ? 'change' : 'changes'} did not go through',
      if (r.failures.isNotEmpty) _failed(r.failures),
      if (held.isNotEmpty) 'Held back: ${held.join('; ')}',
      if (later.isNotEmpty) 'Sent again at the next sync: ${later.join('; ')}',
      ...person,
    ].join('. ');
  }

  /// fhirant at 9715161 keeps refusals out of the run's failures
  /// (refusedChanges lists them): what is left is a fault on either side.
  static String _failed(List<String> failures) {
    final n = failures.length;
    return 'Failed: $n ${n == 1 ? 'change' : 'changes'} '
        '(${failures.join('; ')})';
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
    unreached: last.unreached,
    awaitingApproval: last.awaitingApproval,
    turnedAway: last.turnedAway,

    toSend: last.toSend,
    refused: last.refused,
    settled: last.settled,
    live: last.live,
  );
}
