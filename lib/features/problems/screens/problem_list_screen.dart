import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/features/problems/providers/problems_provider.dart';
import 'package:scarab/features/problems/widgets/add_problem_dialog.dart';
import 'package:scarab/shared/providers/auth_provider.dart';
import 'package:scarab/shared/providers/patient_provider.dart';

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
            return const Center(
              child: Text('No problems recorded.'),
            );
          }

          final active = problems.where(_isActive).toList();
          final resolved =
              problems.where((c) => !_isActive(c)).toList();

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (active.isNotEmpty) ...[
                Text(
                  'Active',
                  style: Theme.of(context)
                      .textTheme
                      .titleSmall
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                ...active.map(
                  (c) => _ConditionTile(condition: c),
                ),
              ],
              if (resolved.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  'Resolved',
                  style: Theme.of(context)
                      .textTheme
                      .titleSmall
                      ?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: Theme.of(context)
                            .colorScheme
                            .onSurfaceVariant,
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
        loading: () =>
            const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showAddDialog(context, ref),
        tooltip: 'Add problem',
        child: const Icon(Icons.add),
      ),
    );
  }

  bool _isActive(Condition c) {
    final code =
        c.clinicalStatus?.coding?.firstOrNull?.code?.valueString;
    return code == 'active' || code == null;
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

    final client = ref.read(fhirClientProvider);
    await createCondition(
      client: client,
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
    final status = condition
            .clinicalStatus?.coding?.firstOrNull?.code?.valueString ??
        '';
    final isActive = status == 'active' || status.isEmpty;

    return Card(
      child: ListTile(
        title: Text(
          condition.code?.display ?? 'Unknown condition',
          style: isActive
              ? null
              : TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
        ),
        subtitle: Text(
          [
            if (status.isNotEmpty) status,
            if (condition.recordedDate?.valueString != null)
              'Recorded: ${condition.recordedDate!.valueString}',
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
