import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/features/chart/widgets/chart_card.dart';
import 'package:scarab/l10n/l10n.dart';

/// The History page (the-tinkering visit-v35): medical history in three
/// groups, Acute and Chronic being the Overview's problems and Past those
/// that are over; then family history and social history. What nobody
/// asked reads "Not asked", which is not "None".
@RoutePage()
class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({
    @PathParam.inherit('patientId') required this.patientId,
    super.key,
  });

  final String patientId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final problems = ref.watch(problemsProvider(patientId));
    final history = ref.watch(historyProvider(patientId));
    Widget failed(Object e, StackTrace _) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Text(l.loadFailed('$e')),
    );
    const loading = LinearProgressIndicator.new;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: Text(
            l.menuHistory,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        ChartCard(
          title: l.historyMedical,
          child: switch ((problems, history)) {
            (AsyncData(value: final p), AsyncData(value: final h)) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (name, list) in [
                  (l.problemsAcute, p.acute),
                  (l.problemsChronic, p.chronic),
                  (l.problemsPast, h.past),
                ])
                  if (list.isEmpty) ...[
                    GroupBand(name),
                    _none(context, l.historyNone),
                  ] else
                    ProblemGroup(name, list),
                const SizedBox(height: 8),
              ],
            ),
            (AsyncError(:final error, :final stackTrace), _) ||
            (_, AsyncError(:final error, :final stackTrace)) => failed(
              error,
              stackTrace,
            ),
            _ => loading(),
          },
        ),
        ChartCard(
          title: l.historyFamily,
          child: history.when(
            loading: loading,
            error: failed,
            data: (h) => _Family(h.family),
          ),
        ),
        ChartCard(
          title: l.historySocial,
          child: history.when(
            loading: loading,
            error: failed,
            data: _Social.new,
          ),
        ),
      ],
    );
  }
}

Widget _none(BuildContext context, String text) => Padding(
  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
  child: Text(text, style: chartMuted(context)),
);

/// A row of a family or social history list: the relative or the
/// question, the answer, and a note at the end.
class _Row extends StatelessWidget {
  const _Row(this.label, this.value, [this.note]);

  final String label;

  /// Null: not asked.
  final String? value;
  final String? note;

  /// The prototype's label column (110 px); a long question wraps
  /// within twice that.
  static const _label = 110.0;

  @override
  Widget build(BuildContext context) {
    final muted = chartMuted(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: _label,
            maxWidth: _label * 2,
          ),
          child: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: value == null
              ? Text(
                  context.l10n.historyNotAsked,
                  style: muted.copyWith(fontStyle: FontStyle.italic),
                )
              : Text(value!),
        ),
        if (note != null && note!.isNotEmpty) ...[
          const SizedBox(width: 12),
          Text(note!, style: muted),
        ],
      ],
    );
  }
}

/// One row per relative. Mother and Father are always listed, "Not
/// asked" until recorded (visit-v35); the rest follow as recorded.
class _Family extends StatelessWidget {
  const _Family(this.family);

  final List<FamilyMemberHistory> family;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    // Mother and father by v3 RoleCode (MTH, FTH), or by the word when
    // typed: in English, as the codes' displays, or in this language.
    final words = {
      'MTH': {'mother', l.historyMother.toLowerCase()},
      'FTH': {'father', l.historyFather.toLowerCase()},
    };
    String? role(FamilyMemberHistory f) {
      final r = f.relationship;
      for (final c in r.coding ?? <Coding>[]) {
        final code = c.code?.valueString;
        if (words.containsKey(code)) return code;
      }
      final said = [
        r.text?.valueString,
        for (final c in r.coding ?? <Coding>[])
          if (c.code == null) c.display?.valueString,
      ].nonNulls.map((w) => w.trim().toLowerCase());
      for (final MapEntry(:key, :value) in words.entries) {
        if (said.any(value.contains)) return key;
      }
      return null;
    }

