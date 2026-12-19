import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/sync/records_sync.dart';
import 'package:scarab/features/chart/widgets/chart_card.dart' show dayAndTime;
import 'package:scarab/features/sync/screens/sync_screen.dart';
import 'package:scarab/l10n/l10n.dart';

/// Where the open session's records stand with the main server; null when
/// no session is open. Read again whenever the session changes.
final syncStatusProvider = Provider<ValueListenable<SyncStatus>?>((ref) {
  ref.watch(sessionProvider);
  return ref.read(sessionProvider.notifier).syncStatus;
});

/// When the last sync went through, as the sync words say it: the time
/// alone today; otherwise the day, with its year, and the time
/// ([dayAndTime]: a date is never shown without its year). UI-EVIDENCE
/// §16a: Android's Settings, Joplin, Dynamics 365 and OpenSRP FHIR Core
/// show the date with the time.
String syncWhen(AppLocalizations l, DateTime at, DateTime now) {
  final local = at.toLocal();
  final today = now.toLocal();
  final sameDay =
      local.year == today.year &&
      local.month == today.month &&
      local.day == today.day;
  return sameDay
      ? DateFormat.Hm(l.formatLocale).format(local)
      : dayAndTime(l, local);
}

/// The sync words (UI-EVIDENCE §16, §16a): "Syncing" while a sync runs;
/// "Synced <time>" only when everything on the phone is on the main server
/// ([SyncStatus.synced]); otherwise "Not synced, last synced <time>", or
/// "Not synced" when it never went through. Null when the phone has joined
/// no main server: nothing is synced and nothing is said.
String? syncWords(AppLocalizations l, SyncStatus s, DateTime now) {
  if (s.mainServer == null) return null;
  if (s.running) return l.syncSyncing;
  final last = s.lastReached;
  if (s.synced) return l.syncSynced(syncWhen(l, last!, now));
  return last == null
      ? l.syncNotSyncedNever
      : l.syncNotSynced(syncWhen(l, last, now));
}

/// Opens the Sync page.
Future<void> openSync(BuildContext context) => Navigator.of(
  context,
).push(MaterialPageRoute<void>(builder: (_) => const SyncScreen()));

/// The sync words as a button that opens the Sync page, beside the
/// patient count at the top of Patients; they scroll away with the list.
/// Nothing when the phone has joined no main server.
class SyncLine extends ConsumerWidget {
  const SyncLine({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(syncStatusProvider);
    if (status == null) return const SizedBox.shrink();
    final now = ref.watch(clockProvider);
    return ValueListenableBuilder<SyncStatus>(
      valueListenable: status,
      builder: (context, s, _) {
        final l = context.l10n;
        final words = syncWords(l, s, now());
        if (words == null) return const SizedBox.shrink();
        final icon = s.running
            ? Icons.sync
            : s.synced
            ? Icons.cloud_done_outlined
            : Icons.cloud_off_outlined;
        return TextButton.icon(
          key: const ValueKey('sync-line'),
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
            alignment: AlignmentDirectional.centerStart,
          ),
          onPressed: () => openSync(context),
          icon: Icon(icon),
          label: Semantics(
            hint: l.syncOpen,
            child: Text(words, softWrap: true),
          ),
        );
      },
    );
  }
}

/// Said on Patients, Lists and the Messages list (never inside an open
/// chat: Tremulator, 2026-12-19) only when the main server refused a
/// change: waiting will not send it. Being out of reach is not said here.
/// Review opens the Sync page.
class RefusedBanner extends ConsumerWidget {
  const RefusedBanner({
    super.key,
    this.padding = const EdgeInsets.fromLTRB(16, 8, 16, 0),
  });

  /// Room around it: the default for a full-width page; less inside a
  /// header that has its own margins (the Messages list).
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(syncStatusProvider);
    if (status == null) return const SizedBox.shrink();
    return ValueListenableBuilder<SyncStatus>(
      valueListenable: status,
      builder: (context, s, _) {
        if (s.refused.isEmpty) return const SizedBox.shrink();
        final l = context.l10n;
        final scheme = Theme.of(context).colorScheme;
        return Padding(
          padding: padding,
          child: Semantics(
            container: true,
            liveRegion: true,
            child: Material(
              key: const ValueKey('refused-banner'),
              color: scheme.errorContainer,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 8),
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 8,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.error_outline,
                          color: scheme.onErrorContainer,
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            l.syncRefusedBanner(s.refused.length),
                            style: TextStyle(color: scheme.onErrorContainer),
                          ),
                        ),
                      ],
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: scheme.onErrorContainer,
                      ),
                      onPressed: () => openSync(context),
                      child: Text(l.syncReview),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
