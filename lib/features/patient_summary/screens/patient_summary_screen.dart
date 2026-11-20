import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/features/patient_summary/providers/patient_summary_provider.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/l10n_fhir.dart';
import 'package:scarab/shared/widgets/resource_list.dart';

@RoutePage()
class PatientSummaryScreen extends ConsumerWidget {
  const PatientSummaryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: const [
        _ProblemsSection(),
        SizedBox(height: 16),
        _MedicationsSection(),
        SizedBox(height: 16),
        _AllergiesSection(),
        SizedBox(height: 16),
        _VitalsSection(),
      ],
    );
  }
}

class _ProblemsSection extends ConsumerWidget {
  const _ProblemsSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final problemsAsync = ref.watch(activeProblemsProvider);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: problemsAsync.when(
          data: (problems) => ResourceListSection<Condition>(
            title: context.l10n.summaryActiveProblems,
            items: problems,
            itemBuilder: (context, condition) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                condition.code?.display ?? context.l10n.unknownCondition,
              ),
            ),
          ),
          loading: () =>
              _SectionLoading(title: context.l10n.summaryActiveProblems),
          error: (e, _) => _SectionError(
            title: context.l10n.summaryActiveProblems,
            error: e,
          ),
        ),
      ),
    );
  }
}

class _MedicationsSection extends ConsumerWidget {
  const _MedicationsSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final medsAsync = ref.watch(currentMedicationsProvider);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: medsAsync.when(
          data: (meds) => ResourceListSection<MedicationRequest>(
            title: context.l10n.summaryCurrentMedications,
            items: meds,
            itemBuilder: (context, med) {
              final display = context.l10n.medicationName(med);
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(display),
              );
            },
          ),
          loading: () =>
              _SectionLoading(title: context.l10n.summaryCurrentMedications),
          error: (e, _) => _SectionError(
            title: context.l10n.summaryCurrentMedications,
            error: e,
          ),
        ),
      ),
    );
  }
}

class _AllergiesSection extends ConsumerWidget {
  const _AllergiesSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final allergiesAsync = ref.watch(allergiesProvider);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: allergiesAsync.when(
          data: (allergies) => ResourceListSection<AllergyIntolerance>(
            title: context.l10n.summaryAllergies,
            items: allergies,
            itemBuilder: (context, allergy) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      allergy.code?.display ?? context.l10n.unknownAllergen,
                    ),
                  ),
                  if (allergy.criticality != null)
                    _CriticalityBadge(
                      criticality: allergy.criticality!,
                    ),
                ],
              ),
            ),
          ),
          loading: () => _SectionLoading(title: context.l10n.summaryAllergies),
          error: (e, _) =>
              _SectionError(title: context.l10n.summaryAllergies, error: e),
        ),
      ),
    );
  }
}

class _VitalsSection extends ConsumerWidget {
  const _VitalsSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vitalsAsync = ref.watch(recentVitalsProvider);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: vitalsAsync.when(
          data: (vitals) => ResourceListSection<Observation>(
            title: context.l10n.summaryRecentVitals,
            items: vitals,
            itemBuilder: (context, obs) {
              final name = obs.code.display;
              final value = _vitalValue(obs);
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(name),
                    Text(
                      value,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          loading: () =>
              _SectionLoading(title: context.l10n.summaryRecentVitals),
          error: (e, _) =>
              _SectionError(title: context.l10n.summaryRecentVitals, error: e),
        ),
      ),
    );
  }

  String _vitalValue(Observation obs) {
    final qty = obs.valueQuantity;
    if (qty != null) {
      final val = qty.value?.valueString ?? '';
      final unit = qty.unit?.valueString ?? '';
      return '$val $unit'.trim();
    }
    if (obs.valueString?.valueString != null) {
      return obs.valueString!.valueString!;
    }
    return '';
  }
}

class _CriticalityBadge extends StatelessWidget {
  const _CriticalityBadge({required this.criticality});

  final AllergyIntoleranceCriticality criticality;

  @override
  Widget build(BuildContext context) {
    final critValue = criticality.valueString;
    final (label, color) = switch (critValue) {
      'high' => (
        context.l10n.criticalityHighShort,
        Theme.of(context).colorScheme.error,
      ),
      'low' => (
        context.l10n.criticalityLowShort,
        Theme.of(context).colorScheme.tertiary,
      ),
      _ => ('', Theme.of(context).colorScheme.outline),
    };
    if (label.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withAlpha(30),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withAlpha(80)),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color),
      ),
    );
  }
}

class _SectionLoading extends StatelessWidget {
  const _SectionLoading({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        const LinearProgressIndicator(),
      ],
    );
  }
}

class _SectionError extends StatelessWidget {
  const _SectionError({required this.title, required this.error});
  final String title;
  final Object error;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          context.l10n.loadFailed('$error'),
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ],
    );
  }
}
