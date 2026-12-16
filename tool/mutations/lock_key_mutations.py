"""Mutation check for a lock that comes while a step of the session is
still running (setting a PIN, adding a person, turning on fingerprint
sign-in, making a recovery code), and for the account file's one writer at
a time.

Each mutation removes one rule. The tests must fail for every one.
Run from the repo root:

    python3 -I tool/mutations/lock_key_mutations.py OUT.tsv [NAME ...]

With names, runs only those mutations. Writes one line per mutation as it finishes and
restores the file after each. Temporary test files go under ~/.cache/claude-tmp (TMPDIR).

Not planted: dropping the key's wipe after the close. Nothing a test can
read tells a wiped key from a kept one once the store is closed.
"""
import os
import pathlib
import subprocess
import sys

SESSION = pathlib.Path('lib/core/security/session.dart')
REGISTRY = pathlib.Path('lib/core/security/account_registry.dart')
TESTS = [
    'test/unit/core/security/lock_key_users_test.dart',
    'test/unit/core/security/account_registry_test.dart',
    'test/unit/core/security/join_audit_test.dart',
]

MUTATIONS = [
    ('the lock wipes the key at once', SESSION,
     """    // The session locks whether""",
     """    storeKey.fillRange(0, storeKey.length, 0);
    // The session locks whether"""),
    ('a step is not counted', SESSION,
     """    final step = Completer<void>();
    _steps.add(step);""",
     """    final step = Completer<void>();"""),
    ('the close does not wait for the steps', SESSION,
     """    while (_steps.isNotEmpty) {""",
     """    while (_steps.isEmpty && _steps.isNotEmpty) {"""),
    ('a change logged after a lock sets the state', SESSION,
     """    if (!_stillOpen(current)) return;
    state = (state as SessionUnlocked).copyWith(account: me);""",
     """    state = (state as SessionUnlocked).copyWith(account: me);"""),
    ('a code made after a lock sets the state', SESSION,
     """    if (!_stillOpen(current)) return;
    state = (state as SessionUnlocked).copyWith(
      account: account,
      recoveryCode: code,""",
     """    state = (state as SessionUnlocked).copyWith(
      account: account,
      recoveryCode: code,"""),
    ('fingerprint off logged for the session now, not the one that added', SESSION,
     """        await _recordChange(current, changed, AccountChange.biometricOff);""",
     """        await _recordChange(
          state as SessionUnlocked,
          changed,
          AccountChange.biometricOff,
        );"""),
    ('fingerprint off in recovery logged for the session now', SESSION,
     """      } else if (current is SessionRecovering) {
        await current._device.create(""",
     """      } else if (current is SessionRecovering) {
        await (state as SessionRecovering)._device.create("""),
    ('the limits lock while a code is pending', SESSION,
     """    if (_codePending) return;
    final current = state;""",
     """    final current = state;"""),
    ('the sign-in list is not read again after the steps', SESSION,
     """      if (stepsRan) await _relist();""",
     """      if (stepsRan && !stepsRan) await _relist();"""),
    ('the account file has two writers', REGISTRY,
     """    final run = _last.then((_) => work());""",
     """    final run = work();"""),
]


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
            r = subprocess.run(['flutter', 'test', *TESTS],
                               capture_output=True, text=True, env=env)
            verdict = 'caught' if r.returncode != 0 else 'MISSED'
        finally:
            src.write_text(original)
        out.write(f'{verdict}\t{name}\n')
        out.flush()
        print(verdict, name, flush=True)


if __name__ == '__main__':
    main()
