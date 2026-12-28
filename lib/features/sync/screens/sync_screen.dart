import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart' show Patient, PractitionerRole, Resource;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/routing/router.gr.dart';
import 'package:scarab/core/security/access.dart';
import 'package:scarab/core/security/chart_audit.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/sync/network.dart';
import 'package:scarab/core/sync/records_sync.dart';
import 'package:scarab/features/sync/sync_words.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/providers/store_provider.dart';
import 'package:scarab/shared/widgets/text_menu.dart';

/// Why the records are not all on the main server, as the Sync page says
/// it (UI-EVIDENCE §16a).
enum SyncWhy {
  /// The phone has no network.
  noNetwork,

  /// The network is on, but the main server does not answer.
  notAnswering,

  /// The main server has not approved the person signed in yet
  /// (fhirant's sign-in code "waiting").
  notApproved,

  /// The main server turned the person signed in away on this phone
  /// (refused or deactivated there).
  turnedAway,

  /// The main server refused one or more changes.
  refused,

  /// Changes are waiting for another reason, such as for the person who
  /// saved them to sign in.
  notThrough,

  /// The last sync failed with nothing waiting or refused to show for it.
  failed,
}

/// Why the records are not all on the main server; null when they are, or
/// while a sync runs. [networkUp] tells no network from no answer, as the
/// Lock dialog does.
SyncWhy? syncWhy(SyncStatus s, {required bool networkUp}) {
  if (s.running || s.synced) return null;
  if (s.unreached) return networkUp ? SyncWhy.notAnswering : SyncWhy.noNetwork;
  if (s.awaitingApproval) return SyncWhy.notApproved;
  if (s.turnedAway) return SyncWhy.turnedAway;
  if (s.refused.isNotEmpty) return SyncWhy.refused;
  if (s.toSend.isEmpty) return SyncWhy.failed;
  return SyncWhy.notThrough;
}

/// Our words for why the main server refused a change. By its first
/// issue's [code] where the IssueType definition (R4B
/// CodeSystem-issue-type.json) says what was wrong with this change:
/// `invalid` and its children, and `code-invalid`, `extension`,
/// `too-long`, `business-rule` (children of `processing`, all content the
/// main server rejected); `forbidden`; `conflict` (an edit clash). Every
/// other code, and none, goes by HTTP [status]: `not-found` and `deleted`
/// may name a record this one points to, `duplicate` a different record,
/// and `security` covers sign-in too. fhirant asks for a sentence by code
/// (SyncRefusal at 04a9d48). The main server's own words are English,
/// written for its log, and may name its own Bundle entries, so they are
/// shown only under Details. [yours] when the person signed in saved it.
String refusalWords(
  AppLocalizations l,
  int status, {
  String? code,
  bool yours = false,
}) => switch (code) {
  'invalid' ||
  'structure' ||
  'required' ||
  'value' ||
  'invariant' ||
  'code-invalid' ||
  'extension' ||
  'too-long' ||
  'business-rule' => l.syncWhyInvalid,
  'forbidden' when yours => l.syncWhyForbiddenYou,
  'forbidden' => l.syncWhyForbidden,
  'conflict' => l.syncWhyClash,
  _ => switch (status) {
    400 || 422 => l.syncWhyInvalid,
    403 when yours => l.syncWhyForbiddenYou,
    403 => l.syncWhyForbidden,
    404 || 410 => l.syncWhyMissing,
    409 => l.syncWhyClash,
    _ => l.syncWhyOther,
  },
};

/// What Details shows of the main server's answer: its first issue's
/// code and diagnostics when it gave them, else its reply as sent.
String answerDetails(RefusedChange refusal) =>
    refusal.diagnostics == null || refusal.diagnostics!.trim().isEmpty
    ? refusal.answer
    : '${refusal.code ?? ''}${refusal.code == null ? '' : ': '}'
          '${refusal.diagnostics}';

/// What kind of record a change is, in words: the types Scarab writes,
/// and "Other record" for the rest. An account's own record
/// (Practitioner) is named by whose it is on the page ([accountWords]).
String kindWords(AppLocalizations l, String resourceType) =>
    switch (resourceType) {
      'Patient' => l.syncKindPatient,
      'RelatedPerson' => l.syncKindCaregiver,
      'List' => l.syncKindList,
      'DocumentReference' => l.syncKindNote,
      'Practitioner' => l.syncKindPerson,
      _ => l.syncKindOther,
    };

