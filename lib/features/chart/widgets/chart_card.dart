import 'package:fhir_r4/fhir_r4.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/l10n_fhir.dart';

/// A titled card of a chart page.
class ChartCard extends StatelessWidget {
  const ChartCard({required this.title, required this.child, super.key});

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
Color chartBand(BuildContext context) =>
    Theme.of(context).colorScheme.surfaceContainerHigh;

/// A shaded group heading: Acute, Chronic, Past.
class GroupBand extends StatelessWidget {
  const GroupBand(this.name, {super.key});

  final String name;

  @override
  Widget build(BuildContext context) => Container(
    color: chartBand(context),
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    child: Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
  );
}

/// Rows of a card, ruled between: a label or name first, a value, and a
/// muted note at the end.
class ChartRows extends StatelessWidget {
  const ChartRows(this.rows, {super.key});

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final line = Theme.of(context).colorScheme.outlineVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, row) in rows.indexed)
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 16),
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: i == rows.length - 1
                ? null
                : BoxDecoration(
                    border: Border(bottom: BorderSide(color: line)),
                  ),
            child: row,
          ),
      ],
    );
  }
}

/// The muted style of dates and "Not asked".
TextStyle chartMuted(BuildContext context) => TextStyle(
  color: Theme.of(context).colorScheme.onSurfaceVariant,
  fontSize: 13,
);

/// One group of problems: the band, then a row per problem with its name,
/// "in remission" where so, and when it began.
class ProblemGroup extends StatelessWidget {
  const ProblemGroup(this.name, this.problems, {super.key});

  final String name;
  final List<Condition> problems;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = chartMuted(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GroupBand(name),
        ChartRows([
          for (final c in problems)
            Row(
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
                Text(problemWhen(l, c), style: muted),
              ],
            ),
        ]),
      ],
    );
  }
}

/// When a problem began. A date and time: its day and time ("today
/// 08:35", or "Dec 6 07:30"), in this device's time zone. A day only: the
/// day. A year alone: the year, as a past problem shows it ("2019");
/// "since 2019" for one that goes on. Otherwise as recorded: an age or
/// words ("since age 30", "since about 2018").
String problemWhen(AppLocalizations l, Condition c) {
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
  final over = !isActiveCondition(c) && clinicalStatusCode(c) != 'remission';
  if (written.isNotEmpty) return over ? written : l.problemSince(written);
  final age = c.onsetAge?.value?.valueString;
  if (age != null) return over ? l.atAge(age) : l.problemSinceAge(age);
  final words = c.onsetString?.valueString;
  if (words == null) return '';
  return over ? words : l.problemSince(words);
}
