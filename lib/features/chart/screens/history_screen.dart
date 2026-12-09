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

  /// The prototype's label column (110 px).
  static const _label = 110.0;

  @override
  Widget build(BuildContext context) {
    final muted = chartMuted(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: _label),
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

  /// v3 RoleCode mother and father.
  static const _mother = 'MTH';
  static const _father = 'FTH';

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    String? role(FamilyMemberHistory f) => (f.relationship.coding ?? [])
        .map((c) => c.code?.valueString)
        .firstWhere((c) => c == _mother || c == _father, orElse: () => null);
    final rows = <Widget>[];
    for (final (code, name) in [
      (_mother, l.historyMother),
      (_father, l.historyFather),
    ]) {
      final found = family.where((f) => role(f) == code);
      if (found.isEmpty) rows.add(_Row(name, null));
      for (final f in found) {
        rows.add(_relative(l, f));
      }
    }
    for (final f in family.where((f) => role(f) == null)) {
      rows.add(_relative(l, f));
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ChartRows(rows),
    );
  }

  /// What they had ("Hypertension; Myocardial infarction at 58"), or why
  /// it is not known; and whether they are living ("living, 70", "died at
  /// 64").
  static Widget _relative(AppLocalizations l, FamilyMemberHistory f) {
    String age(Age? a) => a?.value?.valueString ?? '';
    final had = [
      for (final c in f.condition ?? <FamilyMemberHistoryCondition>[])
        if (c.onsetAge == null)
          c.code.display
        else
          l.familyConditionAt(c.code.display, age(c.onsetAge)),
    ].join('; ');
    final absent = f.dataAbsentReason?.display;
    // A record means someone asked: with nothing in it, nothing was found.
    final value = had.isNotEmpty ? had : absent ?? l.historyNone;
    final life = switch (f) {
      FamilyMemberHistory(deceasedAge: final a?) => l.familyDiedAt(age(a)),
      FamilyMemberHistory(deceasedBoolean: FhirBoolean(valueBoolean: true)) ||
      FamilyMemberHistory(deceasedDate: _?) ||
      FamilyMemberHistory(deceasedString: _?) ||
      FamilyMemberHistory(deceasedRange: _?) => l.familyDied,
      FamilyMemberHistory(ageAge: final a?) => l.familyLivingAge(age(a)),
      FamilyMemberHistory(deceasedBoolean: FhirBoolean(valueBoolean: false)) =>
        l.familyLiving,
      _ => null,
    };
    return _Row(f.relationship.display, value, life);
  }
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
          _Row(_label(l, item), _answer(history.social[item])),
        for (final o in history.otherSocial) _Row(o.code.display, _answer(o)),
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

  /// The answer as written: coded text, words, or an amount with its unit.
  static String? _answer(Observation? o) => switch (o?.valueX) {
    null => null,
    final CodeableConcept c => c.display,
    final FhirString s => s.valueString,
    final Quantity q => [
      q.value?.valueString,
      q.unit?.valueString ?? q.code?.valueString,
    ].nonNulls.join(' '),
    final other => other.toString(),
  };
}