/// Whose account a Practitioner change is: "Your account" for the person
/// signed in ([me]), "Okello's account" for someone else on this phone
/// ([names]), else an account no longer on this phone.
String accountWords(
  AppLocalizations l,
  String? accountOf,
  String me,
  Map<String, String> names,
) {
  if (accountOf == me) return l.syncKindYourAccount;
  final name = names[accountOf];
  return name == null ? l.syncKindPerson : l.syncKindAccountOf(name);
}

/// Whose work a PractitionerRole change is (their occupation and
/// specialty), named as [accountWords] names an account.
String workWords(
  AppLocalizations l,
  String? accountOf,
  String me,
  Map<String, String> names,
) {
  if (accountOf == me) return l.syncKindYourWork;
  final name = names[accountOf];
  return name == null ? l.syncKindWorkGone : l.syncKindWorkOf(name);
}

/// One change shown on the Sync page: what it is, whose patient, who saved
/// it and when; for a refused one, the main server's status and answer.
@immutable
class SyncRow {
  const SyncRow({
    required this.key,
    required this.versionId,
    required this.resourceType,
    required this.savedBy,
    this.savedAt,
    this.patientId,
    this.patientName,
    this.refusal,
    this.accountOf,
  });

  final String key;
  final String versionId;
  final String resourceType;
  final String? savedBy;
  final DateTime? savedAt;
  final String? patientId;
  final String? patientName;
  final RefusedChange? refusal;

  /// For an account's own record (Practitioner): whose account it is, by
  /// person id.
  final String? accountOf;
}

/// The Sync page's rows: refused changes, then the ones waiting. Another
/// person's change is shown only when the person signed in could open its
/// kind of record in the chart; the rest are only counted, refused and
/// waiting apart, with no patient and no type (HIPAA session 2026-12-19,
/// 45 CFR 164.514(d)(2)). The person's own changes are always shown.
typedef SyncRows = ({
  List<SyncRow> refused,
  List<SyncRow> waiting,
  int hiddenRefused,
  int hidden,
});

/// Builds [SyncRows] from [s], reading each shown record for its patient,
/// and through [accountOf] whose account each Practitioner change is.
/// A refused change is also among the waiting ones (fhirant
/// `refusedChanges`): listed once, as refused.
Future<SyncRows> syncRows(
  FhirStore store,
  SyncStatus s, {
  Future<String?> Function(String practitionerId)? accountOf,
}) async {
  final patients = <String, String?>{};
  Future<(String?, String?)> patientOf(String type, String id) async {
    String? patientId;
    if (type == 'Patient') {
      patientId = id;
    } else {
      final record = await _quietRead(store, type, id);
      patientId = record == null ? null : _patientIn(record);
    }
    if (patientId == null) return (null, null);
    if (!patients.containsKey(patientId)) {
      final p = await _quietRead(store, 'Patient', patientId);
      patients[patientId] = p is Patient ? p.displayName : null;
    }
    return (patientId, patients[patientId]);
  }

  var hidden = 0;
  var hiddenRefused = 0;
  Future<SyncRow?> row(
    String key,
    String versionId,
    String? savedBy,
    DateTime? savedAt,
    RefusedChange? refusal,
  ) async {
    final slash = key.indexOf('/');
    final type = slash < 0 ? key : key.substring(0, slash);
    final id = slash < 0 ? '' : key.substring(slash + 1);
    if (savedBy != store.personId &&
        !store.access.allows(Interaction.read, type)) {
      if (refusal == null) {
        hidden++;
      } else {
        hiddenRefused++;
      }
      return null;
    }
    final (patientId, patientName) = await patientOf(type, id);
    final account = accountOf == null
        ? null
        : switch (type) {
            'Practitioner' => await accountOf(id),
            // Whose work it is: the person its Practitioner is.
            'PractitionerRole' => switch (await _quietRead(store, type, id)) {
              final PractitionerRole r? => switch (r
                  .practitioner
                  ?.reference
                  ?.valueString
                  ?.split('/')) {
                ['Practitioner', final pid] => await accountOf(pid),
                _ => null,
              },
              _ => null,
            },
            _ => null,
          };
    return SyncRow(
      key: key,
      versionId: versionId,
      resourceType: type,
      savedBy: savedBy,
      savedAt: savedAt,
      patientId: patientId,
      patientName: patientName,
      refusal: refusal,
      accountOf: account,
    );
  }

  final savedAt = {
    for (final w in s.toSend) '${w.key}/_history/${w.versionId}': w.savedAt,
  };
  final refusedKeys = <String>{};
  final refused = <SyncRow>[];
  for (final r in s.refused) {
    final version = '${r.key}/_history/${r.versionId}';
    refusedKeys.add(version);
    final shown = await row(r.key, r.versionId, r.savedBy, savedAt[version], r);
    if (shown != null) refused.add(shown);
  }
  final waiting = <SyncRow>[];
  for (final w in s.toSend) {
    if (refusedKeys.contains('${w.key}/_history/${w.versionId}')) continue;
    final shown = await row(w.key, w.versionId, w.savedBy, w.savedAt, null);
    if (shown != null) waiting.add(shown);
  }
  return (
    refused: refused,
    waiting: waiting,
    hiddenRefused: hiddenRefused,
    hidden: hidden,
  );
}

