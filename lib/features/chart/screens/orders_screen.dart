import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/features/chart/screens/chart_screen.dart';
import 'package:scarab/features/chart/widgets/chart_card.dart';
import 'package:scarab/features/chart/widgets/medicine_words.dart';
import 'package:scarab/l10n/l10n.dart';

/// The Orders page (the-tinkering visit-v43, visit-v44): a place to read
/// every order, Current or Past, in four groups: Care and nursing, Tests,
/// Medicines, Referrals. A row: the order and its details; when it starts
/// (or is due, was taken, was held); its status and who ordered it when.
/// Held orders stay in Current with the reason. Anything ordered twice is
/// marked on both rows, naming the other. Orders are written in the
/// writing pane; nothing here writes one.
@RoutePage()
class OrdersScreen extends ConsumerStatefulWidget {
  const OrdersScreen({
    @PathParam.inherit('patientId') required this.patientId,
    super.key,
  });

  final String patientId;

  @override
  ConsumerState<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends ConsumerState<OrdersScreen> {
  var _past = false;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final orders = ref.watch(ordersProvider(widget.patientId));
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: Text(
            l.menuOrders,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        Card(
          clipBehavior: Clip.antiAlias,
          child: switch (orders) {
            AsyncData(:final value) => _Groups(
              value,
              past: _past,
              onPast: (p) => setState(() => _past = p),
            ),
            AsyncError(:final error) => Padding(
              padding: const EdgeInsets.all(16),
              child: Text(l.loadFailed('$error')),
            ),
            _ => const LinearProgressIndicator(),
          },
        ),
      ],
    );
  }
}

/// One row of any group, in words.
class _Line {
  _Line({
    required this.key,
    required this.label,
    required this.order,
    required this.detail,
    required this.when,
    required this.status,
    required this.by,
    this.at,
    this.held = false,
    this.why = '',
  });

  /// What counts as the same thing ordered: the group and the order's
  /// name (a medicine's name before its form).
  final String key;

  /// How the other row names this one in "also: …".
  final String label;
  final InlineSpan order;
  final String detail;
  final String when;
  final String status;
  final String by;
  final bool held;
  final String why;

  /// The time in the When column, which orders a group newest first.
  final DateTime? at;

  /// The other rows ordering the same thing.
  List<_Line> twins = const [];
}

class _Groups extends StatelessWidget {
  const _Groups(this.orders, {required this.past, required this.onPast});

  final Orders orders;
  final bool past;
  final ValueChanged<bool> onPast;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = chartMuted(context);
    // A time as precise as it was written: day and time, in this device's
    // time zone; a day; a month; a year. No time is made up for a date.
    String at(FhirDateTime? t) {
      final time = t?.valueDateTime;
      final written = t?.valueString ?? '';
      if (time == null) return '';
      final f = l.formatLocale;
      return switch (written.length) {
        > 10 =>
          '${DateFormat.MMMd(f).format(time.toLocal())} '
              '${DateFormat.Hm(f).format(time.toLocal())}',
        10 => DateFormat.MMMd(f).format(time),
        7 => DateFormat.yMMM(f).format(time),
        _ => DateFormat.y(f).format(time),
      };
    }

    String words(List<String?> parts, String sep) =>
        parts.nonNulls.where((s) => s.isNotEmpty).join(sep);
    String by(String? who, FhirDateTime? on) => words([who, at(on)], ', ');
    // How another row names this one in "also: …", as visit-v44 writes it:
    // the order, ", who" when known, then " when".
    String also(String what, String? who, FhirDateTime? on) => words([
      words([what, who], ', '),
      at(on),
    ], ' ');
    bool isPast(String status) =>
        const {'completed', 'revoked'}.contains(status);
    const bold = TextStyle(fontWeight: FontWeight.w700);

