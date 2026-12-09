import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/features/chart/widgets/chart_card.dart';
import 'package:scarab/l10n/l10n.dart';

/// The Medicines page (the-tinkering visit-v38): one table, a row per
/// medicine. The medicine on two lines (name; DOSE – route – how often;
/// what it is for), its status here and where it came from, when it was
/// started here and when it was last given. Current by default; stopped
/// medicines are under Past.
@RoutePage()
class MedicinesScreen extends ConsumerStatefulWidget {
  const MedicinesScreen({
    @PathParam.inherit('patientId') required this.patientId,
    super.key,
  });

  final String patientId;

  @override
  ConsumerState<MedicinesScreen> createState() => _MedicinesScreenState();
}

class _MedicinesScreenState extends ConsumerState<MedicinesScreen> {
  var _past = false;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: Text(
            l.menuMeds,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(value: false, label: Text(l.medCurrent)),
                      ButtonSegment(value: true, label: Text(l.medPast)),
                    ],
                    selected: {_past},
                    onSelectionChanged: (s) => setState(() => _past = s.first),
                  ),
                ),
              ),
              ref
                  .watch(medicinesProvider(widget.patientId))
                  .when(
                    loading: LinearProgressIndicator.new,
                    error: (e, _) => Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(l.loadFailed('$e')),
                    ),
                    data: (m) {
                      final rows = _past ? m.past : m.current;
                      if (rows.isEmpty) {
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                          child: Text(
                            _past ? l.medNoPast : l.medNoCurrent,
                            style: chartMuted(context),
                          ),
                        );
                      }
                      return _Table(rows);
                    },
                  ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A table on a wide page; on a phone each row stacks: the medicine, the
/// status with its source, then started and last given side by side.
class _Table extends StatelessWidget {
  const _Table(this.rows);

  final List<MedicineRow> rows;

  /// Below this page width the table's columns no longer fit (the
  /// prototype's phone breakpoint).
  static const _narrow = 600.0;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final muted = chartMuted(context);
    final line = BorderSide(color: scheme.outlineVariant);
    Color? shade(int i) => i.isOdd ? scheme.surfaceContainerLow : null;
    return LayoutBuilder(
      builder: (context, size) {
        if (size.maxWidth < _narrow) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, m) in rows.indexed)
                Container(
                  decoration: BoxDecoration(
                    color: shade(i),
                    border: Border(top: line),
                  ),
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _Medicine(m),
                      const SizedBox(height: 4),
                      _Status(m, inline: true),
                      if (_started(l, m) != null || m.lastGiven != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          // Started at the start, last given at the end;
                          // on two lines when they do not fit on one.
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            spacing: 12,
                            children: [
                              Text(
                                _started(l, m) == null
                                    ? ''
                                    : l.medSince(_started(l, m)!),
                                style: muted,
                              ),
                              if (m.lastGiven case final t?)
                                Text(
                                  l.medLastGivenAt(_when(l, t)),
                                  style: muted,
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          );
        }
        Widget head(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
          child: Text(
            text,
            style: muted.copyWith(fontWeight: FontWeight.w600),
          ),
        );
        Widget cell(Widget child) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
          child: child,
        );
        return Table(
          columnWidths: const {
            0: FlexColumnWidth(),
            1: IntrinsicColumnWidth(),
            2: IntrinsicColumnWidth(),
            3: IntrinsicColumnWidth(),
          },
          border: TableBorder(horizontalInside: line, top: line),
          children: [
            TableRow(
              children: [
                head(l.medColMedicine),
                head(l.medColStatus),
                head(l.medColStarted),
                head(l.medColLastGiven),
              ],
            ),
            for (final (i, m) in rows.indexed)
              TableRow(
                decoration: BoxDecoration(color: shade(i)),
                children: [
                  cell(_Medicine(m)),
                  cell(_Status(m)),
                  cell(Text(_started(l, m) ?? '—', style: muted)),
                  cell(
                    Text(
                      m.lastGiven == null ? '—' : _when(l, m.lastGiven!),
                      style: muted,
                    ),
                  ),
                ],
              ),
          ],
        );
      },
    );
  }

  /// The day of the first dose here (the order's timing bounds), or none
  /// for a medicine not started here.
  static String? _started(AppLocalizations l, MedicineRow m) {
    if (m.order?.status.valueString == 'on-hold') return null;
    final first = (m.order?.dosageInstruction ?? [])
        .map((d) => d.timing?.repeat?.boundsPeriod?.start?.valueDateTime)
        .nonNulls
        .firstOrNull;
    return first == null
        ? null
        : DateFormat.MMMd(l.formatLocale).format(first.toLocal());
  }

  static String _when(AppLocalizations l, DateTime t) {
    final local = t.toLocal();
    return '${DateFormat.MMMd(l.formatLocale).format(local)} '
        '${DateFormat.Hm(l.formatLocale).format(local)}';
  }
}

/// The medicine cell: the name in bold; then each dosage on its own line,
/// in its sequence: DOSE, the dose in bold, the route, how often and any
/// rate, in full words; then what it is for.
class _Medicine extends StatelessWidget {
  const _Medicine(this.m);