/// A record read for its patient, or null when it cannot be: the kind is
/// checked before reading, so nothing is refused and logged as refused.
Future<Resource?> _quietRead(FhirStore store, String type, String id) async {
  if (!store.access.allows(Interaction.read, type)) return null;
  try {
    return await store.read(resourceType: type, id: id);
  } on Object {
    return null;
  }
}

/// The patient a record is about: the first of subject, patient and for
/// that names a Patient.
String? _patientIn(Resource record) {
  final json = record.toJson();
  for (final field in const ['subject', 'patient', 'for']) {
    final ref = json[field];
    if (ref is Map && ref['reference'] is String) {
      final r = ref['reference'] as String;
      if (r.startsWith('Patient/')) return r.substring('Patient/'.length);
    }
  }
  return null;
}

/// The Sync page (UI-EVIDENCE §16, §16a): where the records stand and
/// why; Sync now; the changes the main server refused, with our words for
/// why, Details, Open patient and Try again; then each change waiting,
/// by who saved it.
class SyncScreen extends ConsumerStatefulWidget {
  const SyncScreen({super.key});

  @override
  ConsumerState<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends ConsumerState<SyncScreen> {
  Future<SyncRows>? _rows;
  SyncStatus? _for;
  bool? _networkUp;
  Map<String, String> _names = const {};
  final _logged = <String>{};
  var _syncing = false;

  @override
  void initState() {
    super.initState();
    unawaited(_readNames());
  }

  Future<void> _readNames() async {
    final accounts = await ref.read(accountRegistryProvider).read();
    if (!mounted) return;
    setState(() => _names = {for (final a in accounts) a.personId: a.name});
  }

  Future<void> _readNetwork() async {
    final up = await ref.read(networkUpProvider)().catchError((_) => true);
    if (mounted && up != _networkUp) setState(() => _networkUp = up);
  }

  /// The rows for [s], read again only when it changed; each patient
  /// named is logged once per page shown.
  Future<SyncRows> _rowsFor(SyncStatus s) {
    if (_rows != null && identical(_for, s)) return _rows!;
    _for = s;
    unawaited(_readNetwork());
    final store = ref.read(fhirStoreProvider);
    return _rows =
        syncRows(
          store,
          s,
          accountOf: ref.read(sessionProvider.notifier).accountOf,
        ).then((rows) {
          final named = <ChartPatient>[];
          for (final r in [...rows.refused, ...rows.waiting]) {
            final id = r.patientId;
            if (id != null && _logged.add(id)) {
              named.add(ChartPatient(id: id, name: r.patientName));
            }
          }
          if (named.isNotEmpty) ref.read(chartLogProvider).syncShown(named);
          return rows;
        });
  }

  Future<void> _syncNow() async {
    setState(() => _syncing = true);
    try {
      await ref.read(sessionProvider.notifier).syncNow();
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final status = ref.watch(syncStatusProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l.syncTitle)),
      body: SafeArea(
        child: status == null
            ? const SizedBox.shrink()
            : ValueListenableBuilder<SyncStatus>(
                valueListenable: status,
                builder: (context, s, _) => _page(context, s),
              ),
      ),
    );
  }

