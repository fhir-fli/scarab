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
    'test/unit/core/sync/records_sync_test.dart',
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
  if (s.turnedAway) return SyncWhy.turnedAway;
  if (s.refused.isNotEmpty) return SyncWhy.refused;""",
     """  if (s.refused.isNotEmpty) return SyncWhy.refused;
  if (s.awaitingApproval) return SyncWhy.notApproved;
  if (s.turnedAway) return SyncWhy.turnedAway;"""),
    ('403 told as something wrong in it', PAGE,
     """  403 => l.syncWhyForbidden,""",
     """  403 => l.syncWhyInvalid,"""),
    ('a refused change listed twice', PAGE,
     """    if (refusedKeys.contains('${w.key}/_history/${w.versionId}')) continue;""",
     """    // refused not skipped"""),
    ("the main server's answer shown without Details", PAGE,
     """            if (_details)
              Padding(""",
     """            if (true)
              Padding("""),
    ('Try again does not sync', PAGE,
     """                            try {
                              await ref
                                  .read(sessionProvider.notifier)
                                  .syncNow();
                            } finally {""",
     """                            try {
                            } finally {"""),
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
    ('one log entry for all the patients named, not one each', SESSION,
     """    for (final patient in patients) {
      _log(""",
     """    for (final patient in patients.take(1)) {
      _log("""),
    ("another's change of a kind she may not open is listed", PAGE,
     """    if (savedBy != store.personId &&
        !store.access.allows(Interaction.read, type)) {""",
     """    if (false) {"""),
    ('her own change of a kind she may not open is hidden', PAGE,
     """    if (savedBy != store.personId &&
        !store.access.allows(Interaction.read, type)) {""",
     """    if (!store.access.allows(Interaction.read, type)) {"""),
    ('a hidden refused change counted as waiting', PAGE,
     """      if (refusal == null) {
        hidden++;
      } else {
        hiddenRefused++;
      }""",
     """      hidden++;"""),
    ("Try again offered on another person's refused change", PAGE,
     """                if (r.savedBy == me)
                  TextButton(""",
     """                if (true)
                  TextButton("""),
    ('her own refusal told in the third person', PAGE,
     """  403 when yours => l.syncWhyForbiddenYou,
""",
     """"""),
    ("fhirant's words before the answer kept", PAGE,
     """  if (m == null || m.group(1) != '$status') return answer;""",
     """  return answer;"""),
    ('Details never hides again', PAGE,
     """_details ? l.syncHideDetails : l.syncDetails""",
     """l.syncDetails"""),
    ('her account named as someone else', PAGE,
     """  if (accountOf == me) return l.syncKindYourAccount;
""",
     """"""),
    ('turned away not told', PAGE,
     """  if (s.turnedAway) return SyncWhy.turnedAway;
""",
     """"""),
    ('turned away not read from the code', SYNC,
     """      turnedAway =
          reason == PersonSignInReason.refused ||
          reason == PersonSignInReason.deactivated;""",
     """      turnedAway = false;"""),
    ('a failed sync with nothing listed told as changes waiting', PAGE,
     """  if (s.toSend.isEmpty) return SyncWhy.failed;
""",
     """"""),
    ('"Not synced" twice: the last line repeats it', PAGE,
     """        ? l.syncLastSynced(syncWhen(l, last, now))""",
     """        ? l.syncNotSynced(syncWhen(l, last, now))"""),
    ('a heading over nothing waiting', PAGE,
     """      if (waiting == 0)
        Padding(""",
     """      if (waiting == 0) heading(l.syncWaitingHeading(0)),
      if (waiting == 0)
        Padding("""),
    ('no banner on the Messages list', HUB,
     """          const RefusedBanner(padding: EdgeInsets.only(top: 8)),
""",
     """"""),
    ('no banner on Lists', HUB,
     """        ),
        const SliverToBoxAdapter(child: RefusedBanner()),
        SliverToBoxAdapter(
          child: lists.when(""",
     """        ),
        SliverToBoxAdapter(
          child: lists.when("""),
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
