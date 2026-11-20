import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/features/problems/providers/problems_provider.dart';
import 'package:scarab/features/problems/widgets/add_problem_dialog.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/l10n_fhir.dart';
import 'package:scarab/shared/providers/patient_provider.dart';
import 'package:scarab/shared/providers/store_provider.dart';

@RoutePage()
class ProblemListScreen extends ConsumerWidget {
  const ProblemListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final problemsAsync = ref.watch(allProblemsProvider);

    return Scaffold(
      body: problemsAsync.when(
        data: (problems) {
          if (problems.isEmpty) {
            return Center(child: Text(context.l10n.noProblems));
          }

          final active = problems.where(isActiveCondition).toList();
          final resolved = problems
              .where((c) => !isActiveCondition(c))
              .toList();

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (active.isNotEmpty) ...[
                Text(
                  context.l10n.problemsActive,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                ...active.map(
                  (c) => _ConditionTile(condition: c),
                ),
              ],
              if (resolved.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  context.l10n.problemsResolved,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                ...resolved.map(
                  (c) => _ConditionTile(condition: c),
                ),
              ],
            ],
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(context.l10n.errorDetail('$e'))),
      ),
      floatingActionButton: FloatingActionButton(
        // Each tab keeps its page alive in the chart, so two buttons with
        // the default hero tag would meet when the chart is closed.
        heroTag: 'add-problem',
        onPressed: () => _showAddDialog(context, ref),
        tooltip: context.l10n.addProblemTooltip,
        child: const Icon(Icons.add),
      ),
    );
  }

  Future<void> _showAddDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final result = await showDialog<CodeableConcept>(
      context: context,
      builder: (_) => const AddProblemDialog(),
    );
    if (result == null) return;

    final patient = ref.read(currentPatientProvider).value;
    final patientId = patient?.id?.valueString;
    if (patientId == null) return;

    await createCondition(
      store: ref.read(fhirStoreProvider),
      patientId: patientId,
      code: result,
    );
    ref.invalidate(allProblemsProvider);
  }
}

class _ConditionTile extends StatelessWidget {
  const _ConditionTile({required this.condition});
  final Condition condition;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final status = l10n.conditionStatusOf(condition);
    final isActive = isActiveCondition(condition);

    return Card(
      child: ListTile(
        title: Text(
          condition.code?.display ?? l10n.unknownCondition,
          style: isActive
              ? null
              : TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
        ),
        subtitle: Text(
          [
            ?status,
            if (condition.recordedDate?.valueString != null)
              l10n.recordedOn(condition.recordedDate!.valueString!),
          ].join(' · '),
        ),
        leading: Icon(
          isActive ? Icons.circle : Icons.check_circle,
          size: 12,
          color: isActive
              ? Theme.of(context).colorScheme.error
              : Theme.of(context).colorScheme.tertiary,
        ),
      ),
    );
  }
}
