import 'dart:convert';

import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/features/chart/lab_table.dart';
import 'package:scarab/features/chart/screens/chart_screen.dart';
import 'package:scarab/features/chart/studies_data.dart';
import 'package:scarab/features/chart/widgets/chart_card.dart';
import 'package:scarab/features/chart/widgets/order_words.dart';
import 'package:scarab/l10n/l10n.dart';

/// The Studies page (the-tinkering visit-v33, visit-v44): everything,
/// in one place: the lab table, then imaging, tracings and any other
/// report, one row each with the report as written, then what is still
/// pending. Labs, Microbiology, Pathology, Imaging and Tracings in the
/// menu narrow the page to that one group. New results are simply the
/// furthest right or the highest; out-of-range values carry one tint, red
/// only a value the lab calls critical (P21).
@RoutePage()
class StudiesScreen extends ConsumerWidget {
  const StudiesScreen({
    @PathParam.inherit('patientId') required this.patientId,
    @PathParam('section') this.section = 'studies',
    super.key,
  });

  final String patientId;

  /// studies (everything), labs, micro, path, imaging or tracings.
  final String section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final studies = ref.watch(studiesProvider(patientId));
    final narrow = ChartSection.values.asNameMap()[section];
    final all = narrow == null || narrow == ChartSection.studies;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: Text(
            sectionLabel(l, narrow ?? ChartSection.studies),
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        Card(
          clipBehavior: Clip.antiAlias,
          child: switch (studies) {
            AsyncData(:final value) => _Sections(
              value,
              only: all ? null : _kindOf(narrow),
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

  static StudyKind _kindOf(ChartSection s) => switch (s) {
    ChartSection.labs => StudyKind.labs,
    ChartSection.micro => StudyKind.micro,
    ChartSection.path => StudyKind.path,
    ChartSection.imaging => StudyKind.imaging,
    ChartSection.tracings => StudyKind.tracings,
    _ => StudyKind.other,
  };
}

class _Sections extends StatelessWidget {
  const _Sections(this.studies, {required this.only});

  final Studies studies;

  /// The one group shown, or null for everything.
  final StudyKind? only;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final title = {
      StudyKind.labs: sectionLabel(l, ChartSection.labs),
      StudyKind.micro: sectionLabel(l, ChartSection.micro),
      StudyKind.path: sectionLabel(l, ChartSection.path),
      StudyKind.imaging: sectionLabel(l, ChartSection.imaging),
      StudyKind.tracings: sectionLabel(l, ChartSection.tracings),
      StudyKind.other: l.studiesOther,
    };
    final parts = <Widget>[];
    for (final kind in StudyKind.values) {
      if (only != null && kind != only) continue;
      final reports = _newest([
        for (final r in studies.reports)
          if (r.kind == kind) r.report,
      ]);
      final table = kind == StudyKind.labs && studies.labs.isNotEmpty
          ? _LabTable(labTable(studies.labs))
          : null;
      if (table == null && reports.isEmpty) continue;
      parts.add(
        _Section(title[kind]!, [
          ?table,
          for (final r in reports)
            _ReportRow(r, studies.findings, studies.tabled),
        ]),
      );
    }
    if (only == null && studies.pending.isNotEmpty) {
      final rows = [
        for (final o in studies.pending) (o, serviceWords(l, o)),
      ]..sort((a, b) => _byTime(a.$2.shown, b.$2.shown));
      parts.add(
        _Section(l.studiesPending, [
          for (final (o, said) in rows)
            _DenseRow(
              at: said.shown,
              name: o.request.code?.display ?? '',
              status: said.status,
            ),
        ]),
      );
    }
    if (parts.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(l.studiesNone, style: chartMuted(context)),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: parts,
    );
  }

  /// Newest first; undated last.
  static List<DiagnosticReport> _newest(List<DiagnosticReport> rows) =>
      rows..sort((a, b) => _byTime(_reportTime(a), _reportTime(b)));

  static int _byTime(FhirDateTimeBase? a, FhirDateTimeBase? b) {
    final (x, y) = (a?.valueDateTime, b?.valueDateTime);
    if (x == null || y == null) {
      return (x == null ? 1 : 0) - (y == null ? 1 : 0);
    }
    return y.compareTo(x);
  }
}

FhirDateTimeBase? _reportTime(DiagnosticReport r) =>
    r.effectiveDateTime ?? r.effectivePeriod?.start;

/// A group of the page: its heading, then its rows.
class _Section extends StatelessWidget {
  const _Section(this.title, this.children);

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
        child: Text(title, style: Theme.of(context).textTheme.titleMedium),
      ),
      ...children,
    ],
  );
}

