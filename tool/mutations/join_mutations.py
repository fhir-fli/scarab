"""Mutation check for joining the main server (SCREEN-JOIN.md; the-tinkering join-v2).

Each mutation removes one rule. The join tests must fail for every one.
Run from the repo root:

    python3 -I tool/mutations/join_mutations.py OUT.tsv [NAME ...]

With names, runs only those mutations. Writes one line per mutation as it finishes and
restores the file after each. Temporary test files go under ~/.cache/claude-tmp (TMPDIR).
"""
import os
import pathlib
import subprocess
import sys

SESSION = pathlib.Path('lib/core/security/session.dart')
STORE = pathlib.Path('lib/core/fhir/fhir_store.dart')
SCREEN = pathlib.Path('lib/features/settings/screens/join_main_server_screen.dart')
SETTINGS = pathlib.Path('lib/features/settings/screens/settings_screen.dart')
SCANNER = pathlib.Path('lib/features/auth/screens/person_code_screens.dart')
TESTS = [
    'test/unit/core/fhir/join_main_server_test.dart',
    'test/unit/core/security/join_audit_test.dart',
    'test/widget/features/settings/join_main_server_test.dart',
    'test/widget/features/auth/sign_in_flow_test.dart',
]

MUTATIONS = [
    ('anyone may join the phone', SESSION,
     """  Future<void> joinMainServer(DeviceInvitation invitation) async {
    final current = _requireAddsPeople();""",
     """  Future<void> joinMainServer(DeviceInvitation invitation) async {
    final current = _requireUnlocked();"""),
    ('Main server shown to everyone', SETTINGS,
     """              if (addsPeople)
                FutureBuilder(""",
     """              if (addsPeople || !addsPeople)
                FutureBuilder("""),
    ('the store does not keep where it joined', STORE,
     """    await _db.setAuditForwardingReceiver(
      invitation.mainServer,
      certificate: invitation.certificate,
    );
  }""",
     """  }"""),
    ('a refused join logged as a success', SESSION,
     """          failure: failure?.toString(),""",
     """          failure: null,"""),
    ('a refused join not logged', SESSION,
     """    } finally {
      await current._device.create(
        SignInAudit.joinedMainServer(""",
     """    } finally {
      if (failure == null) await current._device.create(
        SignInAudit.joinedMainServer("""),
    ('the others are told of a join', SESSION,
     """            !SignInAudit.isJoin(e) &&""",
     """            (SignInAudit.isJoin(e) || !SignInAudit.isJoin(e)) &&"""),
    ('a used code read as already registered', SCREEN,
     """        401 => l10n.joinUsed,""",
     """        401 => l10n.joinTaken,"""),
    ('already registered read as a used code', SCREEN,
     """        400 => l10n.joinTaken,""",
     """        400 => l10n.joinUsed,"""),
    ('another certificate read as unreachable', SCREEN,
     """          ? l10n.joinCertificate
          : l10n.joinUnreachable(invitation.mainServer);""",
     """          ? l10n.joinUnreachable(invitation.mainServer)
          : l10n.joinUnreachable(invitation.mainServer);"""),
    ('unreachable read as another certificate', SCREEN,
     """    } on SocketException {
      error = l10n.joinUnreachable(invitation.mainServer);""",
     """    } on SocketException {
      error = l10n.joinCertificate;"""),
    ('another QR code taken for a join', SCREEN,
     """    if (invitation == null) return;""",
     """    if (invitation == null) {
      setState(() => _error = context.l10n.joinUsed);
      return;
    }"""),
    ('the camera before the reason', SCREEN,
     """  _Step _step = _Step.why;""",
     """  _Step _step = _Step.scanning;"""),
    ('Ask again forever', SCREEN,
     """                if (_asks < 2)""",
     """                if (_asks < 99)"""),
    ('the camera refusal never heard', SCREEN,
     """                    child: scanner(_scanned, onRefused: _refused),""",
     """                    child: scanner(_scanned),"""),
    ('the camera off after a refusal message', SCREEN,
     """      _step = error == null ? _Step.joined : _Step.scanning;""",
     """      _step = error == null ? _Step.joined : _Step.why;"""),
    ('a joined phone offered the scan again', SETTINGS,
     """                      onTap:
                          snap.connectionState == ConnectionState.done &&
                              server == null
                          ? _join
                          : null,""",
     """                      onTap: _join,"""),
    # From the review of #27 (2026-12-15).
    ('a dropped connection not caught', SCREEN,
     """    } on http.ClientException {
      // Closed mid-answer, or called off at the deadline (package:http
      // turns HttpException into ClientException).
      error = l10n.joinUnreachable(invitation.mainServer);
    } on Object {
      // Anything else the join throws, Errors included (before fhirant
      // #176 an unexpected refusal body threw a TypeError; review of #27):
      // still a way out, never "Joining..." for ever. What it was is in the
      // log entry the session wrote, except a refusal before the join
      // starts (not allowed, or a join already under way), which is not
      // logged; this screen brings about neither.
      error = l10n.joinUnreachable(invitation.mainServer);
    }""",
     """    }"""),
    ('every handshake failure read as the certificate', SCREEN,
     """      error = '$e'.contains('CERTIFICATE_VERIFY_FAILED')
          ? l10n.joinCertificate
          : l10n.joinUnreachable(invitation.mainServer);""",
     """      error = l10n.joinCertificate;"""),
    # The `on Object` guard has no mutation of its own: since fhirant #176
    # no failure the screen can bring about throws an Error (a second join
    # while one runs is refused with a StateError, but the screen starts
    # none), so no test of the screen can reach it.
    ('a lock closes the store under a join', SESSION,
     """      if (stepsRan) await _relist();
      await _joinUnderWay;
      await store.close();""",
     """      if (stepsRan) await _relist();
      await store.close();"""),
    # No mutation for a lock that waits on the join inside _lockUnderWay
    # (the second review of #27). It changes nothing now: a later session
    # cannot lock before the last store has closed (unlock waits in
    # _closed), and a lock made while locked that joined the old lock would
    # report nothing (lock: `first`). Not rerun since 5301acb, where no test
    # failed under it.
    # Review of #33: the screen lock itself must not wait for the join
    # (the store closes and the Logout is written at once; only the
    # locked screen comes late).
    ('the screen lock waits for the join', SESSION,
     """      readTrace = t;
    }
    state = SessionLocked(accounts, message: message);""",
     """      readTrace = t;
    }
    final lockedLater = SessionLocked(accounts, message: message);
    unawaited(() async {
      await _joinUnderWay;
      state = lockedLater;
    }());"""),
    ('the Logout waits for the join', SESSION,
     """      await _logWrites;
      if (logout != null) {""",
     """      await _logWrites;
      await _joinUnderWay;
      if (logout != null) {"""),
    ('a joined lock reports the failure', SESSION,
     """    if (!first || !locked.closing) {""",
     """    if (!locked.closing) {"""),
    ('the read failure never reported', SESSION,
     """    if (locked.readFailure case final failure?) {
      Error.throwWithStackTrace(failure, locked.readTrace!);
    }
    if (closeFailure != null) {""",
     """    if (closeFailure != null) {"""),
    ('a failed read reported before the store closes', SESSION,
     """    Object? closeFailure;
    StackTrace? closeTrace;
    try {""",
     """    if (locked.readFailure case final failure?) {
      Error.throwWithStackTrace(failure, locked.readTrace!);
    }
    Object? closeFailure;
    StackTrace? closeTrace;
    try {"""),
    ('a failed Logout closes the store under the join', SESSION,
     """        await _registry.writeOpenSession(null);
      }
    } finally {
      await _stepsDone();
      storeKey.fillRange(0, storeKey.length, 0);
      // The sign-in screen lists the people as the lock read them; a step
      // that ended since (a person added, fingerprint sign-in turned on)
      // changed them, and signing in with the old list found no such
      // person or no fingerprint (review of #27).
      if (stepsRan) await _relist();
      await _joinUnderWay;
      await store.close();""",
     """        await _registry.writeOpenSession(null);
      }
      await _joinUnderWay;
    } finally {
      await _stepsDone();
      storeKey.fillRange(0, storeKey.length, 0);
      if (stepsRan) await _relist();
      await store.close();"""),
    ('an unreadable account list keeps the session open', SESSION,
     """    try {
      accounts = await _registry.read();
    } on Object catch (e, t) {
      readFailure = e;
      readTrace = t;
    }""",
     """    accounts = await _registry.read();"""),
    ('a fingerprint session opens before the last one is closed', SESSION,
     """  Future<void> unlockWithBiometric({required String accountId}) async {
    await _closed();""",
     """  Future<void> unlockWithBiometric({required String accountId}) async {"""),
    ('a recovery session opens before the last one is closed', SESSION,
     """  Future<void> recover(String input) async {
    await _closed();""",
     """  Future<void> recover(String input) async {"""),
    ('a failed close thrown by every later lock', SESSION,
     """    if (!first || !locked.closing) {
      await _closed();
      return;
    }""",
     """    if (!first) {
      await _closed();
      return;
    }"""),
    ('a session opens before the last one is closed', SESSION,
     """  Future<void> unlock({required String accountId, required String pin}) async {
    await _closed();""",
     """  Future<void> unlock({required String accountId, required String pin}) async {"""),
    ('two joins at once', SESSION,
     """    if (_joinUnderWay != null) {
      throw StateError('A join of the main server is already under way');
    }
""",
     ""),
    ('a late answer not called off', STORE,
     """        client: (certificate) =>
            _Deadline(AuditForwarder.pinnedClient(certificate), trigger),""",
     """        client: AuditForwarder.pinnedClient,"""),
    ('no deadline at all', STORE,
     """    final timer = Timer(deadline, calledOff.complete);""",
     """    final timer = Timer(const Duration(days: 1), calledOff.complete);"""),
]


# A whole run of the tests takes under 5 minutes here; three times that
# is a hang.
HUNG_AFTER = 15 * 60


def main() -> None:
    out = open(sys.argv[1], 'w')
    env = dict(os.environ, TMPDIR=str(pathlib.Path.home() / '.cache/claude-tmp/scarab-tests'))
    pathlib.Path(env['TMPDIR']).mkdir(parents=True, exist_ok=True)
    only = set(sys.argv[2:])
    # The tests must pass on the unchanged code, or every verdict means nothing.
    r = subprocess.run(['flutter', 'test', *TESTS], capture_output=True, text=True, env=env)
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
            # A planted bug can leave a test waiting forever; the test then
            # fails at its own time limit, but the test process may not exit.
            try:
                r = subprocess.run(['flutter', 'test', *TESTS],
                                   capture_output=True, text=True, env=env,
                                   timeout=HUNG_AFTER)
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