    _Line service(ServiceOrder o) {
      final r = o.request;
      final name = r.code?.display ?? '';
      final test = o.group == OrderGroup.tests;
      final status = r.status.valueString ?? '';
      final occurrence = switch (r.occurrenceX) {
        final FhirDateTime d => d,
        final Period p => p.start,
        _ => null,
      };
      final task = o.progress;
      // A Task not yet acted on (requested … ready) keeps the order's
      // word beside its own; one under way or done speaks for itself.
      final acted =
          task != null &&
          !const {
            'draft',
            'requested',
            'received',
            'accepted',
            'ready',
          }.contains(task.status.valueString);
      final taskWords = task?.businessStatus?.display ?? '';
      // Only an order in force is described by where it has got to; a held,
      // stopped, replaced or finished one by its own status first. R4
      // request-status on-hold, verbatim (CodeSystem-request-status.json
      // 4.0.1, read 2026-12-10): "The request (and any implicit
      // authorization to act) has been temporarily withdrawn but is expected
      // to resume in the future."
      final live = status == 'active';
      final word = switch (status) {
        'active' => l.ordStatus(switch (o.group) {
          OrderGroup.tests => 'ordered',
          OrderGroup.referrals => 'requested',
          OrderGroup.care => 'active',
        }),
        'on-hold' => l.ordStatus('onhold'),
        'revoked' when o.replacedBy != null => l.ordReplacedAt(
          at(o.replacedBy!.authoredOn),
        ),
        'revoked' => switch (r.occurrencePeriod?.end) {
          final end? when end.valueDateTime != null => l.ordStoppedAt(at(end)),
          _ => l.ordStatus('stopped'),
        },
        'completed' => l.ordStatus('completed'),
        _ => l.ordStatus('unknown'),
      };
      final dueAt = occurrence?.valueDateTime;
      final due =
          test &&
              status == 'active' &&
              task == null &&
              dueAt != null &&
              (occurrence?.valueString?.length ?? 0) > 10
          ? l.ordDueAt(DateFormat.Hm(l.formatLocale).format(dueAt.toLocal()))
          : null;
      final sep = test ? ' — ' : ' · ';
      // Where the work stands with no words for it: completed, under way,
      // paused (R4 task-status on-hold, verbatim, CodeSystem-task-status.json
      // 4.0.1, read 2026-12-10: "The task has been started but work has been
      // paused."); else the order's own word.
      final taskWord = switch (task?.status.valueString) {
        'completed' => l.ordStatus('completed'),
        'in-progress' => l.ordStatus('inprogress'),
        'on-hold' => l.ordStatus('onhold'),
        _ => word,
      };
      final statusText = switch ((live, acted)) {
        (true, true) when taskWords.isNotEmpty => taskWords,
        (true, true) => taskWord,
        (true, false) => words([word, taskWords, due], sep),
        _ when status == 'on-hold' => words([word, taskWords], sep),
        _ => word,
      };
      // When: taken or done for a test under way; due for one waiting;
      // else from when it starts, or was written.
      final done = task?.executionPeriod?.start;
      final start = occurrence ?? r.authoredOn;
      final (label, shown) = switch (done) {
        final t? when test && t.valueDateTime != null => (
          task!.status.valueString == 'completed' ? 'done' : 'taken',
          t,
        ),
        _ when test && occurrence != null => ('due', occurrence),
        _ => ('from', start),
      };
      final who = r.requester?.display?.valueString;
      final on = r.authoredOn;
      return _Line(
        key: '${o.group.name}:${name.toLowerCase()}',
        label: also(name, who, on),
        order: TextSpan(text: name, style: bold),
        detail: words([
          for (final d in r.orderDetail ?? <CodeableConcept>[]) d.display,
        ], '; '),
        when: at(shown).isEmpty ? '' : l.ordWhen(label, at(shown)),
        at: shown?.valueDateTime,
        status: statusText,
        by: by(who, on),
      );
    }

    _Line diet(NutritionOrder n) {
      final who = n.orderer?.display?.valueString;
      final on = n.dateTime;
      final what = words([
        for (final t in n.oralDiet?.type ?? <CodeableConcept>[]) t.display,
        n.oralDiet?.instruction?.valueString,
      ], '; ');
      return _Line(
        key: 'care:${l.ordDiet.toLowerCase()}',
        label: also(words([l.ordDiet, what], ', '), who, on),
        order: TextSpan(text: l.ordDiet, style: bold),
        detail: what,
        when: at(on).isEmpty ? '' : l.ordWhen('from', at(on)),
        at: on.valueDateTime,
        status: l.ordStatus(switch (n.status.valueString) {
          'active' => 'active',
          'on-hold' => 'onhold',
          'completed' => 'completed',
          'revoked' => 'stopped',
          _ => 'unknown',
        }),
        by: by(who, on),
      );
    }

