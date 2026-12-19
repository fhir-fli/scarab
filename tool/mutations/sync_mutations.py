"""Mutation check for the records sync (SYNC-PLAN.md S3; lib/core/sync/records_sync.dart).

Each mutation removes one rule. The sync tests must fail for every one.
Run from the repo root:

    python3 -I tool/mutations/sync_mutations.py OUT.tsv [NAME ...]

With names, runs only those mutations. Writes one line per mutation as it finishes and
restores the file after each. Temporary test files go under ~/.cache/claude-tmp (TMPDIR).

ONLY_TESTS, when set, is a test-name pattern (flutter test --name) limiting the run.
"""
import os
import pathlib
import signal
import subprocess
import sys

SESSION = pathlib.Path('lib/core/security/session.dart')
STORE = pathlib.Path('lib/core/fhir/fhir_store.dart')
SYNC = pathlib.Path('lib/core/sync/records_sync.dart')
LOCK = pathlib.Path('lib/features/patient_list_hub/widgets/lock_dialog.dart')
TESTS = [
    'test/unit/core/sync/records_sync_test.dart',
    'test/unit/core/sync/session_sync_test.dart',
    'test/unit/core/sync/lock_send_test.dart',
    'test/widget/features/patient_list_hub/lock_dialog_test.dart',
    'test/widget/features/patient_list_hub/lock_flow_test.dart',
]

MUTATIONS = [
    ('the lock does not call the sync off', SYNC,
     """    if (!_callOff.isCompleted) _callOff.complete();""",
     """    // call-off removed"""),
    ('the store closes without waiting for the sync', SESSION,
     """      await syncStopped;
      await store.close();""",
     """      await store.close();"""),
    ('no sync after a save', STORE,
     """    afterWrite?.call();""",
     """    // afterWrite removed"""),
    ('no sync at sign-in', SESSION,
     """    sync.request();
    _schedule();""",
     """    _schedule();"""),
    ('no sync after a join', SESSION,
     """    _sync?.request();
  }""",
     """  }"""),
    ('a save during a sync is not sent after it', SYNC,
     """      _again = true;""",
     """      _again = false;"""),
    ('a sync starts after the stop', SYNC,
     """    if (_stopped) return;
    if (_running != null) {""",
     """    if (_running != null) {"""),
    ('a stalled request is not called off', STORE,
     """        stalled = true;
        end();""",
     """        stalled = true;"""),
    ('the call-off does not reach the requests', STORE,
     """        for (final end in [..._open]) {
          end();
        }""",
     """        // call-off ignored"""),
    ('a stalled request not told as one', STORE,
     """    Object why(Object e) => stalled && e is http.RequestAbortedException""",
     """    Object why(Object e) => false && e is http.RequestAbortedException"""),
    ('a run that failed on a fault is not recorded', SYNC,
     """    } on Object catch (e, s) {""",
     """    } on Exception catch (e, s) {"""),
    ('last reached not read back', SYNC,
     """      lastReached: after.lastReached,""",
     """      lastReached: before.lastReached,"""),
    ('the changes still to send not shown', SYNC,
     """      toSend: List.unmodifiable(toSend ?? const <WaitingChange>[]),""",
     """      toSend: const [],"""),
    ('the stop check never stops', SYNC,
     """_start(_person, _callOff.future, () => _stopped)""",
     """_start(_person, _callOff.future, () => false)"""),
    ('a change the main server did not take leaves the sync "Synced"', SYNC,
     """      problem = _notThrough(job, mine.intersection(_mine(toSend)));""",
     """      problem = null;"""),
    ('a new main-server sync for every run (no sign-in kept)', STORE,
     """  late final MainServerSync _sync = MainServerSync(""",
     """  MainServerSync get _sync => MainServerSync("""),
    ('Lock never asks', LOCK,
     """  if (count == 0 || !context.mounted) {""",
     """  if (true) {"""),
    ('"Send, then lock" does not lock once sent', SESSION,
     """    if (left == 0 && refused == 0) {
      await lock();
      return null;
    }""",
     """    if (left == 0 && refused == 0) {
      return null;
    }"""),
    ('refused changes counted as still to send', SYNC,
     """    return _mine(waiting).difference(refused).length;""",
     """    return _mine(waiting).length;"""),
    ('a main server out of reach not noticed once a run is under way', STORE,
     """      if (!_calledOff || stalled) unreached = true;""",
     """      // unreached not noted"""),
    ('no network not told apart', SESSION,
     """      if (!await ref.read(networkUpProvider)()) return SendReach.noNetwork;""",
     """      // network not checked"""),
    ('"Send, then lock" offered with no network', LOCK,
     """        actions: widget.reach == SendReach.connected""",
     """        actions: widget.count > 0"""),
    ('any refusal taken for waiting for approval', SYNC,
     """      awaitingApproval =
          (e.people[_person.id]?.reason ?? e.reason) ==
          PersonSignInReason.waiting;""",
     """      awaitingApproval = true;"""),
    ('the whole refusal read, not hers', SYNC,
     """(e.people[_person.id]?.reason ?? e.reason)""",
     """(e.reason)"""),
    ('a person waiting for approval not told by code', SYNC,
     """          (e.people[_person.id]?.reason ?? e.reason) ==""",
     """          (e.people[_person.id]?.reason ?? e.reason) !="""),
    ('waiting for approval not given as why', LOCK,
     """    if (status.awaitingApproval) return LockWhy.notApproved;""",
     """    // approval not told"""),
    ('a refusal in this send still locks', SESSION,
     """    if (left == 0 && refused == 0) {""",
     """    if (left == 0) {"""),
    ('a refusal in this send not given as why', LOCK,
     """    if (refused) return LockWhy.refused;""",
     """    // refusal not told"""),
    ('the suggested button not on top when stacked', LOCK,
     """        actionsOverflowDirection: VerticalDirection.up,""",
     """        // order not set"""),
    ('full screen, no close button', LOCK,
     """                  child: CloseButton(),""",
     """                  child: SizedBox(),"""),
    ('a long title kept in a small dialog, not the whole screen', LOCK,
     """    if (_titleLines(context, titleStyle) <= maxTitleLines) {""",
     """    if (_titleLines(context, titleStyle) > 0) {"""),
    ('Lock does not lock when what is waiting cannot be read', LOCK,
     """    count = 0;
    reach = SendReach.connected;""",
     """    return;"""),
]


