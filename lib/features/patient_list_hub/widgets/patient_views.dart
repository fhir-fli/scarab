import 'dart:math' as math;

import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/patient_facts.dart';
import 'package:scarab/features/chart/widgets/chart_card.dart';
import 'package:scarab/features/patient_list_hub/widgets/cell_measurer.dart';
import 'package:scarab/l10n/l10n.dart';

/// Window widths of the Patients screen (the-tinkering patients-v15,
/// accepted 2026-12-13). From [tableWidth] a table, as Material 3's
/// medium window class starts (600 dp); below it, a phone's list. From
/// [roomyWidth], one column for each fact the search matches; narrower,
/// sex goes under the birth date and the phone under where they live.
const tableWidth = 600.0;
const roomyWidth = 1100.0;

/// Flutter's DataTable measures (material/data_table.dart): the heading
/// row, the least data row (kMinInteractiveDimension), the margin at
/// each end and the space between columns. patients-v14 took these as
/// they are; rows of two lines grow to fit.
const headingHeight = 56.0;
const rowMinHeight = 48.0;
const tableMargin = 24.0;
const columnSpacing = 56.0;

/// Between the two lines of a cell: a line break, not words.
const lineBreak = '\n';

/// The least space between columns when the table is squeezed.
const _tightSpacing = 16.0;

/// The least width the name column is squeezed to; below it, no table.
const _leastName = 120.0;

/// A patient's age in words: "42 years", "21 months", "about 30 years",
/// "about 4 months".
String ageWords(AppLocalizations l, AgeShown a) {
  final w = l.ptAge(a.count, a.unit.name);
  return a.estimated ? l.ptAbout(w) : w;
}

/// The date of birth as precise as it was written, with its four-digit
/// year ([clinicalDay]); null when there is none, or when it is a guess
/// from an estimated age, which is shown as "about" and an age instead.
String? birthDateWords(AppLocalizations l, PatientFacts p) {
  if (p.birthDateEstimated) return null;
  final b = p.birthDate;
  final time = p.birthTime;
  if (time == null) return null;
  final f = l.formatLocale;
  return switch (b!.valueString!.length) {
    10 => clinicalDay(l).format(time),
    7 => dateFormatFor(DateFormat.YEAR_ABBR_MONTH, f).format(time),
    _ => dateFormatFor(DateFormat.YEAR, f).format(time),
  };
}

/// Born, in one line: "Mar 12, 1984 (42 years)"; with no date of birth,
/// the estimated age, "about 30 years", which says by itself that the
/// date is not known.
String bornLine(AppLocalizations l, PatientFacts p, DateTime today) {
  final date = birthDateWords(l, p);
  final age = p.ageOn(today);
  if (date != null) {
    return age == null ? date : l.ptBorn(date, ageWords(l, age));
  }
  return age == null ? l.ptAgeUnknown : ageWords(l, age);
}

String sexWords(AppLocalizations l, PatientFacts p, {bool short = false}) {
  final s = p.sex;
  if (s == null) return short ? l.ptSexNone : l.ptNotKnown;
  return l.gender(s);
}

String shownName(AppLocalizations l, PatientFacts p) => p.name ?? l.unknownName;

/// The patient's photo. No patient has one yet (scarab stores none), so,
/// as the chart banner does, their initials on a coloured square.
class PatientPhoto extends StatelessWidget {
  const PatientPhoto(this.patient, {this.size = 40, super.key});

  final PatientFacts patient;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final initials = (patient.name ?? '')
        .split(RegExp(r'[\s-]+'))
        .where((w) => w.isNotEmpty)
        .map((w) => w[0].toUpperCase())
        .take(2)
        .join();
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: scheme.primaryContainer,
          borderRadius: BorderRadius.circular(size >= 96 ? 16 : 8),
        ),
        child: Text(
          initials.isEmpty ? '?' : initials,
          style: (size >= 96 ? text.displaySmall : text.titleMedium)?.copyWith(
            color: scheme.onPrimaryContainer,
          ),
        ),
      ),
    );
  }
}

/// How the patients are drawn, which decides what an opened row adds:
/// what its row already shows is not said again.
enum RowLayout {
  /// The phone's rows: no phone, no also known as.
  rows,

  /// The table under 1,100: no caregiver.
  table,

  /// One column per fact.
  roomyTable,
}

/// How a row of patients behaves: what a tap does, and what sits at its
/// end.
class RowActions {
  const RowActions({this.onTap, this.trailing, this.expands = true});