    _Line? medicine(MedicineRow m) {
      final o = m.order;
      // Orders only, as for the other groups: not a proposal, a plan or a
      // draft.
      if (o == null ||
          o.status.valueString == 'draft' ||
          !const {
            'order',
            'original-order',
            'reflex-order',
            'filler-order',
            'instance-order',
          }.contains(o.intent.valueString)) {
        return null;
      }
      final d = o.dosageInstruction?.firstOrNull;
      final name = m.name.split(' – ').first;
      final held = o.status.valueString == 'on-hold';
      final first = [
        for (final x in o.dosageInstruction ?? <Dosage>[])
          ?x.timing?.repeat?.boundsPeriod?.start,
      ].firstOrNull;
      // When it was held: the time its status changed (R5
      // MedicationRequest.statusChanged, carried in R4 by its cross-version
      // extension); blank when not recorded. authoredOn is when it was
      // written, not when it was held.
      final heldAt = held ? statusChanged(o) : null;
      final shown = held ? heldAt : first ?? o.authoredOn;
      final on = o.authoredOn;
      final who = o.requester?.display?.valueString;
      final head = words([name, if (d != null) medicineDose(d)], ' ');
      final rest = words([
        d?.route?.display,
        if (d != null) medicineOften(l, d),
      ], ' ');
      final reasons = words([
        for (final c in o.reasonCode ?? <CodeableConcept>[]) c.display,
      ], ', ');
      return _Line(
        key: 'meds:${name.toLowerCase()}',
        label: also(words([head, rest], ' '), who, on),
        order: TextSpan(
          children: [
            // Name and dose never wrap apart.
            TextSpan(text: head.replaceAll(' ', ' '), style: bold),
            if (rest.isNotEmpty) TextSpan(text: ' $rest'),
          ],
        ),
        detail: reasons.isEmpty ? '' : l.medFor(reasons),
        when: at(shown).isEmpty
            ? ''
            : l.ordWhen(held ? 'held' : 'from', at(shown)),
        status: l.medStatus((o.status.valueString ?? '').replaceAll('-', '')),
        held: held,
        why: held
            ? words([
                o.statusReason?.display,
                for (final n in o.note ?? <Annotation>[]) n.text.valueString,
              ], '; ')
            : '',
        by: by(who, on),
      );
    }

    final services = [
      for (final o in orders.services)
        if (isPast(o.request.status.valueString ?? '') == past) o,
    ];
    // Newest first by the time shown; undated last; then by name. Medicines
    // keep the Medicines page's order.
    List<_Line> newest(List<_Line> rows) => rows
      ..sort((a, b) {
        final (x, y) = (a.at, b.at);
        final byTime = x == null || y == null
            ? (x == null ? 1 : 0) - (y == null ? 1 : 0)
            : y.compareTo(x);
        return byTime != 0 ? byTime : a.label.compareTo(b.label);
      });
    List<_Line> of(OrderGroup g) => newest([
      for (final o in services)
        if (o.group == g) service(o),
    ]);
    final groups = <(String, List<_Line>, Widget?)>[
      (
        l.ordCare,
        newest([
          ...of(OrderGroup.care),
          for (final n in orders.diets)
            if (isPast(n.status.valueString ?? '') == past) diet(n),
        ]),
        null,
      ),
      (
        l.ordTests,
        of(OrderGroup.tests),
        past ? null : _Link(l.ordResultsInStudies, ChartSection.studies),
      ),
      (
        l.menuMeds,
        [
          for (final m
              in past ? orders.medicines.past : orders.medicines.current)
            ?medicine(m),
        ],
        _Link(l.ordDosesInMedicines, ChartSection.meds),
      ),
      (l.ordReferrals, of(OrderGroup.referrals), null),
    ];
    // Ordered twice: the same thing among the orders shown.
    final all = [for (final g in groups) ...g.$2];
    for (final r in all) {
      r.twins = [
        for (final o in all)
          if (!identical(o, r) && o.key == r.key) o,
      ];
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: SegmentedButton<bool>(
              segments: [
                ButtonSegment(value: false, label: Text(l.medCurrent)),
                ButtonSegment(value: true, label: Text(l.medPast)),
              ],
              selected: {past},
              onSelectionChanged: (s) => onPast(s.first),
            ),
          ),
        ),
        for (final (title, rows, link) in groups) ...[
          GroupBand(title),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Text(l.ordNone, style: muted),
            )
          else
            _Table(rows),
          ?link,
        ],
        const SizedBox(height: 8),
      ],
    );
  }
}

