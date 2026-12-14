"""Mutation check for sign-in audit and who can add people (SCREEN-SIGN-IN.md;
no "lead" title since Grey 2026-12-14).

Each mutation removes one rule. The sign-in tests must fail for every one.
Run from the repo root:

    python3 -I tool/mutations/sign_in_mutations.py OUT.tsv [NAME ...]

With names, runs only those mutations.

Writes one line per mutation as it finishes; restores the file after each.
Temporary test files go under ~/.cache/claude-tmp (TMPDIR), not /tmp.
"""
import os
import pathlib
import subprocess
import sys

SESSION = pathlib.Path('lib/core/security/session.dart')
REGISTRY = pathlib.Path('lib/core/security/account_registry.dart')
STORE = pathlib.Path('lib/core/fhir/fhir_store.dart')
AUDIT = pathlib.Path('lib/core/security/sign_in_audit.dart')
SCREENS = pathlib.Path('lib/features/auth/screens/sign_in_screens.dart')
TESTS = [
    'test/unit/core/security/sign_in_audit_test.dart',
    'test/unit/core/security/session_test.dart',
    'test/unit/core/security/account_registry_test.dart',
    'test/widget/features/auth/sign_in_flow_test.dart',
    'test/widget/features/auth/people_screen_test.dart',
    'test/unit/features/auth/no_lead_title_test.dart',
    'test/widget/features/auth/recovery_flow_test.dart',
]
TEXT = pathlib.Path('lib/features/auth/session_message_text.dart')

MUTATIONS = [
    ('sign-in not audited', SESSION,
     """    await store.create(
      SignInAudit.signIn(
        at: now,""",
     """    if (now.year < 0) await store.create(
      SignInAudit.signIn(
        at: now,"""),
    ('wrong PIN not kept for the audit', SESSION,
     """      await _registry.addPending(
        PendingSignInEvent(""",
     """      if (stopped && !stopped) await _registry.addPending(
        PendingSignInEvent("""),
    ('stopped PIN recorded as a plain wrong PIN', SESSION,
     """          kind: stopped
              ? PendingSignInKind.pinStopped
              : PendingSignInKind.wrongPin,""",
     """          kind: PendingSignInKind.wrongPin,"""),
    ('waiting events never written', SESSION,
     """    for (final e in await _registry.readPending()) {""",
     """    for (final e in const <PendingSignInEvent>[]) {"""),
    ('waiting events never cleared', SESSION,
     """    await _registry.clearPending();""",
     """    // cleared"""),
    ('sign-out not audited', SESSION,
     """      _locking = true;
      await _logWrites;
      await store.create(
        SignInAudit.signOut(""",
     """      _locking = true;
      await _logWrites;
      if (DateTime(0).year > 0) await store.create(
        SignInAudit.signOut("""),
    ('idle lock recorded as a sign-out', SESSION,
     """            LockedIdle() => SessionEnd.idle,""",
     """            LockedIdle() => SessionEnd.signedOut,"""),
    ('unclosed session not found', SESSION,
     """    await _registry.writeOpenSession(
      OpenSession(accountId: account.id, since: now),
    );""",
     """    // not written"""),
    ('first account cannot add people', SESSION,
     """        Work(roles: work.roles, occupation: work.occupation, addsPeople: true),
      );
      final (code, recovery) = await _lockUnderNewCode(storeKey);""",
     """        Work(roles: work.roles, occupation: work.occupation),
      );
      final (code, recovery) = await _lockUnderNewCode(storeKey);"""),
    ('anyone may add people', SESSION,
     """    if (!current.account.addsPeople) {""",
     """    if (current.account.id.isEmpty) {"""),
    ('reset PIN need not be changed', SESSION,
     """      mustChange: !own,""",
     """      mustChange: false,"""),
    ('own change does not clear the flag', SESSION,
     """        mustChangePin: mustChange,""",
     """        mustChangePin: mustChange || a.mustChangePin,"""),
    ('own PIN change told to others', SESSION,
     """            RecoveryAudit.notice(e).kind != RecoveryNoticeKind.ownPin &&""",
     """            true &&"""),
    ('new person shown old notices', SESSION,
     """    if (change == AccountChange.added) await _seenAll(current._device, target);""",
     """    // not marked"""),
    ('anyone may replace the recovery code', SESSION,
     """  Future<void> replaceRecoveryCode() async {
    final current = _requireAddsPeople();""",
     """  Future<void> replaceRecoveryCode() async {
    final current = _requireUnlocked();"""),
    ('someone who cannot add people shown the new-code button', SCREENS,
     """        action: addsPeople
            ? TextButton(""",
     """        action: true
            ? TextButton("""),
    ('nobody can add people on an old device', REGISTRY,
     """  ) => accounts.isEmpty || accounts.any((a) => a.addsPeople)""",
     """  ) => true"""),
    # Grey 2026-12-14 (people-v2): a phone with one person shows nothing
    # about adding people.
    ('the switch shown on a one-person phone', SCREENS,
     """        if (widget.everyone.length > 1)""",
     """        if (widget.everyone.isNotEmpty)"""),
    ('"Adds people" on a one-person phone', SCREENS,
     """    if (a.addsPeople && people > 1) l10n.peopleAddsPeople,""",
     """    if (a.addsPeople) l10n.peopleAddsPeople,"""),
    ('"No role" for the one person who can add people', SCREENS,
     """  return a.addsPeople ? '' : l10n.peopleNoRole;""",
     """  return l10n.peopleNoRole;"""),
    ('a stray dot when the roles part is empty', SCREENS,
     """].where((s) => s.isNotEmpty).join(' · ');""",
     """].join(' · ');"""),
    ('"give it away" told to someone who cannot', SCREENS,
     """}) => lastWhoAdds && viewerCan""",
     """}) => lastWhoAdds"""),
    ('a stopped PIN on a one-person phone names the ability', TEXT,
     """    alone
        ? l10n.msgPinStoppedAlone(name, tries)""",
     """    false
        ? l10n.msgPinStoppedAlone(name, tries)"""),
    ('the sign-in screen never knows nobody else can reset', SCREENS,
     """      !hasAnotherWhoAddsPeople(widget.locked.accounts, id ?? '');""",
     """      false;"""),
    ('audit events can be deleted', STORE,
     """    _refuseAudit(resourceType);
    return _db.deleteResource""",
     """    return _db.deleteResource"""),
    ('audit events can be changed', STORE,
     """    _refuseAudit(resource.resourceType.toString());""",
     """    // allowed"""),
    ('wrong PIN recorded as success', AUDIT,
     """      SignInOutcome.success => AuditEventOutcome.value0,
      SignInOutcome.wrongPin ||""",
     """      SignInOutcome.success || SignInOutcome.wrongPin => AuditEventOutcome.value0,
      SignInOutcome.wrongBiometric ||"""),
]


def main() -> None:
    out = open(sys.argv[1], 'w')
    env = dict(os.environ, TMPDIR=str(pathlib.Path.home() / '.cache/claude-tmp/scarab-tests'))
    pathlib.Path(env['TMPDIR']).mkdir(parents=True, exist_ok=True)
    only = set(sys.argv[2:])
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