  Widget _page(BuildContext context, SyncStatus s) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final now = ref.read(clockProvider)();
    final why = syncWhy(s, networkUp: _networkUp ?? true);
    final title = s.running
        ? l.syncSyncing
        : s.synced
        ? l.syncSynced(syncWhen(l, s.lastReached!, now))
        : l.syncNotSyncedNever;
    final last = s.lastReached;
    final body = switch (why) {
      null when s.running => l.syncSyncingBody,
      null => l.syncSyncedBody,
      SyncWhy.noNetwork => l.syncNoNetwork,
      SyncWhy.notAnswering => l.syncNotAnswering,
      SyncWhy.notApproved => l.lockNotApproved,
      SyncWhy.turnedAway => l.syncTurnedAway,
      SyncWhy.refused => l.syncRefusedBody(s.refused.length),
      SyncWhy.notThrough => l.syncNotThroughBody,
      SyncWhy.failed => l.syncFailedBody,
    };
    final lastLine = !s.synced && !s.running && last != null
        ? l.syncLastSynced(syncWhen(l, last, now))
        : null;
    return FutureBuilder<SyncRows>(
      future: _rowsFor(s),
      builder: (context, snap) {
        final rows = snap.data;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Semantics(
              liveRegion: true,
              container: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 16, top: 2),
                    child: Icon(
                      s.running
                          ? Icons.sync
                          : s.synced
                          ? Icons.cloud_done_outlined
                          : Icons.cloud_off_outlined,
                      color: s.synced || s.running
                          ? theme.colorScheme.primary
                          : theme.colorScheme.error,
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: theme.textTheme.titleLarge),
                        if (lastLine != null)
                          Text(lastLine, style: theme.textTheme.bodyMedium),
                        const SizedBox(height: 4),
                        Text(body, style: theme.textTheme.bodyMedium),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton.tonalIcon(
                key: const ValueKey('sync-now'),
                onPressed: s.running || _syncing ? null : _syncNow,
                icon: const Icon(Icons.sync),
                label: Text(l.syncNow),
              ),
            ),
            if (rows == null)
              const Padding(
                padding: EdgeInsets.only(top: 24),
                child: LinearProgressIndicator(),
              )
            else
              ..._lists(context, rows, s, now),
          ],
        );
      },
    );
  }

  List<Widget> _lists(
    BuildContext context,
    SyncRows rows,
    SyncStatus s,
    DateTime now,
  ) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final me = ref.read(fhirStoreProvider).personId;
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 8),
      child: Semantics(
        header: true,
        child: Text(text, style: theme.textTheme.titleMedium),
      ),
    );
    final waiting = rows.waiting.length + rows.hidden;
    // Others' changes, after the person's own, by who saved them.
    final mine = [
      for (final r in rows.waiting)
        if (r.savedBy == me) r,
    ];
    final others = <String?, List<SyncRow>>{};
    for (final r in rows.waiting) {
      if (r.savedBy != me) (others[r.savedBy] ??= []).add(r);
    }
    final refusedCount = rows.refused.length + rows.hiddenRefused;
    return [
      if (refusedCount > 0) ...[
        heading(l.syncRefusedHeading(refusedCount)),
        for (final r in rows.refused) _RefusedTile(row: r, now: now),
        if (rows.hiddenRefused > 0)
          Text(
            l.syncHiddenRefused(rows.hiddenRefused),
            style: theme.textTheme.bodyMedium,
          ),
      ],
      // None waiting: said once, with no heading over it.
      if (waiting == 0)
        Padding(
          padding: const EdgeInsets.only(top: 24),
          child: Text(
            refusedCount == 0 ? l.syncNothingWaiting : l.syncNothingElse,
            style: theme.textTheme.bodyMedium,
          ),
        )
      else
        heading(l.syncWaitingHeading(waiting)),
      for (final r in mine)
        _changeTile(context, r, l.syncSavedByYou(_when(l, r, now))),
      for (final MapEntry(key: by, value: list) in others.entries) ...[
        // "Sent when <name> signs in" only for someone who can.
        if (_names[by] case final name?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              l.syncWaitsFor(name),
              style: theme.textTheme.labelLarge,
            ),
          ),
        for (final r in list)
          _changeTile(
            context,
            r,
            by == null
                ? l.syncSaved(_when(l, r, now))
                : l.syncSavedBy(_when(l, r, now), _nameOf(l, by)),
          ),
      ],
      if (rows.hidden > 0)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            l.syncHidden(rows.hidden),
            style: theme.textTheme.bodyMedium,
          ),
        ),
    ];
  }

  String _when(AppLocalizations l, SyncRow r, DateTime now) =>
      r.savedAt == null ? '' : syncWhen(l, r.savedAt!, now);

  String _nameOf(AppLocalizations l, String? personId) =>
      (personId == null ? null : _names[personId]) ?? l.syncSomeone;

  /// What a change is, in words: whose account, for an account's record.
  String _kindOf(AppLocalizations l, SyncRow r) => switch (r.resourceType) {
    'Practitioner' => accountWords(
      l,
      r.accountOf,
      ref.read(fhirStoreProvider).personId,
      _names,
    ),
    'PractitionerRole' => workWords(
      l,
      r.accountOf,
      ref.read(fhirStoreProvider).personId,
      _names,
    ),
    _ => kindWords(l, r.resourceType),
  };

  Widget _changeTile(BuildContext context, SyncRow r, String saved) {
    final l = context.l10n;
    final kind = _kindOf(l, r);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(
        r.patientName == null ? kind : l.syncRow(kind, r.patientName!),
      ),
      subtitle: Text(saved),
    );
  }
}

