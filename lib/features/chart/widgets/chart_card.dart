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
                // May wrap: at 200% text on a small phone the date alone
                // is wider than half the row.
                Flexible(
                  child: Text(
                    problemWhen(l, c),
                    style: muted,
                    textAlign: TextAlign.end,
                  ),
                ),
              ],
            ),
        ]),
      ],
    );
  }
}

/// When a problem began. One that is over (Past): its year only
/// (visit-v35), or an age or words as recorded. Otherwise as precise as it
/// was written ([writtenTime]: "Dec 6, 2026 07:30", "Dec 6, 2026"); a year,
/// a month, a year, an age or words: "since Mar 2018", "since 2018",
/// "since age 30", "since about 2018".
String problemWhen(AppLocalizations l, Condition c) {
  final over = !isActiveCondition(c) && clinicalStatusCode(c) != 'remission';
  final at = c.onsetDateTime ?? c.onsetPeriod?.start;
  final time = at?.valueDateTime;
  final written = at?.valueString ?? '';
  if (over && time != null) {
    final local = written.length > 10 ? time.toLocal() : time;
    return DateFormat.y(l.formatLocale).format(local);
  }
  if (time != null && written.length >= 10) return writtenTime(l, at);
  if (time != null) return l.problemSince(writtenTime(l, at));
  if (written.isNotEmpty) return over ? written : l.problemSince(written);
  final age = c.onsetAge;
  if (age != null) {
    final years = ageYears(age);
    if (years == null) {
      final text = ageText(l, age);
      return over ? text : l.problemSince(text);
    }
    return over ? l.atAge(years) : l.problemSinceAge(years);
  }
  final words = c.onsetString?.valueString;
  if (words == null) return '';
  return over ? words : l.problemSince(words);
}

/// A time as precise as it was written: day and time, in this device's
/// time zone; a day; a month; a year. No time is made up for a date.
String writtenTime(AppLocalizations l, FhirDateTimeBase? t) {
  final time = t?.valueDateTime;
  final written = t?.valueString ?? '';
  if (time == null) return '';
  final f = l.formatLocale;
  return switch (written.length) {
    > 10 => dayAndTime(l, time),
    10 => clinicalDay(l).format(time),
    7 => DateFormat.yMMM(f).format(time),
    _ => DateFormat.y(f).format(time),
  };
}

/// The number of an Age in years (UCUM `a`), or null in other units; with
/// its comparator ("<1"), which changes what the number means
/// (Quantity.comparator is a modifier element: hl7.fhir.r4b.core 4.3.0,
/// StructureDefinition-Age.json, read 2026-12-30).
String? ageYears(Age a) =>
    a.value != null &&
        (a.code?.valueString == 'a' ||
            a.code == null && a.unit?.valueString == 'yr')
    ? _compared(a, a.value!.valueString!)
    : null;

/// [number] with the comparator of [a] before it. Kept left to right
/// inside right-to-left text (Unicode isolates U+2066 and U+2069), where
/// "<1" would otherwise be drawn mirrored, as "1>".
String _compared(Quantity a, String number) =>
    switch (a.comparator?.valueString) {
      null || '' => number,
      final c => '\u2066$c$number\u2069',
    };

/// An Age as words: years as the language writes an age ("64", "64 ans");
/// any other unit with its unit ("6 mo").
String ageText(AppLocalizations l, Age a) {
  final years = ageYears(a);
  if (years != null) return l.ageYears(years);
  return [
    if (a.value?.valueString case final v?) _compared(a, v),
    a.unit?.valueString ?? a.code?.valueString,
  ].nonNulls.join(' ');
}

/// An age range: "at age 30–40" in years, else each end with its unit
/// ("6 mo–2 yr").
String ageRangeText(AppLocalizations l, Range r) {
  Age? age(Quantity? q) => q == null
      ? null
      : Age(
          value: q.value,
          unit: q.unit,
          system: q.system,
          code: q.code,
        );
  final low = age(r.low);
  final high = age(r.high);
  final years = [
    if (low != null) ageYears(low),
    if (high != null) ageYears(high),
  ];
  // One end only: "at age 30 or older", "at age 40 or younger".
  if (low == null || high == null) {
    final end = low ?? high;
    if (end == null) return '';
    if (end.value == null) return '';
    // In years the words name the unit; in any other, the age carries it.
    return switch (ageYears(end)) {
      final y? => low != null ? l.procAgeFrom(y) : l.procAgeTo(y),
      null =>
        low != null
            ? l.ageOrOlder(ageText(l, end))
            : l.ageOrYounger(ageText(l, end)),
    };
  }
  if (years.every((y) => y != null)) return l.atAge(years.join('–'));
  // Ends in different units: each with its unit as recorded, as a bare
  // number beside "6 mo" would be read in months.
  String withUnit(Age a) => [
    if (a.value?.valueString case final v?) _compared(a, v),
    a.unit?.valueString ?? a.code?.valueString,
  ].nonNulls.join(' ');
  return '${withUnit(low)}–${withUnit(high)}';
}

/// A day as the chart shows it: always with its four-digit year, this
/// year's too. NHS CUI Date Display 5.0.0.0, D+Ta-0004 (Mandatory),
/// verbatim, docs/guidance/patient-identification-and-information-entry-
/// and-display/datedisplay.md in github.com/pacharanero/nhs-cui, read
/// 2026-12-10: "Display the year value numerically using four digits".
/// A day without its year can be read as another year's. Only that rule
/// is taken: its DD-MMM-YYYY pattern is English (section 1.2.2 leaves
/// other languages out), and this chart speaks seven, so each language's
/// own medium date is used, the month always in words.
SharedDateFormat clinicalDay(AppLocalizations l) =>
    dateFormatFor(DateFormat.YEAR_ABBR_MONTH_DAY, l.formatLocale);

/// The date format for [skeleton] in [locale], made once and kept: making
/// one reads its pattern each time, and the Patients table made one for
/// every patient's date of birth. Opening the table with 20,000 held the
/// screen 355 ms making them; 194 ms kept (laptop, profile build,
/// 2026-12-25).
SharedDateFormat dateFormatFor(String skeleton, String locale) =>
    _dateFormats[(skeleton, locale)] ??= SharedDateFormat._(
      DateFormat(skeleton, locale),
    );

final _dateFormats = <(String, String), SharedDateFormat>{};

/// A [DateFormat] every caller shares ([dateFormatFor]), offering only
/// [format]: a [DateFormat] can be changed (`add_Hm`, `addPattern`,
/// `useNativeDigits`), and one caller changing the shared one would
/// change every date shown after in that language. Formatting keeps no
/// state between calls.
extension type const SharedDateFormat._(DateFormat _format) {
  /// [time] as this format writes it.
  String format(DateTime time) => _format.format(time);
}

/// The day of a time as precise as it was written: a time's day, in this
/// device's time zone; a day; a month; a year. A month or a year never
/// gains a day.
String writtenDay(AppLocalizations l, FhirDateTimeBase? t) {
  final time = t?.valueDateTime;
  final written = t?.valueString ?? '';
  if (time == null) return '';
  return written.length > 10
      ? clinicalDay(l).format(time.toLocal())
      : writtenTime(l, t);
}

/// A moment as the chart shows it: its day ([clinicalDay]) and 24-hour
/// time, in this device's time zone.
String dayAndTime(AppLocalizations l, DateTime t) {
  final local = t.toLocal();
  return '${clinicalDay(l).format(local)} '
      '${DateFormat.Hm(l.formatLocale).format(local)}';
}