  /// Null: the rows are shown only (the same-person check).
  final void Function(PatientFacts)? onTap;

  /// A button at the end of each row (remove from this list).
  final Widget Function(PatientFacts)? trailing;

  /// A tap opens the row in place (shows [opened] under it).
  final bool expands;
}

/// Patients as a phone's list (patients-v15 under 600 dp): photo, name,
/// then born and sex, then number, where they live and caregiver, the
/// lines wrapping rather than cutting a fact off; a line between rows.
///
/// A sliver, for a [CustomScrollView]: only the rows on screen, and a
/// screen's worth either side, are built and laid out (SliverList), so
/// opening, scrolling and searching cost the same for 20 patients as for
/// 20,000 (integration_test/patient_list_scale_test.dart).
class PatientTiles extends StatelessWidget {
  const PatientTiles({
    required this.hits,
    required this.similar,
    required this.today,
    required this.actions,
    this.openId,
    this.opened,
    this.rowsKey,
    super.key,
  });

  final List<SearchHit> hits;
  final Map<String, List<String>> similar;
  final DateTime today;
  final RowActions actions;
  final String? openId;
  final Widget Function(PatientFacts, RowLayout)? opened;

  /// Given to the sliver of rows, so a caller can find which rows are
  /// built and where.
  final Key? rowsKey;

  @override
  Widget build(BuildContext context) {
    return SliverList.builder(
      key: rowsKey,
      itemCount: hits.length,
      itemBuilder: (context, i) {
        final p = hits[i].patient;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (i > 0) const Divider(height: 1),
            PatientTile(
              p,
              similar: similar.containsKey(p.id),
              today: today,
              actions: actions,
              open: actions.expands && p.id == openId,
            ),
            if (actions.expands && p.id == openId && opened != null)
              opened!(p, RowLayout.rows),
          ],
        );
      },
    );
  }
}

/// One patient as a row of the phone's list ([PatientTiles]); alone, the
/// patient a new registration may be (the same-person check).
class PatientTile extends StatelessWidget {
  const PatientTile(
    this.patient, {
    required this.today,
    required this.actions,
    this.similar = false,
    this.open = false,
    super.key,
  });

  final PatientFacts patient;
  final DateTime today;
  final RowActions actions;

  /// Another patient listed has a similar name.
  final bool similar;

  /// Opened in place: drawn as selected.
  final bool open;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final p = patient;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final dim = text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    final line1 = '${bornLine(l, p, today)} · ${sexWords(l, p, short: true)}';
    final line2 = [
      p.lives,
      for (final c in p.caregivers) l.ptCaregiverIs(c),
    ].nonNulls;
    return Semantics(
      button: true,
      expanded: actions.expands ? open : null,
      child: Material(
        color: open ? scheme.secondaryContainer : Colors.transparent,
        child: InkWell(
          onTap: actions.onTap == null ? null : () => actions.onTap!(p),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 8, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PatientPhoto(p, size: 56),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: shownName(l, p)),
                            if (p.temporary)
                              TextSpan(text: ' ${l.ptTemporary}', style: dim),
                          ],
                        ),
                        style: text.bodyLarge,
                      ),
                      Text(line1, style: dim),
                      Text.rich(
                        TextSpan(
                          children: [
                            if (p.number != null)
                              TextSpan(text: p.number, style: numberStyle(dim)),
                            for (final x in line2) TextSpan(text: ' · $x'),
                          ],
                        ),
                        style: dim,
                      ),
                    ],
                  ),
                ),
                if (similar)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 8),
                    child: Text(l.ptSimilar, style: text.labelSmall),
                  ),
                if (actions.trailing case final t?) t(p),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A record number in a fixed-width face, so 0 and O, 1 and I differ.
TextStyle? numberStyle(TextStyle? s) => s?.copyWith(
  fontFamily: 'monospace',
  fontFeatures: const [FontFeature.tabularFigures()],
);

/// One column of [PatientTable]: its heading and each patient's cell, as
/// one or two lines of text.
class _Column {
  const _Column(this.id, this.heading, this.cell, {this.name = false});

  /// Names the column's cells among the widths kept for a patient
  /// ([CellMeasurer]): one id for each different way a cell is drawn.
  final String id;
  final String heading;
  final List<InlineSpan> Function(PatientFacts) cell;

  /// The name column: it takes the width left, and may wrap.
  final bool name;
}

