import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/features/chart/screens/chart_screen.dart';
import 'package:scarab/features/chart/widgets/chart_card.dart';
import 'package:scarab/l10n/l10n.dart';

/// The Procedures & surgeries page (the-tinkering visit-v36): a dated
/// list of one-time events, what · when · who · where, newest first, in
/// This stay and Earlier. Past surgical history is this list. A row with a
/// procedure or operative note links to it on Notes. Reading only: the
/// Add row comes with the writing pane.
@RoutePage()
class ProceduresScreen extends ConsumerWidget {
  const ProceduresScreen({
    @PathParam.inherit('patientId') required this.patientId,
    super.key,
  });

  final String patientId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final procedures = ref.watch(proceduresProvider(patientId));
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: Text(
            l.menuProcedures,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        Card(
          clipBehavior: Clip.antiAlias,
          child: switch (procedures) {
            AsyncData(:final value) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (name, rows) in [
                  (l.procStay, value.stay),
                  (l.procEarlier, value.earlier),
                ]) ...[
                  GroupBand(name),
                  if (rows.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                      child: Text(l.historyNone, style: chartMuted(context)),
                    )
                  else
                    for (final (i, r) in rows.indexed)
                      _Row(r, last: i == rows.length - 1),
                ],
              ],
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

/// One procedure: when; what, in bold; its note link (beside it on a wide
/// page, under it on a phone); then where · who.
class _Row extends StatelessWidget {
  const _Row(this.r, {required this.last});

  final ProcedureRow r;
  final bool last;

  /// The prototype's columns: time 96 wide (72 on a phone).
  static const _phone = 600.0;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = chartMuted(context);
    final p = r.procedure;
    final status = switch (p.status.valueString) {
      'in-progress' => l.procInProgress,
      'stopped' => l.procStopped,
      'unknown' => l.procStatusUnknown,
      _ => null,
    };
    final what = Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: p.code?.display ?? '',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          if (status != null) TextSpan(text: ' · $status', style: muted),
        ],
      ),
    );
    final note = r.note;
    final link = note == null
        ? null
        : TextButton(
            // The prototype's link: bold, no padding of its own; the
            // touch target stays 48 high (Material's minimum).
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.padded,
              textStyle: const TextStyle(fontWeight: FontWeight.w600),
            ),
            onPressed: () => ChartNav.of(
              context,
            ).open(ChartSection.notes, note: note.id),
            child: Text(
              note.type.isEmpty ? l.procNote : note.type,
              style: const TextStyle(decoration: TextDecoration.underline),
            ),
          );
    final where = [r.where, r.who].where((s) => s.isNotEmpty).join(' · ');
    return LayoutBuilder(
      builder: (context, size) {
        final phone = size.maxWidth < _phone;
        return Container(
          decoration: BoxDecoration(
            border: last
                ? null
                : Border(
                    bottom: BorderSide(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
          ),
          padding: EdgeInsets.symmetric(
            horizontal: phone ? 12 : 16,
            vertical: 7,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              SizedBox(
                width: phone ? 72 : 96,
                child: Text(procedureWhen(l, p), style: muted),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    what,
                    if (phone && link != null) link,
                    if (where.isNotEmpty) Text(where, style: muted),
                  ],
                ),
              ),
              if (!phone && link != null) ...[
                const SizedBox(width: 12),
                link,
              ],
            ],
          ),
        );
      },
    );
  }
}

/// When a procedure was done, as recorded: a time ("Dec 6, 10:15"), a day
/// ("Dec 6"), a month ("Mar 2015") or a year ("2015"), with the year when
/// it is not this year; the start of a period; an age ("at age 30"); or
/// the words written. "Date unknown" for none.
String procedureWhen(AppLocalizations l, Procedure p) {
  final f = l.formatLocale;
  String date(FhirDateTime d) {
    final at = d.valueDateTime;
    final written = d.valueString ?? '';
    if (at == null) return written;
    if (written.length == 4) return DateFormat.y(f).format(at);
    if (written.length == 7) return DateFormat.yMMM(f).format(at);
    final local = written.length > 10 ? at.toLocal() : at;
    final day = local.year == DateTime.now().year
        ? DateFormat.MMMd(f).format(local)
        : DateFormat.yMMMd(f).format(local);
    return written.length > 10
        ? '$day, ${DateFormat.Hm(f).format(local)}'
        : day;
  }

  String age(Age a) => switch (ageYears(a)) {
    final years? => l.atAge(years),
    null => ageText(l, a),
  };

  final text = switch (p.performedX) {
    final FhirDateTime d => date(d),
    final Period d => switch (d.start ?? d.end) {
      final s? => date(s),
      null => '',
    },
    final Age a => age(a),
    final Range r => _ageRange(l, r),
    final FhirString s => s.valueString ?? '',
    _ => '',
  };
  return text.isEmpty ? l.procDateUnknown : text;
}

/// An age range: "at age 30–40" in years, else each end with its unit.
String _ageRange(AppLocalizations l, Range r) {
  Age? age(Quantity? q) => q == null
      ? null
      : Age(value: q.value, unit: q.unit, system: q.system, code: q.code);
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
    final text = ageYears(end) ?? ageText(l, end);
    return low != null ? l.procAgeFrom(text) : l.procAgeTo(text);
  }
  if (years.every((y) => y != null)) return l.atAge(years.join('–'));
  return '${ageText(l, low)}–${ageText(l, high)}';
}
