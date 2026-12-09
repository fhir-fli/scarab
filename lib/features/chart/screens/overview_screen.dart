import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/l10n_fhir.dart';

/// The first page of the chart: the active problems, then the vitals.
@RoutePage()
class OverviewScreen extends ConsumerWidget {
  const OverviewScreen({
    @PathParam.inherit('patientId') required this.patientId,
    super.key,
  });

  final String patientId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
      children: [
        _Card(
          title: l.problemsTitle,
          child: ref
              .watch(problemsProvider(patientId))
              .when(
                loading: _loading,
                error: (e, _) => Text(l.loadFailed('$e')),
                data: _Problems.new,
              ),
        ),
        _Card(
          title: l.vitalsTitle,
          child: ref
              .watch(vitalsProvider(patientId))
              .when(
                loading: _loading,
                error: (e, _) => Text(l.loadFailed('$e')),
                data: _Vitals.new,
              ),
        ),
      ],
    );
  }
}

Widget _loading() => const LinearProgressIndicator();

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
        child,
      ],
    ),
  );
}

/// The prototype's shading for group bands, table heads and every other
/// row.
Color _band(BuildContext context) =>
    Theme.of(context).colorScheme.surfaceContainerHigh;

class _Problems extends StatelessWidget {
  const _Problems(this.problems);

  final Problems problems;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(color: scheme.onSurfaceVariant, fontSize: 13);
    if (problems.acute.isEmpty && problems.chronic.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Text(l.noProblems),
      );
    }

    Widget group(String name, List<Condition> list) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          color: _band(context),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Text(
            name,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        for (final (i, c) in list.indexed)
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 16),
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: i == list.length - 1
                ? null
                : BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: scheme.outlineVariant),
                    ),
                  ),
            child: Row(
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      text: c.code?.display ?? '',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                      children: [
                        if (clinicalStatusCode(c) == 'remission')
                          TextSpan(
                            text: '  ${l.problemRemission}',
                            style: muted.copyWith(fontWeight: FontWeight.w400),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Text(_when(l, c), style: muted),
              ],
            ),
          ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (problems.acute.isNotEmpty) group(l.problemsAcute, problems.acute),
        if (problems.chronic.isNotEmpty)
          group(l.problemsChronic, problems.chronic),
        const SizedBox(height: 8),
      ],
    );
  }

  /// When a problem began. A date and time: its day and time ("today
  /// 08:35", or "Dec 6 07:30"), in this device's time zone. A day only: the
  /// day. Otherwise as recorded: a year, an age or words ("since 2018",
  /// "since age 30", "since about 2018").
  static String _when(AppLocalizations l, Condition c) {
    final at = c.onsetDateTime ?? c.onsetPeriod?.start;
    final time = at?.valueDateTime;
    final written = at?.valueString ?? '';
    if (time != null && written.length > 10) {
      final local = time.toLocal();
      final hm = DateFormat.Hm(l.formatLocale).format(local);
      if (DateUtils.isSameDay(local, DateTime.now())) {
        return l.problemToday(hm);
      }
      return '${DateFormat.MMMd(l.formatLocale).format(local)} $hm';
    }
    if (time != null && written.length == 10) {
      return DateFormat.yMMMd(l.formatLocale).format(time);
    }
    if (written.isNotEmpty) return l.problemSince(written);
    final age = c.onsetAge?.value?.valueString;
    if (age != null) return l.problemSinceAge(age);
    final words = c.onsetString?.valueString;
    return words == null ? '' : l.problemSince(words);
  }
}

/// The vitals table: a row per sign, a column per set, oldest to newest.
/// The names stay put while the values scroll, which open scrolled to the
/// newest set (the one that must show on a phone).
class _Vitals extends StatelessWidget {
  const _Vitals(this.table);

  final VitalsTable table;

  static const _row = 36.0;
  static const _head = 44.0;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final times = table.times;
    if (times.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Text(l.noVitals),
      );
    }
    final hm = DateFormat.Hm(l.formatLocale);
    final day = DateFormat.MMMd(l.formatLocale);
    final last = times.length - 1;
    final line = BorderSide(color: scheme.outlineVariant);

    // The date shows where the day changes: the times alone would read as
    // one day.
    String head(int i) {
      final t = times[i].toLocal();
      final newDay = i == 0 || !DateUtils.isSameDay(t, times[i - 1].toLocal());
      return newDay ? '${day.format(t)}\n${hm.format(t)}' : hm.format(t);
    }

    Widget cell(
      String text, {
      required int row,
      bool label = false,
      bool now = false,
    }) => Container(
      height: row < 0 ? _head : _row,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      alignment: label
          ? AlignmentDirectional.centerStart
          : AlignmentDirectional.centerEnd,
      decoration: BoxDecoration(
        color: row < 0 || row.isOdd ? _band(context) : null,
        border: Border(bottom: line),
      ),
      child: Text(
        text,
        textAlign: TextAlign.end,
        style: TextStyle(
          fontSize: row < 0 ? 12.5 : 14,
          fontWeight: label || now ? FontWeight.w700 : null,
          color: now ? scheme.onSurface : scheme.onSurfaceVariant,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(border: BorderDirectional(end: line)),
          child: IntrinsicWidth(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                cell('', row: -1, label: true),
                for (final v in Vital.values)
                  cell(_label(l, v), row: v.index, label: true),
              ],
            ),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            reverse: true,
            child: Row(
              children: [
                for (var i = 0; i <= last; i++)
                  IntrinsicWidth(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        cell(head(i), row: -1, now: i == last),
                        for (final v in Vital.values)
                          cell(
                            _value(l, table.cells[(v, times[i])]),
                            row: v.index,
                            now: i == last,
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  static String _label(AppLocalizations l, Vital v) => switch (v) {
    Vital.bp => l.vitalBp,
    Vital.hr => l.vitalHr,
    Vital.rr => l.vitalRr,
    Vital.spo2 => l.vitalSpo2,
    Vital.temp => l.vitalTemp,
    Vital.pain => l.vitalPain,
  };

  /// A cell as the prototype writes it: blood pressure as systolic over
  /// diastolic; oxygen saturation with RA when room air was breathed (21%,
  /// or no oxygen flow) and O₂ when more; a temperature in °F marked so.
  static String _value(AppLocalizations l, Observation? o) {
    if (o == null) return '';
    String n(Quantity? q) => q?.value?.valueString ?? '';
    Quantity? part(String code) => (o.component ?? [])
        .where((c) => _has(c.code, code))
        .firstOrNull
        ?.valueQuantity;
    final q = o.valueQuantity;
    switch (vitalOf(o)) {
      case Vital.bp:
        return '${n(part('8480-6'))}/${n(part('8462-4'))}';
      case Vital.spo2:
        final fio2 = part('3150-0')?.value?.valueNum;
        final flow = part('3151-8');
        final air = (fio2 != null && fio2 <= 21) || flow?.value?.valueNum == 0;
        final oxygen =
            (fio2 != null && fio2 > 21) ||
            (flow != null && flow.value?.valueNum != 0);
        return [
          n(q),
          if (air) l.spo2Air else if (oxygen) l.spo2Oxygen,
        ].join(' ');
      case Vital.temp:
        return q?.code?.valueString == '[degF]' ? '${n(q)} °F' : n(q);
      case _:
        return n(q);
    }
  }

  static bool _has(CodeableConcept cc, String code) =>
      (cc.coding ?? []).any((c) => c.code?.valueString == code);
}