/// A refused change: what and whose; our words for why; who saved it and
/// when; Details with the main server's own answer;
/// Open patient; Try again (a sync: every sync tries each refused change
/// again, fhirant `refusedChanges`).
class _RefusedTile extends ConsumerStatefulWidget {
  const _RefusedTile({required this.row, required this.now});

  final SyncRow row;
  final DateTime now;

  @override
  ConsumerState<_RefusedTile> createState() => _RefusedTileState();
}

class _RefusedTileState extends ConsumerState<_RefusedTile> {
  var _details = false;
  var _trying = false;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final r = widget.row;
    final refusal = r.refusal!;
    final page = context.findAncestorStateOfType<_SyncScreenState>();
    final kind = page?._kindOf(l, r) ?? kindWords(l, r.resourceType);
    final when = r.savedAt == null ? '' : syncWhen(l, r.savedAt!, widget.now);
    final me = ref.read(fhirStoreProvider).personId;
    final saved = r.savedBy == null
        ? l.syncSaved(when)
        : r.savedBy == me
        ? l.syncSavedByYou(when)
        : l.syncSavedBy(when, page?._nameOf(l, r.savedBy) ?? l.syncSomeone);
    return Card.outlined(
      key: ValueKey('refused-${r.key}/${r.versionId}'),
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              r.patientName == null ? kind : l.syncRow(kind, r.patientName!),
              style: theme.textTheme.titleSmall,
            ),
            Text(saved, style: theme.textTheme.bodySmall),
            const SizedBox(height: 4),
            Text(
              refusalWords(
                l,
                refusal.status,
                code: refusal.code,
                yours: r.savedBy == me,
              ),
            ),
            // Another person's change goes up only while they are signed
            // in (fhirant startAsPeople): Try again cannot send it.
            if (r.savedBy != me && page?._names[r.savedBy] != null)
              Text(
                l.syncRetriedWhen(page!._names[r.savedBy]!),
                style: theme.textTheme.bodySmall,
              ),
            if (_details)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: SelectableText(
                  contextMenuBuilder: scarabTextMenu,
                  l.syncAnswer(refusal.status, answerDetails(refusal)),
                  style: theme.textTheme.bodySmall,
                ),
              ),
            Wrap(
              spacing: 8,
              children: [
                if (r.patientId != null)
                  FilledButton.tonal(
                    onPressed: () => unawaited(
                      context.router.push(ChartRoute(patientId: r.patientId!)),
                    ),
                    child: Text(l.syncOpenPatient),
                  ),
                if (r.savedBy == me)
                  TextButton(
                    onPressed: _trying
                        ? null
                        : () async {
                            setState(() => _trying = true);
                            try {
                              await ref
                                  .read(sessionProvider.notifier)
                                  .syncNow();
                            } finally {
                              if (mounted) setState(() => _trying = false);
                            }
                          },
                    child: Text(l.syncTryAgain),
                  ),
                TextButton(
                  onPressed: () => setState(() => _details = !_details),
                  child: Text(_details ? l.syncHideDetails : l.syncDetails),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