  final MedicineRow m;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = chartMuted(context);
    final dosages =
        [
          ...?(m.order?.dosageInstruction?.isNotEmpty ?? false
              ? m.order!.dosageInstruction
              : m.home?.dosage),
        ]..sort(
          (a, b) => (a.sequence?.valueString ?? '')
              .padLeft(9, '0')
              .compareTo((b.sequence?.valueString ?? '').padLeft(9, '0')),
        );
    final reasons = [
      for (final c
          in m.order?.reasonCode ?? m.home?.reasonCode ?? <CodeableConcept>[])
        if (c.display.isNotEmpty) c.display,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          medicineName(m),
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
        ),
        for (final d in dosages)
          if (_line(l, muted, d) case final line?)
            Padding(padding: const EdgeInsets.only(top: 2), child: line),
        if (reasons.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(l.medFor(reasons.join(', ')), style: muted),
          ),
      ],
    );
  }

  /// One dosage. No amount and words written: the words ("two puffs when
  /// wheezy").
  static Widget? _line(AppLocalizations l, TextStyle muted, Dosage d) {
    final amount = d.doseAndRate?.firstOrNull;
    final dose = switch (amount?.doseX) {
      final Quantity q => _quantity(q),
      final Range r => _rangeOf(r),
      _ => null,
    };
    final rate = switch (amount?.rateX) {
      final Quantity q => _quantity(q),
      final Range r => _rangeOf(r),
      final Ratio r => '${_quantity(r.numerator)}/${_quantity(r.denominator)}',
      _ => null,
    };
    final route = d.route?.display;
    final rest = [
      if (route != null && route.isNotEmpty) route,
      ?_often(l, d),
      if (rate != null && rate.isNotEmpty) l.medRate(rate),
    ];
    if (dose == null && d.text?.valueString != null) {
      return Text(d.text!.valueString!);
    }
    if (dose == null && rest.isEmpty) return null;
    return Text.rich(
      TextSpan(
        children: [
          if (dose != null) ...[
            TextSpan(
              text: '${l.medDose} ',
              style: muted.copyWith(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.5,
              ),
            ),
            TextSpan(
              text: dose,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
          for (final (i, part) in rest.indexed)
            TextSpan(text: dose == null && i == 0 ? part : ' – $part'),
        ],
      ),
    );
  }

  static String _quantity(Quantity? q) => [
    q?.value?.valueString,
    q?.unit?.valueString ?? q?.code?.valueString,
  ].nonNulls.join(' ');

  static String _rangeOf(Range r) {
    final unit = r.low?.unit ?? r.high?.unit ?? r.low?.code ?? r.high?.code;
    return [
      '${r.low?.value?.valueString ?? ''}–${r.high?.value?.valueString ?? ''}',
      ?unit?.valueString,
    ].join(' ');
  }

  /// How often, in words: the timing's own words (its code's text), else
  /// its repeat rule, else its code ("every 8 hours", "3 times a day");
  /// with "when required" for a medicine given as needed (Dosage.asNeeded,
  /// either form).
  static String? _often(AppLocalizations l, Dosage d) {
    final asNeeded =
        (d.asNeededBoolean?.valueBoolean ?? false) ||
        d.asNeededCodeableConcept != null;
    final code = d.timing?.code;
    final words =
        code?.text?.valueString ??
        _repeat(l, d.timing?.repeat) ??
        (code == null || code.display.isEmpty ? null : code.display);
    if (words == null || words.isEmpty) {
      return asNeeded ? l.medWhenRequired : null;
    }
    return asNeeded ? l.medAsNeeded(words) : words;
  }

  /// A Timing.repeat as words, for the forms orders take: once every
  /// period, or several times a period of one.
  static String? _repeat(AppLocalizations l, TimingRepeat? r) {
    final times = int.tryParse(r?.frequency?.valueString ?? '1') ?? 1;
    final period = r?.period?.valueNum;
    final unit = r?.periodUnit?.valueString;
    if (period == null || unit == null) return null;
    final n = period.toInt();
    if (n != period) return null;
    if (times == 1) return l.medEvery(n, unit);
    return n == 1 ? l.medTimesPer(times, unit) : null;
  }
}

/// The status cell: the status here in bold (held drawn out with a tint),
/// why and what next, and where the medicine came from.
class _Status extends StatelessWidget {
  const _Status(this.m, {this.inline = false});

  final MedicineRow m;

  /// On a phone the source follows the status on the same line.
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final muted = chartMuted(context).copyWith(fontSize: 12.5);
    final order = m.order;
    final status = order?.status.valueString;
    final held = status == 'on-hold';
    final label = order == null
        ? l.medNotReviewed
        : l.medStatus((status ?? '').replaceAll('-', ''));
    final why = [
      order?.statusReason?.display,
      for (final n in order?.note ?? <Annotation>[]) n.text.valueString,
    ].nonNulls.where((t) => t.isNotEmpty).join('; ');
    final source = !m.fromHome
        ? l.medStartedHere
        : status == 'active'
        ? l.medFromHomeContinued
        : l.medFromHome;
    final badge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: held
          ? BoxDecoration(
              color: scheme.secondaryContainer,
              borderRadius: BorderRadius.circular(4),
            )
          : null,
      child: Text(
        label,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          color: held ? scheme.onSecondaryContainer : null,
        ),
      ),
    );
    if (inline) {
      return Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          badge,
          if (why.isNotEmpty) Text(' · $why', style: muted),
          Text(' · $source', style: muted),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        badge,
        if (why.isNotEmpty)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 200),
            child: Text(why, style: muted),
          ),
        Text(source, style: muted),
      ],
    );
  }
}
