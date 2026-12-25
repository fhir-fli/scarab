import 'dart:math' as math;

import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/patient_facts.dart';
import 'package:scarab/features/chart/widgets/chart_card.dart';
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
  final time = b?.valueDateTime;
  if (time == null) return null;
  final f = l.formatLocale;
  return switch (b!.valueString!.length) {
    10 => clinicalDay(l).format(time),
    7 => DateFormat.yMMM(f).format(time),
    _ => DateFormat.y(f).format(time),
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
    super.key,
  });

  final List<SearchHit> hits;
  final Map<String, List<String>> similar;
  final DateTime today;
  final RowActions actions;
  final String? openId;
  final Widget Function(PatientFacts, RowLayout)? opened;

  @override
  Widget build(BuildContext context) {
    return SliverList.builder(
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
  /// ([_Measurer]): one id for each different way a cell is drawn.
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
/// ([_Measurer]); the name column gets what is left.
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
    super.key,
  });

  final List<SearchHit> hits;
  final Map<String, List<String>> similar;
  final DateTime today;
  final RowActions actions;
  final String? openId;
  final Widget Function(PatientFacts, RowLayout)? opened;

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
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final measurer = _Measurer.of(
      body: body,
      scaler: scaler,
      direction: direction,
      // What else a cell's words or look depend on.
      depends: (l.localeName, theme, today),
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
            (p) => [if (p.number != null) line(p.number!, numberStyle(body))],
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
                  measurer.exact(TextSpan(text: c.heading, style: heading)),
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

/// Finds the widest of a column's cells as laying each one out would
/// (TextPainter, as DataTable's IntrinsicColumnWidth does), without laying
/// out every cell: laying out each cell of 20,000 patients took 29 s on a
/// Pixel 7 (tool/timing/patient_list_scale_pixel7_before_2026-12-24.tsv).
///
/// A cell's width is first bounded by adding up the widths of its
/// characters, each laid out alone once and kept. Laid out together,
/// characters draw closer (kerning) and not further apart: over 6,028
/// names, dates and places in Roboto at two sizes, the laid-out width was
/// 0.95 to 1.00 of the sum, never more (measured 2026-12-24). So the
/// cells are laid out widest sum first, and once the next cell's sum is
/// below the widest laid-out width found, no cell left can be wider: the
/// answer is the same as laying out them all. (Were a font ever to lay
/// out wider than its characters' sum, a cell could miss the widest and
/// wrap to a second line; it is never cut off.) At most
/// [_mostLaidOut] cells are laid out; past that, the next sum is taken,
/// which is at least as wide as any cell left.
///
/// Both the sums and the laid-out widths are kept for each patient, so a
/// list searched again, or redrawn, measures only patients new to it.
/// Everything kept is dropped when the text size, style, language,
/// direction or day changes ([_Measurer.of]).
class _Measurer {
  _Measurer._(this._key, this._scaler, this._direction, this._body);

  factory _Measurer.of({
    required TextStyle? body,
    required TextScaler scaler,
    required TextDirection direction,
    required Object depends,
  }) {
    final key = (body, scaler, direction, depends);
    final c = _current;
    if (c != null && c._key == key) return c;
    return _current = _Measurer._(key, scaler, direction, body);
  }

  static _Measurer? _current;

  static const _mostLaidOut = 32;

  final Object _key;
  final TextScaler _scaler;
  final TextDirection _direction;
  final TextStyle? _body;

  /// A character's width alone, for each style.
  final _advances = <TextStyle?, Map<int, double>>{};

  /// For each patient, by cell id: the sum, and the laid-out width.
  final _sums = Expando<Map<String, double>>('cell width sums');
  final _laidOut = Expando<Map<String, double>>('cell widths');

  /// The width of [span] laid out in the body style.
  double exact(InlineSpan span) {
    final tp = TextPainter(
      text: TextSpan(style: _body, children: [span]),
      textDirection: _direction,
      textScaler: _scaler,
    )..layout();
    final w = tp.width;
    tp.dispose();
    return w;
  }

  /// For each list of hits, with the similar names it was drawn with: the
  /// widest cell of each column. A row opened or closed redraws the table
  /// with the same list, and finds its widths here.
  final _widestOf = Expando<(Object, Map<String, double>)>('column widths');

  /// The widest cell of column [column] in [hits], each [cell] named by
  /// [id]; [similar] is what the cells were drawn with.
  double widest(
    List<SearchHit> hits,
    Object similar,
    String column,
    String Function(PatientFacts) id,
    InlineSpan Function(PatientFacts) cell,
  ) {
    var kept = _widestOf[hits];
    if (kept == null || !identical(kept.$1, similar)) {
      _widestOf[hits] = kept = (similar, <String, double>{});
    }
    return kept.$2[column] ??= _widest(hits, id, cell);
  }

  double _widest(
    List<SearchHit> hits,
    String Function(PatientFacts) id,
    InlineSpan Function(PatientFacts) cell,
  ) {
    if (hits.isEmpty) return 0;
    final sums = [
      for (final h in hits)
        (h.patient, id(h.patient), _sumOf(h.patient, id(h.patient), cell)),
    ]..sort((a, b) => b.$3.compareTo(a.$3));
    var widest = 0.0;
    for (var i = 0; i < sums.length; i++) {
      final (p, cellId, sum) = sums[i];
      if (sum <= widest) break;
      if (i == _mostLaidOut) return math.max(widest, sum);
      final laid = (_laidOut[p] ??= {})[cellId] ??= exact(cell(p));
      if (laid > widest) widest = laid;
    }
    return widest;
  }

  double _sumOf(
    PatientFacts p,
    String cellId,
    InlineSpan Function(PatientFacts) cell,
  ) => (_sums[p] ??= {})[cellId] ??= _sum(cell(p));

  /// The widest line of [span], as the sum of its characters' widths.
  double _sum(InlineSpan span) {
    var widest = 0.0;
    var lineWidth = 0.0;
    void visit(InlineSpan s, TextStyle? inherited) {
      if (s is! TextSpan) return;
      final style = inherited?.merge(s.style) ?? s.style;
      final text = s.text;
      if (text != null) {
        final widths = _advances[style] ??= {};
        for (final c in text.runes) {
          if (c == 0x0A) {
            if (lineWidth > widest) widest = lineWidth;
            lineWidth = 0;
            continue;
          }
          lineWidth += widths[c] ??= _alone(c, style);
        }
      }
      for (final child in s.children ?? const <InlineSpan>[]) {
        visit(child, style);
      }
    }

    visit(span, _body);
    return math.max(widest, lineWidth);
  }

  double _alone(int c, TextStyle? style) {
    final tp = TextPainter(
      text: TextSpan(text: String.fromCharCode(c), style: style),
      textDirection: _direction,
      textScaler: _scaler,
    )..layout();
    final w = tp.width;
    tp.dispose();
    return w;
  }
}