/// A link to the page that holds the rest (results, doses).
class _Link extends StatelessWidget {
  const _Link(this.text, this.section);

  final String text;
  final ChartSection section;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: TextButton(
        style: TextButton.styleFrom(
          padding: EdgeInsets.zero,
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.padded,
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
        onPressed: () => ChartNav.of(context).open(section),
        child: Text(
          text,
          style: const TextStyle(decoration: TextDecoration.underline),
        ),
      ),
    ),
  );
}

/// The rows of a group: a table where the page is wide (Order, When 150,
/// Status 240, as the prototype), stacked on a phone.
class _Table extends StatelessWidget {
  const _Table(this.rows);

  final List<_Line> rows;

  static const _narrow = 600.0;
  static const _whenWidth = 150.0;
  static const _statusWidth = 240.0;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final muted = chartMuted(context);
    final small = muted.copyWith(fontSize: 13.5);
    Widget order(_Line r) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(r.order, style: const TextStyle(fontSize: 15)),
        if (r.detail.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(r.detail, style: small),
          ),
        if (r.twins.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text.rich(
              TextSpan(
                children: [
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Container(
                      margin: const EdgeInsetsDirectional.only(end: 4),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: scheme.onSurface,
                          width: 1.5,
                        ),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        l.ordTwice,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ),
                  TextSpan(
                    text: l.ordAlso(r.twins.map((t) => t.label).join('; ')),
                  ),
                ],
              ),
              style: small,
            ),
          ),
      ],
    );
    Widget status(_Line r) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: r.held ? scheme.secondaryContainer : null,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Padding(
            padding: r.held
                ? const EdgeInsets.symmetric(horizontal: 6, vertical: 1)
                : EdgeInsets.zero,
            child: Text(
              r.status,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ),
        if (r.why.isNotEmpty) Text(r.why, style: muted),
        if (r.by.isNotEmpty) Text(r.by, style: muted),
      ],
    );
    final whenStyle = small.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return LayoutBuilder(
      builder: (context, size) {
        if (size.maxWidth < _narrow) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, r) in rows.indexed)
                ColoredBox(
                  color: i.isOdd
                      ? scheme.surfaceContainerLow
                      : Colors.transparent,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        order(r),
                        const SizedBox(height: 4),
                        if (r.when.isNotEmpty) Text(r.when, style: whenStyle),
                        status(r),
                      ],
                    ),
                  ),
                ),
            ],
          );
        }
        Widget cell(Widget child) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: child,
        );
        Widget head(String t) =>
            cell(Text(t, style: muted.copyWith(fontWeight: FontWeight.w600)));
        return Table(
          columnWidths: const {
            0: FlexColumnWidth(),
            1: FixedColumnWidth(_whenWidth),
            2: FixedColumnWidth(_statusWidth),
          },
          children: [
            TableRow(
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: scheme.outlineVariant),
                ),
              ),
              children: [
                head(l.ordColOrder),
                head(l.ordColWhen),
                head(l.medColStatus),
              ],
            ),
            for (final (i, r) in rows.indexed)
              TableRow(
                decoration: BoxDecoration(
                  color: i.isOdd ? scheme.surfaceContainerLow : null,
                ),
                children: [
                  cell(order(r)),
                  cell(Text(r.when.isEmpty ? '—' : r.when, style: whenStyle)),
                  cell(status(r)),
                ],
              ),
          ],
        );
      },
    );
  }
}