const double _row = 32;
const double _head = 44;
const double _band = 40;

/// Behind an out-of-range value: one soft amber, whatever its column
/// (visit-v32), with the value bold.
const Color _outTint = Color(0xFFF6E3B4);
const Color _outInk = Color(0xFF1F1B16);

/// The lab table (visit-v29 to v33, after labs-v13 and the vitals table):
/// one row per test in the fixed panel order (P19), its range in its own
/// column with the unit, draw times left to right (P18), each column with
/// its day. The names and ranges stay; the values scroll, opening on the
/// newest.
class _LabTable extends StatefulWidget {
  const _LabTable(this.table);

  final LabTable table;

  @override
  State<_LabTable> createState() => _LabTableState();
}

class _LabTableState extends State<_LabTable> {
  /// The groups whose hidden tests are shown.
  final _open = <LabGroup>{};

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final phone = MediaQuery.sizeOf(context).width < 600;
    final table = widget.table;
    final times = table.times;
    final line = BorderSide(color: scheme.outlineVariant);
    final dayLine = BorderSide(color: scheme.outline);
    final hm = DateFormat.Hm(l.formatLocale);
    final day = clinicalDay(l);

    // The rows shown, in order, each group led by its band.
    final lines = <({LabGroup group, LabRow? row})>[];
    for (final g in LabGroup.values) {
      final rows = [
        for (final r in table.rows)
          if (r.group == g) r,
      ];
      if (rows.isEmpty) continue;
      lines.add((group: g, row: null));
      for (final r in rows) {
        if (!r.hidden || _open.contains(g)) lines.add((group: g, row: r));
      }
    }

    // Every column carries its day, as the vitals table's: the table
    // scrolls sideways, so the column where the day changed may be out of
    // sight. A sample recorded with a day and no time shows no time.
    String head(DateTime t) {
      if (t == untimedColumn) return l.labNoTime;
      final written = table.written[t];
      if ((written?.valueString?.length ?? 0) <= 10) {
        return writtenTime(l, written);
      }
      final local = t.toLocal();
      return '${day.format(local)}\n${hm.format(local)}';
    }

    bool newDay(int i) =>
        i > 0 &&
        DateUtils.dateOnly(times[i].toLocal()) !=
            DateUtils.dateOnly(times[i - 1].toLocal());

