import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/features/allergies/widgets/add_allergy_dialog.dart';
import 'package:scarab/features/patient_summary/providers/patient_summary_provider.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/l10n_fhir.dart';
import 'package:scarab/shared/providers/patient_provider.dart';
import 'package:scarab/shared/providers/store_provider.dart';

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
            return Center(child: Text(context.l10n.noAllergies));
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
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(context.l10n.errorDetail('$e'))),
      ),
      floatingActionButton: FloatingActionButton(
        // Each tab keeps its page alive in the chart, so two buttons with
        // the default hero tag would meet when the chart is closed.
        heroTag: 'add-allergy',
        onPressed: () => _showAddDialog(context, ref),
        tooltip: context.l10n.addAllergyTooltip,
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

    await ref.read(fhirStoreProvider).create(allergy);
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
    final l10n = context.l10n;
    final criticality = l10n.criticalityOf(allergy);

    return Card(
      child: ListTile(
        leading: const Icon(Icons.warning_amber),
        title: Text(allergy.code?.display ?? l10n.unknownAllergen),
        subtitle: reactions != null && reactions.isNotEmpty
            ? Text(l10n.reactions(reactions))
            : null,
        trailing: criticality != null
            ? Text(
                criticality,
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
