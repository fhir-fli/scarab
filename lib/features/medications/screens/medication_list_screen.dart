import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/features/patient_summary/providers/patient_summary_provider.dart';

@RoutePage()
class MedicationListScreen extends ConsumerWidget {
  const MedicationListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final medsAsync = ref.watch(currentMedicationsProvider);

    return Scaffold(
      body: medsAsync.when(
        data: (meds) {
          if (meds.isEmpty) {
            return const Center(
              child: Text('No medications recorded.'),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: meds.length,
            itemBuilder: (context, index) {
              final med = meds[index];
              return _MedicationTile(medication: med);
            },
          );
        },
        loading: () =>
            const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
      ),
    );
  }
}

class _MedicationTile extends StatelessWidget {
  const _MedicationTile({required this.medication});
  final MedicationRequest medication;

  @override
  Widget build(BuildContext context) {
    final medX = medication.medicationX;
    String name;
    if (medX is CodeableConcept) {
      name = medX.display;
    } else if (medX is Reference) {
      name = medX.display?.valueString ?? 'Medication';
    } else {
      name = 'Medication';
    }

    final dosage = medication.dosageInstruction?.firstOrNull;
    final dosageText = dosage?.text?.valueString ?? '';

    return Card(
      child: ListTile(
        leading: const Icon(Icons.medication),
        title: Text(name),
        subtitle: dosageText.isNotEmpty ? Text(dosageText) : null,
        trailing: _StatusChip(
          status: medication.status.valueString ?? '',
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});
  final String status;

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      'active' => Theme.of(context).colorScheme.primary,
      'completed' => Theme.of(context).colorScheme.tertiary,
      'stopped' || 'cancelled' =>
        Theme.of(context).colorScheme.error,
      _ => Theme.of(context).colorScheme.outline,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withAlpha(30),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        status,
        style: Theme.of(context)
            .textTheme
            .labelSmall
            ?.copyWith(color: color),
      ),
    );
  }
}
