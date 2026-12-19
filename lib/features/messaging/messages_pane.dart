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
    final patients =
        ref.watch(allPatientsProvider).value ?? const <PatientFacts>[];
    final today = ref.watch(clockProvider)();
    final q = fold(query.trim());
    final rows = [
      for (final c in ordered(all)) (c, ConversationPatient.of(c, patients)),
    ];
    final shown = [
      for (final r in rows)
        if (q.isEmpty || _matches(r.$1, r.$2, q)) r,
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
            final (c, p) = shown[i];
            return ConversationRow(
              conversation: c,
              patient: p,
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

  static bool _matches(
    ConversationSummary c,
    ConversationPatient? p,
    String q,
  ) => [
    c.who,
    c.last,
    ?p?.name,
    ?p?.number,
  ].any((s) => fold(s).contains(q));
}

/// The patient a conversation is about, as its row shows them: the name
/// and second identifier from this phone's record, else as the
/// conversation carries them (tremulator PATIENT-LINK: a tied conversation
/// "shows the patient's name and a second identifier"; one outside the
/// group "sees the name and second identifier carried in the encrypted
/// message"), so a row about a patient never shows less.
class ConversationPatient {
  const ConversationPatient({
    required this.name,
    this.number,
    this.born,
    this.similar = false,
  });

  final String name;

  /// The record number; when there is none, [born] is the second
  /// identifier.
  final String? number;
  final DateTime? born;

  /// The name is like another patient's on this phone (patients-v15).
  final bool similar;

  static ConversationPatient? of(
    ConversationSummary c,
    List<PatientFacts> onPhone,
  ) {
    if (c.patientId == null) return null;
    final here = onPhone.where((p) => p.id == c.patientId).firstOrNull;
    final name = here?.name ?? c.patientName!;
    final number = here?.number ?? c.patientNumber;
    // Compared with every other patient on this phone, by name, as the
    // Patients screen marks them (similarAmong); the patient may not be on
    // this phone, so the name is the one the row shows.
    final similar = onPhone.any(
      (o) =>
          o.id != c.patientId && o.name != null && similarNames(o.name!, name),
    );
    return ConversationPatient(
      name: name,
      number: number,
      born: number == null ? c.patientBorn ?? _born(here) : null,
      similar: similar,
    );
  }

  static DateTime? _born(PatientFacts? p) {
    final b = p?.birthDate?.valueDateTime;
    return b == null ? null : DateTime(b.year, b.month, b.day);
  }

  /// What a screen reader hears for the patient.
  String spoken(AppLocalizations l) => number != null
      ? l.msgAbout(name, number!)
      : l.msgAboutBorn(name, born == null ? '' : clinicalDay(l).format(born!));

  /// The patient line: name · number (never split across lines), or name ·
  /// date of birth; then Similar name.
  InlineSpan line(BuildContext context, {bool marked = true}) {
    final l = context.l10n;
    final text = Theme.of(context).textTheme;
    return TextSpan(
      children: [
        TextSpan(text: name),
        const TextSpan(text: ' · '),
        if (number != null)
          TextSpan(
            text: number!.replaceAll('-', '‑'),
            style: numberStyle(text.bodyMedium),
          )
        else if (born != null)
          TextSpan(text: clinicalDay(l).format(born!)),
        if (marked && similar) ...[
          const TextSpan(text: ' '),
          // Kept whole on one line.
          TextSpan(
            text: l.ptSimilar.replaceAll(' ', ' '),
            style: text.labelSmall,
          ),
        ],
      ],
    );
  }
}

/// One conversation (SCREEN-MESSAGING.md §4): who and when; the patient,
/// name then number, with Similar name; the last message on one line and
/// the unread count. A screen reader hears everything the row shows.
class ConversationRow extends StatelessWidget {
  const ConversationRow({
    super.key,
    required this.conversation,
    required this.patient,
    required this.today,
    required this.onTap,
    this.selected = false,
  });

  final ConversationSummary conversation;
  final ConversationPatient? patient;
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
      if (p != null) p.spoken(l),
      if (p?.similar ?? false) l.ptSimilar,
      c.last,
      when,
    ].join(', ');
    final tag = c.consultRequest
        ? Text(
            l.msgConsultRequest,
            style: text.labelSmall?.copyWith(
              color: theme.colorScheme.onErrorContainer,
              backgroundColor: theme.colorScheme.errorContainer,
            ),
          )
        : null;
    final mark = unread
        // Badge's own offset would sit it left of the time above; drawn as
        // a badge, aligned to the end.
        ? Container(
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
          )
        : c.pinned
        ? const Icon(Icons.push_pin_outlined, size: 18)
        : null;
    final last = Text(
      c.last,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: bold,
    );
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
              if (p != null) Text.rich(p.line(context)),
              // The last message on one line, cut; the consult label and the
              // count or pin after it. When those would leave the message
              // less than half the line (large text), they move onto a line
              // of their own (the-tinkering messages-v1 wraps them).
              LayoutBuilder(
                builder: (context, box) {
                  final after = [
                    ?tag,
                    ?mark,
                  ];
                  if (after.isEmpty) return last;
                  final scaler = MediaQuery.textScalerOf(context);
                  final style = text.labelSmall;
                  double width(String s) {
                    final tp = TextPainter(
                      text: TextSpan(text: s, style: style),
                      textScaler: scaler,
                      textDirection: Directionality.of(context),
                      maxLines: 1,
                    )..layout();
                    final w = tp.width;
                    tp.dispose();
                    return w;
                  }

                  final need =
                      (c.consultRequest ? width(l.msgConsultRequest) + 8 : 0) +
                      (mark != null ? width('${c.unread}') + 16 : 0);
                  if (need <= box.maxWidth / 2) {
                    return Row(
                      children: [
                        Expanded(child: last),
                        for (final w in after)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(
                              start: 8,
                            ),
                            child: w,
                          ),
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      last,
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: after,
                      ),
                    ],
                  );
                },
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
/// with their second identifier. What goes under it, the messages and the
/// box to write, is the next screen to design (the-tinkering, then Miami
/// screens).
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
    final p = ConversationPatient.of(
      c,
      ref.watch(allPatientsProvider).value ?? const <PatientFacts>[],
    );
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
                    if (p != null) Text.rich(p.line(context)),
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