# A whole run of these tests takes about a minute here; fifteen times that
# is a hang.
HUNG_AFTER = 15 * 60


def run(env):
    args = ['flutter', 'test', *TESTS]
    if os.environ.get('ONLY_TESTS'):
        args[2:2] = ['--name', os.environ['ONLY_TESTS']]
    return subprocess.run(args, capture_output=True, text=True, env=env, timeout=HUNG_AFTER)


def main() -> None:
    # Stopped from outside (SIGTERM): exit through the finally below, so the
    # file under mutation is put back. 2026-12-18: a stopped run left one in.
    signal.signal(signal.SIGTERM, lambda *_: sys.exit('stopped'))
    out = open(sys.argv[1], 'w')
    env = dict(os.environ, TMPDIR=str(pathlib.Path.home() / '.cache/claude-tmp/scarab-tests'))
    pathlib.Path(env['TMPDIR']).mkdir(parents=True, exist_ok=True)
    only = set(sys.argv[2:])
    # Every mutation must still find its place in the code, checked before
    # the first run (2026-12-18: a stale one stopped a run 40 minutes in).
    stale = [
        name for name, src, old, _ in MUTATIONS
        if (not only or name in only) and src.read_text().count(old) != 1
    ]
    if stale:
        sys.exit(f'mutations that no longer match the code: {stale}')
    # The tests must pass on the unchanged code, or every verdict means nothing.
    r = run(env)
    out.write(f"{'baseline passes' if r.returncode == 0 else 'BASELINE FAILS'}\t(no mutation)\n")
    out.flush()
    if r.returncode != 0:
        print(r.stdout, r.stderr, sep='\n', flush=True)
        sys.exit('the tests fail with no mutation')
    for name, src, old, new in MUTATIONS:
        if only and name not in only:
            continue
        original = src.read_text()
        assert original.count(old) == 1, name
        try:
            src.write_text(original.replace(old, new))
            try:
                r = run(env)
                verdict = 'caught' if r.returncode != 0 else 'MISSED'
            except subprocess.TimeoutExpired:
                verdict = 'caught (tests hung)'
        finally:
            src.write_text(original)
        out.write(f'{verdict}\t{name}\n')
        out.flush()
        print(verdict, name, flush=True)


if __name__ == '__main__':
    main()
