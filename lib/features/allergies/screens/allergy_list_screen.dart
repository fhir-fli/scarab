import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/features/allergies/widgets/add_allergy_dialog.dart';
import 'package:scarab/features/patient_summary/providers/patient_summary_provider.dart';
import 'package:scarab/shared/providers/auth_provider.dart';
import 'package:scarab/shared/providers/patient_provider.dart';

@RoutePage()
class AllergyListScreen extends ConsumerWidget {
  const AllergyListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final allergiesAsync = ref.watch(allergiesProvider);

    return Scaffold(
      body: allergiesAsync.when(
        data: (allergies) {
          if (allergies.isEmpty) {
            return const Center(
              child: Text('No allergies recorded.'),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: allergies.length,
            itemBuilder: (context, index) {
              final allergy = allergies[index];
              return _AllergyTile(allergy: allergy);
            },
          );
        },
        loading: () =>
            const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showAddDialog(context, ref),
        tooltip: 'Add allergy',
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
      builder: (_) => const AddAllergyDialog(),
    );
    if (result == null) return;

    final patient = ref.read(currentPatientProvider).value;
    final patientId = patient?.id?.valueString;
    if (patientId == null) return;

    final client = ref.read(fhirClientProvider);
    final allergy = AllergyIntolerance(
      patient: Reference(
        reference: FhirString('Patient/$patientId'),
      ),
      code: result,
      clinicalStatus: CodeableConcept(
        coding: [
          Coding(
            system: FhirUri(
              'http://terminology.hl7.org/CodeSystem/'
              'allergyintolerance-clinical',
            ),
            code: FhirCode('active'),
            display: FhirString('Active'),
          ),
        ],
      ),
      recordedDate: FhirDateTime.fromDateTime(DateTime.now()),
    );

    await client.create(
      resourceType: 'AllergyIntolerance',
      resource: allergy,
    );
    ref.invalidate(allergiesProvider);
  }
}

class _AllergyTile extends StatelessWidget {
  const _AllergyTile({required this.allergy});
  final AllergyIntolerance allergy;

  @override
  Widget build(BuildContext context) {
    final reactions = allergy.reaction
        ?.expand((r) => r.manifestation)
        .map((m) => m.display)
        .where((d) => d.isNotEmpty)
        .join(', ');

    return Card(
      child: ListTile(
        leading: const Icon(Icons.warning_amber),
        title: Text(allergy.code?.display ?? 'Unknown allergen'),
        subtitle:
            reactions != null && reactions.isNotEmpty
                ? Text('Reactions: $reactions')
                : null,
        trailing: allergy.criticality != null
            ? Text(
                allergy.criticality!.valueString ?? '',
                style: TextStyle(
                  color: allergy.criticality?.valueString == 'high'
                      ? Theme.of(context).colorScheme.error
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              )
            : null,
      ),
    );
  }
}