    final rows = <Widget>[];
    for (final (code, name) in [
      ('MTH', l.historyMother),
      ('FTH', l.historyFather),
    ]) {
      final found = family.where((f) => role(f) == code);
      if (found.isEmpty) rows.add(_Row(name, null));
      for (final f in found) {
        rows.add(_relative(l, f, name));
      }
    }
    for (final f in family.where((f) => role(f) == null)) {
      rows.add(_relative(l, f, f.relationship.display));
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ChartRows(rows),
    );
  }

  /// What they had ("Hypertension; Myocardial infarction at 58"), or why
  /// it is not known; and whether they are living ("living, 70", "died at
  /// 64"). No deceased[x] says nothing either way (it has no meaning when
  /// missing), so an age alone is just an age.
  static Widget _relative(
    AppLocalizations l,
    FamilyMemberHistory f,
    String name,
  ) {
    final had = [
      for (final c in f.condition ?? <FamilyMemberHistoryCondition>[])
        switch (c) {
          FamilyMemberHistoryCondition(onsetAge: final a?) =>
            l.familyConditionAt(c.code.display, ageText(l, a)),
          FamilyMemberHistoryCondition(onsetRange: final r?) =>
            l.familyConditionAt(c.code.display, _range(r)),
          FamilyMemberHistoryCondition(onsetString: final w?) =>
            l.familyConditionWhen(c.code.display, w.valueString ?? ''),
          FamilyMemberHistoryCondition(onsetPeriod: final p?) =>
            l.familyConditionWhen(
              c.code.display,
              [
                p.start?.valueString,
                p.end?.valueString,
              ].nonNulls.join('–'),
            ),
          _ => c.code.display,
        },
    ].join('; ');
    // A record with nothing in it: the reason, or unknown
    // (history-status health-unknown), or asked and nothing found.
    final value = had.isNotEmpty
        ? had
        : f.dataAbsentReason?.display ??
              (f.status.valueString == 'health-unknown'
                  ? l.historyUnknown
                  : l.historyNone);
    final age = f.ageAge;
    final life = switch (f) {
      FamilyMemberHistory(deceasedAge: final a?) => l.familyDiedAt(
        ageText(l, a),
      ),
      FamilyMemberHistory(deceasedRange: final r?) => l.familyDiedAt(_range(r)),
      FamilyMemberHistory(deceasedDate: final d?) => l.familyDiedWhen(
        d.valueString ?? '',
      ),
      FamilyMemberHistory(deceasedString: final w?) => l.familyDiedWhen(
        w.valueString ?? '',
      ),
      FamilyMemberHistory(deceasedBoolean: FhirBoolean(valueBoolean: true)) =>
        l.familyDied,
      FamilyMemberHistory(deceasedBoolean: FhirBoolean(valueBoolean: false)) =>
        age == null ? l.familyLiving : l.familyLivingAge(ageText(l, age)),
      _ => age == null ? null : l.familyAge(ageText(l, age)),
    };
    return _Row(name, value, life);
  }
}

/// A range of ages or amounts: "50–60 a".
String _range(Range r) {
  String n(Quantity? q) => q?.value?.valueString ?? '';
  final unit =
      r.low?.unit?.valueString ??
      r.high?.unit?.valueString ??
      r.low?.code?.valueString ??
      r.high?.code?.valueString;
  return ['${n(r.low)}–${n(r.high)}', ?unit].join(' ');
}

/// The social history questions, each with its newest answer or "Not
/// asked", then any other social history recorded.
class _Social extends StatelessWidget {
  const _Social(this.history);

  final History history;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ChartRows([
        for (final item in SocialItem.values)
          _Row(_label(l, item), _answer(l, history.social[item])),
        for (final o in history.otherSocial)
          _Row(o.code.display, _answer(l, o)),
      ]),
    );
  }

  static String _label(AppLocalizations l, SocialItem i) => switch (i) {
    SocialItem.tobacco => l.socialTobacco,
    SocialItem.alcohol => l.socialAlcohol,
    SocialItem.drugs => l.socialDrugs,
    SocialItem.occupation => l.socialOccupation,
    SocialItem.sex => l.socialSex,
  };

  /// The answer as written: coded text, words, an amount with its unit, a
  /// range, or any other plain value. No value: the reason given
  /// (data-absent-reason, e.g. "asked but declined"); none given, the
  /// question was asked and the answer is blank.
  static String? _answer(AppLocalizations l, Observation? o) {
    if (o == null) return null;
    return switch (o.valueX) {
      final CodeableConcept c => c.display,
      final Quantity q => _amount(q),
      final Range r => _range(r),
      final PrimitiveType p => p.valueString,
      _ => o.dataAbsentReason?.display ?? l.historyNone,
    };
  }

  /// UCUM's braces mark a note, not a unit: "{wine glasses}/d" reads
  /// "wine glasses/d".
  static String _amount(Quantity q) => [
    q.value?.valueString,
    (q.unit?.valueString ?? q.code?.valueString)?.replaceAll(
      RegExp('[{}]'),
      '',
    ),
  ].nonNulls.join(' ');
}
