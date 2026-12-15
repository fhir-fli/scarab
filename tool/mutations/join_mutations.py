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
     """      error = l10n.joinCertificate;""",
     """      error = l10n.joinUnreachable(invitation.mainServer);"""),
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
