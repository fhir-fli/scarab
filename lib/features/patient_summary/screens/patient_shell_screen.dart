import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/routing/router.gr.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';
import 'package:scarab/shared/providers/patient_provider.dart';
import 'package:scarab/shared/widgets/patient_banner.dart';

@RoutePage()
class PatientShellScreen extends ConsumerStatefulWidget {
  const PatientShellScreen({
    @PathParam('patientId') required this.patientId,
    super.key,
  });

  final String patientId;

  @override
  ConsumerState<PatientShellScreen> createState() => _PatientShellScreenState();
}

class _PatientShellScreenState extends ConsumerState<PatientShellScreen> {
  @override
  void initState() {
    super.initState();
    unawaited(
      Future.microtask(() async {
        await ref
            .read(currentPatientProvider.notifier)
            .select(widget.patientId);
        // Track as recently opened patient.
        ref.read(recentPatientsServiceProvider).addRecent(widget.patientId);
        ref.invalidate(recentPatientsProvider);
      }),
    );
  }

  static const _tabs = <_TabDefinition>[
    _TabDefinition('Summary', Icons.dashboard, PatientSummaryRoute()),
    _TabDefinition(
      'Problems',
      Icons.medical_information,
      ProblemListRoute(),
    ),
    _TabDefinition('Meds', Icons.medication, MedicationListRoute()),
    _TabDefinition(
      'Allergies',
      Icons.warning_amber,
      AllergyListRoute(),
    ),
    _TabDefinition('Vitals', Icons.monitor_heart, VitalsRoute()),
    _TabDefinition('Notes', Icons.note_alt, NotesListRoute()),
  ];

  @override
  Widget build(BuildContext context) {
    final patientAsync = ref.watch(currentPatientProvider);
    final isWide = MediaQuery.sizeOf(context).width >= 800;

    return patientAsync.when(
      data: (patient) {
        if (patient == null) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        if (isWide) {
          return _buildWideLayout(context, patient);
        }
        return _buildNarrowLayout(context, patient);
      },
      loading: () => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (error, _) => Scaffold(
        appBar: AppBar(
          leading: const AutoLeadingButton(),
          title: const Text('Patient'),
        ),
        body: Center(child: Text('Error loading patient: $error')),
      ),
    );
  }

  Widget _buildNarrowLayout(BuildContext context, Patient patient) {
    final tabsRouter = AutoTabsRouter.of(context, watch: true);

    return Scaffold(
      body: Column(
        children: [
          SafeArea(
            bottom: false,
            child: Row(
              children: [
                const AutoLeadingButton(),
                Expanded(child: PatientBanner(patient: patient)),
              ],
            ),
          ),
          const Expanded(child: AutoRouter()),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tabsRouter.activeIndex,
        onDestinationSelected: tabsRouter.setActiveIndex,
        destinations: _tabs
            .map(
              (t) => NavigationDestination(
                icon: Icon(t.icon),
                label: t.label,
              ),
            )
            .toList(),
      ),
    );
  }

  Widget _buildWideLayout(BuildContext context, Patient patient) {
    final tabsRouter = AutoTabsRouter.of(context, watch: true);

    return Scaffold(
      body: Column(
        children: [
          SafeArea(
            bottom: false,
            child: Row(
              children: [
                const AutoLeadingButton(),
                Expanded(child: PatientBanner(patient: patient)),
              ],
            ),
          ),
          Expanded(
            child: Row(
              children: [
                NavigationRail(
                  selectedIndex: tabsRouter.activeIndex,
                  onDestinationSelected: tabsRouter.setActiveIndex,
                  labelType: NavigationRailLabelType.all,
                  destinations: _tabs
                      .map(
                        (t) => NavigationRailDestination(
                          icon: Icon(t.icon),
                          label: Text(t.label),
                        ),
                      )
                      .toList(),
                ),
                const VerticalDivider(width: 1),
                const Expanded(child: AutoRouter()),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TabDefinition {
  const _TabDefinition(this.label, this.icon, this.route);
  final String label;
  final IconData icon;
  final PageRouteInfo route;
}
