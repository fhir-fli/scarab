"""Mutation check for the sync words, the refused banner and the Sync page (UI-EVIDENCE §16a;
lib/features/sync/, SyncStatus.synced, the network wake-up, the Sync page's log entry).

Each mutation removes one rule. The tests must fail for every one.
Run from the repo root:

    python3 -I tool/mutations/sync_screen_mutations.py OUT.tsv [NAME ...]

With names, runs only those mutations. Writes one line per mutation as it finishes and
restores the file after each. Temporary test files go under ~/.cache/claude-tmp (TMPDIR).

ONLY_TESTS, when set, is a test-name pattern (flutter test --name) limiting the run.
"""
import os
import pathlib
import signal
import subprocess
import sys

SYNC = pathlib.Path('lib/core/sync/records_sync.dart')
WORDS = pathlib.Path('lib/features/sync/sync_words.dart')
PAGE = pathlib.Path('lib/features/sync/screens/sync_screen.dart')
SESSION = pathlib.Path('lib/core/security/session.dart')
HUB = pathlib.Path('lib/features/patient_list_hub/screens/patient_list_hub_screen.dart')
TESTS = [
    'test/unit/features/sync/sync_words_test.dart',
    'test/unit/core/sync/sync_page_test.dart',
    'test/widget/features/sync/sync_screen_test.dart',
]

MUTATIONS = [
    ('"Synced" with changes waiting', SYNC,
     """lastReached != null &&
      toSend.isEmpty &&""",
     """lastReached != null &&"""),
    ('"Synced" with changes refused', SYNC,
     """toSend.isEmpty &&
      refused.isEmpty;""",
     """toSend.isEmpty;"""),
    ('the network coming back does not sync', SYNC,
     """_woken = wake?.listen((_) => request());""",
     """_woken = null;"""),
    ('the time alone even on another day', WORDS,
     """  return sameDay
      ? DateFormat.Hm(l.formatLocale).format(local)
      : dayAndTime(l, local);""",
     """  return DateFormat.Hm(l.formatLocale).format(local);"""),
    ('words shown before a main server is joined', WORDS,
     """  if (s.mainServer == null) return null;
  if (s.running)""",
     """  if (s.running)"""),
    ('no banner on a refusal', WORDS,
     """        if (s.refused.isEmpty) return const SizedBox.shrink();
        final l = context.l10n;
        final scheme""",
     """        if (true) return const SizedBox.shrink();
        final l = context.l10n;
        final scheme"""),
    ('no banner on Patients', HUB,
     """        ),
        const SliverToBoxAdapter(child: RefusedBanner()),
        ...hits.when(""",
     """        ),
        ...hits.when("""),
    ('no network told as not answering', PAGE,
     """networkUp ? SyncWhy.notAnswering : SyncWhy.noNetwork""",
     """SyncWhy.notAnswering"""),
    ('a refusal told before approval', PAGE,
     """  if (s.awaitingApproval) return SyncWhy.notApproved;
  if (s.refused.isNotEmpty) return SyncWhy.refused;""",
     """  if (s.refused.isNotEmpty) return SyncWhy.refused;
  if (s.awaitingApproval) return SyncWhy.notApproved;"""),
    ('403 told as something wrong in it', PAGE,
     """  403 => l.syncWhyForbidden,""",
     """  403 => l.syncWhyInvalid,"""),
    ("another's change of a kind she may not open is listed", PAGE,
     """    if (!store.access.allows(Interaction.read, type)) {
      hidden++;
      return null;
    }""",
     """    if (false) {
      hidden++;
      return null;
    }"""),
    ('a refused change listed twice', PAGE,
     """    if (refusedKeys.contains('${w.key}/_history/${w.versionId}')) continue;""",
     """    // refused not skipped"""),
    ("the main server's answer shown without Details", PAGE,
     """            if (_details)
              Padding(""",
     """            if (true)
              Padding("""),
    ('Try again does not sync', PAGE,
     """                          try {
                            await ref.read(sessionProvider.notifier).syncNow();
                          } finally {
                            if (mounted) setState(() => _trying = false);
                          }""",
     """                          if (mounted) setState(() => _trying = false);"""),
    ('Sync now does not sync', PAGE,
     """    try {
      await ref.read(sessionProvider.notifier).syncNow();
    } finally {
      if (mounted) setState(() => _syncing = false);
    }""",
     """    if (mounted) setState(() => _syncing = false);"""),
    ('the page not logged', PAGE,
     """      if (named.isNotEmpty) ref.read(chartLogProvider).syncShown(named);""",
     """      // not logged"""),
    ('the log entry names no patient', SESSION,
     """        patients: patients,
        page: ChartAudit.syncPage,""",
     """        patients: const [],
        page: ChartAudit.syncPage,"""),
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
