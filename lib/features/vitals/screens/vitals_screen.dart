import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/features/patient_summary/providers/patient_summary_provider.dart';
import 'package:scarab/l10n/l10n.dart';

@RoutePage()
class VitalsScreen extends ConsumerWidget {
  const VitalsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vitalsAsync = ref.watch(recentVitalsProvider);

    return Scaffold(
      body: vitalsAsync.when(
        data: (vitals) {
          if (vitals.isEmpty) {
            return Center(child: Text(context.l10n.noVitals));
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: vitals.length,
            itemBuilder: (context, index) {
              final obs = vitals[index];
              return _VitalTile(observation: obs);
            },
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(context.l10n.errorDetail('$e'))),
      ),
    );
  }
}

class _VitalTile extends StatelessWidget {
  const _VitalTile({required this.observation});
  final Observation observation;

  @override
  Widget build(BuildContext context) {
    final name = observation.code.display;
    final qty = observation.valueQuantity;
    final value = qty != null
        ? '${qty.value?.valueString ?? ''} '
                  '${qty.unit?.valueString ?? ''}'
              .trim()
        : observation.valueString?.valueString ?? '';

    final date =
        observation.effectiveDateTime?.valueString ??
        observation.issued?.valueString ??
        '';

    return Card(
      child: ListTile(
        leading: const Icon(Icons.monitor_heart),
        title: Text(name),
        subtitle: date.isNotEmpty ? Text(date) : null,
        trailing: Text(
          value,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