/// Patients as a table (patients-v15 from 600 dp), drawn with Flutter's
/// DataTable measures. Not a DataTable: an opened patient spans the whole
/// width under their row, and DataTable cells cannot span columns. Each
/// column is as wide as its widest cell, as DataTable makes it
/// (IntrinsicColumnWidth), found without laying out every cell
/// ([CellMeasurer]); the name column gets what is left.
///
/// A sliver, as [PatientTiles] is: the heading, then only the rows on
/// screen built.
class PatientTable extends StatelessWidget {
  const PatientTable({
    required this.hits,
    required this.similar,
    required this.today,
    required this.actions,
    this.openId,
    this.opened,
    this.rowsKey,
    super.key,
  });

  final List<SearchHit> hits;
  final Map<String, List<String>> similar;
  final DateTime today;
  final RowActions actions;
  final String? openId;
  final Widget Function(PatientFacts, RowLayout)? opened;

  /// Given to the sliver of rows, so a caller can find which rows are
  /// built and where.
  final Key? rowsKey;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final body = theme.textTheme.bodyMedium;
    final dim = body?.copyWith(color: scheme.onSurfaceVariant);
    final small = theme.textTheme.labelSmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final heading = theme.textTheme.titleSmall;
    // Made once: each cell given its own copy of a style costs the
    // measurer a lookup by value ([CellMeasurer]).
    final number = numberStyle(body);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    // With the phone's bold text on, Text draws its own style bold (each
    // cell's root, and each heading); measure them as drawn.
    const bold = TextStyle(fontWeight: FontWeight.bold);
    final boldText = MediaQuery.boldTextOf(context);
    final measurer = CellMeasurer.of(
      body: boldText ? body?.merge(bold) : body,
      scaler: scaler,
      direction: direction,
      // What else a cell's words or look depend on. Ages change with the
      // day, not the moment: today comes from the clock at each redraw.
      depends: (l.localeName, theme, DateUtils.dateOnly(today)),
    );
    return SliverLayoutBuilder(
      builder: (context, box) {
        final width = box.crossAxisExtent;
        final roomy = width >= roomyWidth;
        TextSpan line(String t, [TextStyle? s]) => TextSpan(text: t, style: s);
        const br = TextSpan(text: lineBreak);
        final columns = <_Column>[
          _Column(
            'name',
            l.ptColName,
            (p) => [
              line(shownName(l, p), theme.textTheme.bodyLarge),
              if (p.temporary) line(' ${l.ptTemporary}', dim),
              if (p.aka.isNotEmpty || similar.containsKey(p.id)) ...[
                br,
                line(
                  [
                    if (p.aka.isNotEmpty) l.ptAka(p.aka.join(', ')),
                    if (similar.containsKey(p.id)) l.ptSimilar,
                  ].join(' · '),
                  small,
                ),
              ],
            ],
            name: true,
          ),
          if (roomy) ...[
            _Column(
              'born-inline',
              l.ptColBorn,
              (p) => _born(l, p, dim, inline: true),
            ),
            _Column('sex', l.ptColSex, (p) => [line(sexWords(l, p))]),
            _Column(
              'lives',
              l.ptColLives,
              (p) => [line(p.lives ?? l.ptNotRecorded)],
            ),
            _Column('phone', l.ptColPhone, (p) => [_phone(l, p, dim)]),
          ] else ...[
            _Column(
              'born-sex',
              l.ptColBorn,
              (p) => [
                ..._born(l, p, dim, inline: false),
                br,
                line(
                  [
                    sexWords(l, p),
                    if (birthDateWords(l, p) != null)
                      if (p.ageOn(today) case final a?) ageWords(l, a),
                  ].join(' · '),
                  dim,
                ),
              ],
            ),
            _Column(
              'lives-phone',
              l.ptColLives,
              (p) => [line(p.lives ?? l.ptNotRecorded), br, _phone(l, p, dim)],
            ),
          ],
          _Column(
            'number',
            l.ptColNumber,
            (p) => [if (p.number != null) line(p.number!, number)],
          ),
          if (roomy)
            _Column(
              'caregiver',
              l.ptColCaregiver,
              (p) => [line(p.caregivers.join(', '))],
            ),
        ];

        const photoW = 40.0;
        final trailingW = actions.trailing == null ? 0.0 : 48.0;
        final widths = [
          for (final c in columns)
            math
                .max(
                  measurer.kept(
                    TextSpan(
                      text: c.heading,
                      style: boldText ? heading?.merge(bold) : heading,
                    ),
                  ),
                  measurer.widest(
                    hits,
                    similar,
                    c.id,
                    // The name cell is drawn two ways: with "similar name"
                    // under it or without.
                    (p) => c.name && similar.containsKey(p.id)
                        ? '${c.id}+similar'
                        : c.id,
                    (p) => TextSpan(children: c.cell(p)),
                  ),
                )
                .ceilToDouble(),
        ];
        // Space between columns shrinks first, to [_tightSpacing]; then
        // the name column, which wraps, down to [_leastName]. Narrower
        // still, the patients are drawn as the phone's rows. Nothing is
        // cut off, and the table is never wider than the window.
        final nameAt = columns.indexWhere((c) => c.name);
        final gaps = columns.length + (trailingW > 0 ? 1 : 0);
        final room = width - tableMargin * 2 - photoW - trailingW;
        final natural = widths.fold<double>(0, (a, b) => a + b);
        final spacing = ((room - natural) / gaps).clamp(
          _tightSpacing,
          columnSpacing,
        );
        final left = room - spacing * gaps;
        if (natural > left) {
          final others = natural - widths[nameAt];
          if (left - others < _leastName) {
            // Too narrow for a table whose cells keep their lines (a
            // number broken over two lines is misread): the phone's rows,
            // which wrap whole facts.
            return PatientTiles(
              hits: hits,
              similar: similar,
              today: today,
              actions: actions,
              openId: openId,
              opened: opened,
              rowsKey: rowsKey,
            );
          }
          widths[nameAt] = left - others;
        }

        Widget cells(List<Widget> children) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: tableMargin),
          child: Row(children: children),
        );
        List<Widget> spaced(List<Widget> items) => [
          for (final (i, w) in items.indexed) ...[
            if (i > 0) SizedBox(width: spacing),
            w,
          ],
        ];