    Widget box(
      Widget child, {
      required double height,
      Color? color,
      BorderSide? start,
      bool end = false,
      AlignmentGeometry align = AlignmentDirectional.centerStart,
    }) => Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      alignment: align,
      decoration: BoxDecoration(
        color: color,
        border: BorderDirectional(
          bottom: line,
          start: start ?? BorderSide.none,
          end: end ? line : BorderSide.none,
        ),
      ),
      child: child,
    );

    final small = TextStyle(fontSize: 12, color: scheme.onSurfaceVariant);
    final band = chartBand(context);

    // The names, and on a wider screen the ranges: fixed.
    final names = <Widget>[
      box(
        Text(
          l.labTest,
          style: small.copyWith(fontWeight: FontWeight.w700),
        ),
        height: _head,
        color: band,
      ),
    ];
    final ranges = <Widget>[
      box(
        Text(
          l.labRange,
          style: small.copyWith(fontWeight: FontWeight.w700),
        ),
        height: _head,
        color: band,
        end: true,
      ),
    ];
    for (final x in lines) {
      final r = x.row;
      if (r == null) {
        names.add(box(const SizedBox.shrink(), height: _band, color: band));
        ranges.add(
          box(const SizedBox.shrink(), height: _band, color: band, end: true),
        );
        continue;
      }
      final range = rowRange(r);
      names.add(
        box(
          Text.rich(
            TextSpan(
              text: r.name,
              style: const TextStyle(fontWeight: FontWeight.w600),
              children: [
                if (phone && range.isNotEmpty)
                  TextSpan(text: '  $range', style: small),
              ],
            ),
            maxLines: 1,
            softWrap: false,
          ),
          height: _row,
        ),
      );
      ranges.add(
        box(
          Text(range, style: small, softWrap: false),
          height: _row,
          end: true,
        ),
      );
    }

    // The values: one column per time, newest on the right.
    final columns = <Widget>[
      for (final (i, t) in times.indexed)
        IntrinsicWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              box(
                Text(
                  head(t),
                  textAlign: TextAlign.end,
                  style: small.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                height: _head,
                color: band,
                start: newDay(i) ? dayLine : line,
                align: AlignmentDirectional.centerEnd,
              ),
              for (final x in lines)
                if (x.row == null)
                  box(
                    const SizedBox.shrink(),
                    height: _band,
                    color: band,
                    start: newDay(i) ? dayLine : null,
                  )
                else
                  _cell(
                    context,
                    x.row!,
                    t,
                    box: box,
                    start: newDay(i) ? dayLine : line,
                  ),
            ],
          ),
        ),
    ];

    // The bands across the whole width, over the shaded cells beneath
    // them: the group's name, and its hidden tests' button (P14) saying
    // how many of them are out of range (P20).
    var y = _head;
    final overlays = <Widget>[];
    for (final x in lines) {
      if (x.row != null) {
        y += _row;
        continue;
      }
      overlays.add(
        Positioned(
          top: y,
          left: 0,
          right: 0,
          height: _band - 1,
          child: _Band(
            group: x.group,
            hidden: [
              for (final r in table.rows)
                if (r.group == x.group && r.hidden) r,
            ],
            open: _open.contains(x.group),
            onToggle: () => setState(() {
              if (!_open.remove(x.group)) _open.add(x.group);
            }),
          ),
        ),
      );
      y += _band;
    }

    final critical = table.rows.any(
      (r) => r.cells.values.any(
        (os) => os.any((o) => labFlag(o) == LabFlag.critical),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Stack(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IntrinsicWidth(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: names,
                  ),
                ),
                if (!phone)
                  IntrinsicWidth(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: ranges,
                    ),
                  ),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    reverse: true,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: columns,
                    ),
                  ),
                ),
              ],
            ),
            ...overlays,
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
          child: Row(
            children: [
              Container(
                width: 14,
                height: 12,
                margin: const EdgeInsetsDirectional.only(end: 6),
                decoration: BoxDecoration(
                  color: _outTint,
                  border: Border.all(color: const Color(0xFFE2C98A)),
                ),
              ),
              Expanded(
                child: Text(
                  l.labKey(critical ? 'true' : 'false'),
                  style: small,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _cell(
    BuildContext context,
    LabRow row,
    DateTime t, {
    required Widget Function(
      Widget child, {
      required double height,
      Color? color,
      BorderSide? start,
      bool end,
      AlignmentGeometry align,
    })
    box,
    required BorderSide start,
  }) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final found = row.cells[t] ?? const <Observation>[];
    if (found.isEmpty) {
      return box(const SizedBox.shrink(), height: _row, start: start);
    }
    final unit = rowUnit(row);
    final flags = [for (final o in found) labFlag(o)];
    final flag = flags.contains(LabFlag.critical)
        ? LabFlag.critical
        : flags.contains(LabFlag.out)
        ? LabFlag.out
        : LabFlag.none;
    final text = [for (final o in found) labValueText(l, o, unit)].join(' / ');
    final range = rangeText(labRange(found.last));
    final label = flag == LabFlag.none
        ? null
        : l.labCellFlag(
            flag == LabFlag.critical ? 'critical' : 'out',
            text,
            range,
          );
    return box(
      Semantics(
        label: label,
        excludeSemantics: label != null,
        child: Text(
          text,
          softWrap: false,
          style: TextStyle(
            fontSize: 14,
            fontWeight: flag == LabFlag.none
                ? FontWeight.w500
                : FontWeight.w800,
            color: switch (flag) {
              LabFlag.critical => scheme.onErrorContainer,
              LabFlag.out => _outInk,
              LabFlag.none => scheme.onSurface,
            },
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
      height: _row,
      start: start,
      align: AlignmentDirectional.centerEnd,
      color: switch (flag) {
        LabFlag.critical => scheme.errorContainer,
        LabFlag.out => _outTint,
        LabFlag.none => null,
      },
    );
  }
}

/// A lab value as written: its number with comparator, words or code;
/// its unit when it is not the row's; its status when not final
/// (preliminary, corrected). With no value: why (dataAbsentReason), never a
/// blank.
String labValueText(
  AppLocalizations l,
  Observation o,
  String rowUnit, {
  bool status = true,
}) {
  final v = o.valueX;
  final text = switch (v) {
    final Quantity q => () {
      final u = unitText(q);
      final n = quantityNumber(q);
      return u.isEmpty || u == rowUnit ? n : '$n $u';
    }(),
    final FhirString s => s.valueString,
    final CodeableConcept c => c.display,
    final Range r => [
      if (r.low != null) _withUnit(r.low!),
      if (r.high != null) _withUnit(r.high!),
    ].join('–'),
    final Ratio r => [
      if (r.numerator != null) _withUnit(r.numerator!),
      if (r.denominator != null) _withUnit(r.denominator!),
    ].join(':'),
    final PrimitiveType p => p.valueString,
    _ => null,
  };
  final shown = (text == null || text.isEmpty)
      ? (o.dataAbsentReason?.display.isNotEmpty ?? false)
            ? o.dataAbsentReason!.display
            : l.labNoValue
      : text;
  final said = o.status.valueString;
  return !status || said == 'final'
      ? shown
      : '$shown (${l.labStatusNote(said ?? '')})';
}

String _withUnit(Quantity q) {
  final u = unitText(q);
  return u.isEmpty ? quantityNumber(q) : '${quantityNumber(q)} $u';
}

class _Band extends StatelessWidget {
  const _Band({
    required this.group,
    required this.hidden,
    required this.open,
    required this.onToggle,
  });

  final LabGroup group;
  final List<LabRow> hidden;
  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    LabFlag worst(LabRow r) {
      var w = LabFlag.none;
      for (final os in r.cells.values) {
        for (final o in os) {
          final f = labFlag(o);
          if (f.index > w.index) w = f;
        }
      }
      return w;
    }

    final marked = [
      for (final r in hidden)
        if (worst(r) != LabFlag.none) worst(r),
    ];
    final critical = marked.contains(LabFlag.critical);
    return Container(
      color: chartBand(context),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          Text(
            l.labGroup(group.name).toUpperCase(),
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.7,
              color: scheme.onSurfaceVariant,
            ),
          ),
          if (hidden.isNotEmpty) ...[
            const SizedBox(width: 8),
            Flexible(
              child: TextButton(
                onPressed: onToggle,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: Text.rich(
                  TextSpan(
                    text: l.labIndices(open ? 'true' : 'false'),
                    children: [
                      if (!open && marked.isNotEmpty)
                        TextSpan(
                          text: '  ${l.labHiddenOut(marked.length)}',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: critical ? scheme.onErrorContainer : _outInk,
                            backgroundColor: critical
                                ? scheme.errorContainer
                                : _outTint,
                          ),
                        ),
                    ],
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// One dense row (visit-v29): when, what, its status; for a report, the
/// report itself beneath.
class _DenseRow extends StatelessWidget {
  const _DenseRow({
    required this.at,
    required this.name,
    required this.status,
    this.body,
  });

  final FhirDateTimeBase? at;
  final String name;
  final String status;
  final Widget? body;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = chartMuted(context);
    final time = at?.valueDateTime;
    final written = at?.valueString ?? '';
    // The day always; the time on its own line beneath it.
    final when = time == null
        ? ''
        : written.length > 10
        ? '${clinicalDay(l).format(time.toLocal())}\n'
              '${DateFormat.Hm(l.formatLocale).format(time.toLocal())}'
        : writtenTime(l, at);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 104,
            child: Text(
              when,
              style: muted.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(status, style: muted),
                  ],
                ),
                if (body != null)
                  Padding(padding: const EdgeInsets.only(top: 2), child: body),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A report in a row: when it was done, what, its status ("Final 08:10",
/// "Preliminary · machine read"), and the report as written.
class _ReportRow extends StatelessWidget {
  const _ReportRow(this.report, this.findings, this.tabled);

  final DiagnosticReport report;
  final Map<String, Observation> findings;

  /// Results already read in the lab table.
  final Set<String> tabled;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = chartMuted(context);
    final r = report;
    final done = _reportTime(r);
    final keys = [
      for (final x in r.result ?? <Reference>[]) _key(x.reference?.valueString),
    ];
    final results = [
      for (final k in keys)
        if (findings[k] case final o?) (k, o),
    ];
    // Read only by a machine: a finding with a device and no reader, and
    // no one named as the report's interpreter.
    final machine =
        (r.resultsInterpreter ?? []).isEmpty &&
        results.any(
          (x) => x.$2.device != null && (x.$2.performer ?? []).isEmpty,
        );
    final word = l.studyStatus(r.status.valueString ?? '');
    final issued = r.issued?.valueDateTime;
    final doneAt = done?.valueDateTime;
    final when = issued == null
        ? null
        : doneAt != null &&
              DateUtils.isSameDay(issued.toLocal(), doneAt.toLocal()) &&
              (done?.valueString?.length ?? 0) > 10
        ? DateFormat.Hm(l.formatLocale).format(issued.toLocal())
        : dayAndTime(l, issued);
    final stated = when == null ? word : l.studyIssued(word, when);
    final status = machine ? l.studyMachineRead(stated) : stated;

    final parts = <InlineSpan>[];
    for (final a in r.presentedForm ?? <Attachment>[]) {
      final type = a.contentType?.valueString ?? '';
      final data = a.data?.valueString;
      // base64Binary may hold whitespace (R4 base64Binary's pattern).
      String? text;
      var unreadable = false;
      if (data != null) {
        try {
          text = utf8.decode(
            base64.decode(data.replaceAll(RegExp(r'\s'), '')),
            allowMalformed: true,
          );
        } on FormatException {
          unreadable = true;
        }
      }
      if (parts.isNotEmpty) parts.add(const TextSpan(text: _newLine));
      if (unreadable) {
        parts.add(TextSpan(text: l.studyUnreadable(type), style: muted));
      } else if (text != null &&
          (type.startsWith('text/html') ||
              type.startsWith('application/xhtml+xml'))) {
        parts.addAll(htmlSpans(text));
      } else if (text != null && type.startsWith('text/plain')) {
        parts.add(TextSpan(text: text.trim()));
      } else {
        parts.add(TextSpan(text: l.studyAttached(type), style: muted));
      }
    }
    final conclusion = r.conclusion?.valueString;
    if (conclusion != null && conclusion.isNotEmpty) {
      if (parts.isNotEmpty) parts.add(const TextSpan(text: _newLine));
      parts.add(TextSpan(text: conclusion));
    }
    // Its results not read elsewhere (a culture's isolates), each as
    // written, unless the report already says it in the same words (the
    // ECG machine's reading).
    final said = TextSpan(children: parts).toPlainText();
    for (final (key, o) in results) {
      if (tabled.contains(key)) continue;
      final value = labValueText(l, o, '');
      if (said.contains(labValueText(l, o, '', status: false))) continue;
      if (parts.isNotEmpty) parts.add(const TextSpan(text: _newLine));
      parts.add(TextSpan(text: l.studyResultLine(o.code.display, value)));
    }
    return _DenseRow(
      at: done,
      name: r.code.display,
      status: status,
      body: parts.isEmpty
          ? null
          : Text.rich(
              TextSpan(
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                children: parts,
              ),
            ),
    );
  }

  static String _key(String? reference) {
    if (reference == null) return '';
    final parts = reference.split('/');
    final at = parts.indexOf('_history');
    final end = at < 0 ? parts.length : at;
    return end >= 2 ? '${parts[end - 2]}/${parts[end - 1]}' : reference;
  }
}

/// Between parts of a report.
const _newLine = '\n';

/// A report's HTML as text: bold kept bold (b, strong), a line break for
/// br, a paragraph, a heading or a list item, space between table cells;
/// every other tag dropped, its text kept; script and style, which a
/// browser does not show, dropped. Nothing in it is run or fetched.
List<InlineSpan> htmlSpans(String html) {
  final spans = <InlineSpan>[];
  var bold = 0;
  final buffer = StringBuffer();
  void flush() {
    if (buffer.isEmpty) return;
    spans.add(
      TextSpan(
        text: buffer.toString(),
        style: bold > 0 ? const TextStyle(fontWeight: FontWeight.w700) : null,
      ),
    );
    buffer.clear();
  }

  final tag = RegExp(r'<\s*(/?)\s*([a-zA-Z0-9]+)[^>]*?(/?)\s*>');
  var i = 0;
  // Inside script or style: code, which a browser does not show either.
  String? skipping;
  for (final m in tag.allMatches(html)) {
    final close = m.group(1) == '/';
    final name = m.group(2)!.toLowerCase();
    if (skipping != null) {
      if (close && name == skipping) {
        skipping = null;
        i = m.end;
      }
      continue;
    }
    buffer.write(_unescape(html.substring(i, m.start)));
    i = m.end;
    switch (name) {
      case 'script' || 'style' when !close:
        skipping = name;
      case 'b' || 'strong':
        flush();
        bold = close ? (bold > 0 ? bold - 1 : 0) : bold + 1;
      case 'br':
        buffer.write('\n');
      case 'p' || 'div' || 'h1' || 'h2' || 'h3' || 'h4' || 'tr':
        if (close) buffer.write('\n');
      case 'li':
        if (!close) buffer.write('\n• ');
      // Table cells kept apart: 7 and 2 never read as 72.
      case 'td' || 'th':
        if (close) buffer.write('  ');
    }
  }
  if (skipping == null) buffer.write(_unescape(html.substring(i)));
  flush();
  // No blank lines at the ends.
  if (spans.isNotEmpty) {
    final first = spans.first as TextSpan;
    spans[0] = TextSpan(text: first.text!.trimLeft(), style: first.style);
    final last = spans.last as TextSpan;
    spans[spans.length - 1] = TextSpan(
      text: last.text!.trimRight(),
      style: last.style,
    );
  }
  return spans;
}

String _unescape(String s) => s
    .replaceAllMapped(
      RegExp('&#(x?)([0-9a-fA-F]+);'),
      (m) {
        final code = int.tryParse(
          m.group(2)!,
          radix: m.group(1)!.isEmpty ? 10 : 16,
        );
        // Not a character: left as written.
        return code == null || code > 0x10FFFF
            ? m.group(0)!
            : String.fromCharCode(code);
      },
    )
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&amp;', '&');
