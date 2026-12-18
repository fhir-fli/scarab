import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/patient_facts.dart';
import 'package:scarab/core/security/session.dart' show clockProvider;
import 'package:scarab/features/chart/widgets/chart_card.dart' show clinicalDay;
import 'package:scarab/features/messaging/conversations.dart';
import 'package:scarab/features/patient_list_hub/widgets/patient_views.dart'
    show numberStyle;
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';

/// From this width the list and the open conversation sit side by side
/// (Material 3 list-detail: two panes in the expanded window class, from
/// 840 dp).
const listDetailWidth = 840.0;

/// The list's width beside a conversation (Material 3, applying layout,
/// expanded: "the fixed pane should have a width of 360dp by default").
const listPaneWidth = 360.0;

/// The list of conversations (the-tinkering messages-v1; scarab
/// SCREEN-MESSAGING.md §4): a search box, then consult requests not yet
/// accepted, then pinned, then newest. [header] is the search box, drawn by
/// the hub as on Patients.
class ConversationList extends ConsumerWidget {
  const ConversationList({
    super.key,
    required this.header,
    required this.query,
    required this.openId,
    required this.onOpen,
    this.controller,
  });

  final Widget header;
  final String query;

  /// The conversation open beside the list, marked (Material 3
  /// list-detail: a selected state "appears only in list view for
  /// two-pane layouts").
  final String? openId;
  final ValueChanged<String> onOpen;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final all = ref.watch(conversationsProvider);
    final patients = {
      for (final p in ref.watch(allPatientsProvider).value ?? <PatientFacts>[])
        p.id: p,
    };
    final today = ref.watch(clockProvider)();
    final q = fold(query.trim());
    final shown = [
      for (final c in ordered(all))
        if (q.isEmpty || _matches(c, patients[c.patientId], q)) c,
    ];
    return CustomScrollView(
      key: const ValueKey('conversation-list'),
      controller: controller,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: header,
          ),
        ),
        if (shown.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                query.trim().isEmpty
                    ? l.msgNoneYet
                    : l.msgNoneFound(query.trim()),
              ),
            ),
          ),
        SliverList.separated(
          itemCount: shown.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, i) {
            final c = shown[i];
            final p = patients[c.patientId];
            return ConversationRow(
              conversation: c,
              patient: p,
              similar:
                  p?.name != null &&
                  patients.values.any(
                    (o) =>
                        o.id != p!.id &&
                        o.name != null &&
                        similarNames(o.name!, p.name!),
                  ),
              today: today,
              selected: c.id == openId,
              onTap: () => onOpen(c.id),
            );
          },
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 96)),
      ],
    );
  }

  static bool _matches(ConversationSummary c, PatientFacts? p, String q) =>
      [c.who, c.last, ?p?.name, ?p?.number].any((s) => fold(s).contains(q));
}

/// One conversation (SCREEN-MESSAGING.md §4): who and when; the patient,
/// name then number, with Similar name; the last message on one line and
/// the unread count. A screen reader hears everything the row shows.
class ConversationRow extends StatelessWidget {
  const ConversationRow({
    super.key,
    required this.conversation,
    required this.patient,
    required this.similar,
    required this.today,
    required this.onTap,
    this.selected = false,
  });

  final ConversationSummary conversation;
  final PatientFacts? patient;