        final head = ExcludeSemantics(
          child: SizedBox(
            height: headingHeight,
            child: cells(
              spaced([
                const SizedBox(width: 40),
                for (final (i, c) in columns.indexed)
                  SizedBox(
                    width: widths[i],
                    child: Text(c.heading, style: heading, maxLines: 1),
                  ),
                if (trailingW > 0) const SizedBox(width: 48),
              ]),
            ),
          ),
        );

        Widget row(PatientFacts p) {
          final open = actions.expands && p.id == openId;
          return Semantics(
            button: true,
            expanded: actions.expands ? open : null,
            child: Material(
              color: open
                  ? scheme.primary.withValues(alpha: 0.08)
                  : Colors.transparent,
              child: InkWell(
                onTap: actions.onTap == null ? null : () => actions.onTap!(p),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: rowMinHeight),
                  child: cells(
                    spaced([
                      PatientPhoto(p),
                      for (final (i, c) in columns.indexed)
                        SizedBox(
                          width: widths[i],
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text.rich(
                              TextSpan(children: c.cell(p)),
                              style: body,
                            ),
                          ),
                        ),
                      if (actions.trailing case final t?)
                        SizedBox(width: trailingW, child: t(p)),
                    ]),
                  ),
                ),
              ),
            ),
          );
        }

        return SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [head, const Divider(height: 1)],
              ),
            ),
            SliverList.builder(
              key: rowsKey,
              itemCount: hits.length,
              itemBuilder: (context, i) {
                final p = hits[i].patient;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    row(p),
                    if (actions.expands && p.id == openId && opened != null)
                      opened!(
                        p,
                        roomy ? RowLayout.roomyTable : RowLayout.table,
                      ),
                    const Divider(height: 1),
                  ],
                );
              },
            ),
          ],
        );
      },
    );
  }

  List<InlineSpan> _born(
    AppLocalizations l,
    PatientFacts p,
    TextStyle? dim, {
    required bool inline,
  }) {
    final date = birthDateWords(l, p);
    final age = p.ageOn(today);
    if (date == null) {
      return [TextSpan(text: age == null ? l.ptAgeUnknown : ageWords(l, age))];
    }
    return [
      TextSpan(text: date),
      if (inline && age != null)
        TextSpan(text: ' (${ageWords(l, age)})', style: dim),
    ];
  }

  InlineSpan _phone(AppLocalizations l, PatientFacts p, TextStyle? dim) =>
      p.phone == null
      ? TextSpan(text: l.ptPhoneNone, style: dim)
      : TextSpan(text: p.phone);
}
