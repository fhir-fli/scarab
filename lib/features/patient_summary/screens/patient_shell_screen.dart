import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/routing/router.gr.dart';
import 'package:scarab/l10n/l10n.dart';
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
    _TabDefinition(_Tab.summary, Icons.dashboard, PatientSummaryRoute()),
    _TabDefinition(
      _Tab.problems,
      Icons.medical_information,
      ProblemListRoute(),
    ),
    _TabDefinition(_Tab.meds, Icons.medication, MedicationListRoute()),
    _TabDefinition(_Tab.allergies, Icons.warning_amber, AllergyListRoute()),
    _TabDefinition(_Tab.vitals, Icons.monitor_heart, VitalsRoute()),
    _TabDefinition(_Tab.notes, Icons.note_alt, NotesListRoute()),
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

        // The tabs are the shell route's children; AutoTabsRouter keeps one
        // live per tab and hands back the active one as [child].
        return AutoTabsRouter(
          routes: [for (final t in _tabs) t.route],
          builder: (context, child) => isWide
              ? _buildWideLayout(context, patient, child)
              : _buildNarrowLayout(context, patient, child),
        );
      },
      loading: () => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (error, _) => Scaffold(
        appBar: AppBar(
          leading: const AutoLeadingButton(),
          title: Text(context.l10n.patientTitle),
        ),
        body: Center(
          child: Text(context.l10n.patientLoadFailed('$error')),
        ),
      ),
    );
  }

  Widget _buildNarrowLayout(
    BuildContext context,
    Patient patient,
    Widget child,
  ) {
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
          Expanded(child: child),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tabsRouter.activeIndex,
        onDestinationSelected: tabsRouter.setActiveIndex,
        destinations: _tabs
            .map(
              (t) => NavigationDestination(
                icon: Icon(t.icon),
                label: t.label(context.l10n),
              ),
            )
            .toList(),
      ),
    );
  }

  Widget _buildWideLayout(
    BuildContext context,
    Patient patient,
    Widget child,
  ) {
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
                          label: Text(t.label(context.l10n)),
                        ),
                      )
                      .toList(),
                ),
                const VerticalDivider(width: 1),
                Expanded(child: child),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

enum _Tab { summary, problems, meds, allergies, vitals, notes }

class _TabDefinition {
  const _TabDefinition(this.tab, this.icon, this.route);
  final _Tab tab;
  final IconData icon;
  final PageRouteInfo route;

  String label(AppLocalizations l10n) => switch (tab) {
    _Tab.summary => l10n.tabSummary,
    _Tab.problems => l10n.tabProblems,
    _Tab.meds => l10n.tabMeds,
    _Tab.allergies => l10n.tabAllergies,
    _Tab.vitals => l10n.tabVitals,
    _Tab.notes => l10n.tabNotes,
  };
}