  /// The patient's name is like another's on this phone (patients-v15).
  final bool similar;
  final DateTime today;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final c = conversation;
    final p = patient;
    final unread = c.unread > 0;
    final when = whenText(context, c.at, today);
    final bold = unread ? const TextStyle(fontWeight: FontWeight.bold) : null;
    final label = [
      c.who,
      if (c.consultRequest) l.msgConsultRequest,
      if (c.pinned) l.msgPinned,
      if (unread) l.msgUnread(c.unread),
      if (p != null) l.msgAbout(p.name ?? '', p.number ?? ''),
      if (similar) l.ptSimilar,
      c.last,
      when,
    ].join(', ');
    return KeyedSubtree(
      key: const ValueKey('conversation-row'),
      child: Semantics(
        identifier: c.id,
        label: label,
        button: true,
        selected: selected,
        excludeSemantics: true,
        onTap: onTap,
        child: ListTile(
          selected: selected,
          onTap: onTap,
          isThreeLine: p != null,
          leading: CircleAvatar(
            child: c.group ? const Icon(Icons.group) : Text(_initials(c.who)),
          ),
          // Who, then when; the time moves under the name when both do not
          // fit (large text).
          title: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Text(c.who, style: bold),
              Text(when, style: text.labelSmall),
            ],
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (p != null)
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: p.name ?? ''),
                      if (p.number != null) ...[
                        const TextSpan(text: ' · '),
                        TextSpan(
                          // A record number never splits across lines.
                          text: p.number!.replaceAll('-', '\u2011'),
                          style: numberStyle(text.bodyMedium),
                        ),
                      ],
                      if (similar) ...[
                        const TextSpan(text: ' '),
                        // Kept whole on one line.
                        TextSpan(
                          text: l.ptSimilar.replaceAll(' ', '\u00a0'),
                          style: text.labelSmall,
                        ),
                      ],
                    ],
                  ),
                ),
              // The last message on one line, cut; then the consult label
              // and the unread count or pin, which wrap rather than cut.
              Row(
                children: [
                  Expanded(
                    child: Text(
                      c.last,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: bold,
                    ),
                  ),
                  if (c.consultRequest)
                    Flexible(
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(start: 8),
                        child: Text(
                          l.msgConsultRequest,
                          style: text.labelSmall?.copyWith(
                            color: theme.colorScheme.onErrorContainer,
                            backgroundColor: theme.colorScheme.errorContainer,
                          ),
                        ),
                      ),
                    ),
                  if (unread)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: 8),
                      // Badge's own offset would sit it left of the time
                      // above; drawn as a badge, aligned to the end.
                      child: Container(
                        constraints: const BoxConstraints(minWidth: 16),
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        decoration: ShapeDecoration(
                          color: theme.colorScheme.error,
                          shape: const StadiumBorder(),
                        ),
                        child: Text(
                          c.unread > 999 ? '999+' : '${c.unread}',
                          textAlign: TextAlign.center,
                          style: text.labelSmall?.copyWith(
                            color: theme.colorScheme.onError,
                          ),
                        ),
                      ),
                    )
                  else if (c.pinned)
                    const Padding(
                      padding: EdgeInsetsDirectional.only(start: 8),
                      child: Icon(Icons.push_pin_outlined, size: 18),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _initials(String name) => name
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .map((w) => w[0].toUpperCase())
      .take(2)
      .join();
}

/// When a message came: the time today, Yesterday, then the date with its
/// year (a date is never shown without its year).
String whenText(BuildContext context, DateTime at, DateTime today) {
  final l = context.l10n;
  final day = DateTime(at.year, at.month, at.day);
  final d = DateTime(today.year, today.month, today.day).difference(day).inDays;
  return switch (d) {
    0 => DateFormat.Hm(l.formatLocale).format(at),
    1 => l.msgYesterday,
    _ => clinicalDay(l).format(at),
  };
}

/// The open conversation (SCREEN-MESSAGING.md §4): who, and the patient
/// with their number. What goes under it, the messages and the box to
/// write, is the next screen to design (the-tinkering, then Miami screens).
class ConversationPane extends ConsumerWidget {
  const ConversationPane({super.key, required this.conversationId, this.back});

  final String conversationId;
  final Widget? back;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final c = ref
        .watch(conversationsProvider)
        .where((x) => x.id == conversationId)
        .firstOrNull;
    if (c == null) return const SizedBox.shrink();
    final p = (ref.watch(allPatientsProvider).value ?? <PatientFacts>[])
        .where((x) => x.id == c.patientId)
        .firstOrNull;
    return Column(
      key: const ValueKey('conversation-pane'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 16, 8),
          child: Row(
            children: [
              ?back,
              if (back == null) const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.who, style: text.titleMedium),
                    if (p != null)
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: p.name ?? ''),
                            if (p.number != null) ...[
                              const TextSpan(text: ' · '),
                              TextSpan(
                                text: p.number!.replaceAll('-', '‑'),
                                style: numberStyle(text.bodyMedium),
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }
}
