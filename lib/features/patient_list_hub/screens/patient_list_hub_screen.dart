import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/routing/router.gr.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/features/auth/screens/sign_in_screens.dart';
import 'package:scarab/features/patient_list_hub/widgets/create_list_dialog.dart';
import 'package:scarab/features/patient_list_hub/widgets/list_options_sheet.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';
import 'package:scarab/shared/providers/store_provider.dart';
import 'package:scarab/shared/widgets/patient_row.dart';

@RoutePage()
class PatientListHubScreen extends ConsumerWidget {
  const PatientListHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listsAsync = ref.watch(patientListsProvider);
    final recentEntries = ref.watch(recentPatientsProvider);
    final searchQuery = ref.watch(patientSearchQueryProvider);
    final searchResultsAsync = ref.watch(patientSearchResultsProvider);
    final selectedIndex = ref.watch(selectedListIndexProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.appTitle),
        actions: [
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: context.l10n.hubNewList,
            onPressed: () => _showCreateDialog(context, ref),
          ),
          IconButton(
            icon: const Icon(Icons.people_outline),
            tooltip: context.l10n.hubPeople,
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const PeopleScreen()),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.lock_outline),
            tooltip: context.l10n.hubLock,
            onPressed: () =>
                unawaited(ref.read(sessionProvider.notifier).lock()),
          ),
        ],
      ),
      body: Column(
        children: [
          // Search bar.
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              decoration: InputDecoration(
                hintText: context.l10n.hubSearchHint,
                prefixIcon: const Icon(Icons.search),
                border: const OutlineInputBorder(),
              ),
              onChanged: (value) =>
                  ref.read(patientSearchQueryProvider.notifier).update(value),
            ),
          ),

          // Search results (shown when searching).
          if (searchQuery.length >= 2)
            _SearchResults(searchResultsAsync: searchResultsAsync),

          // Main content.
          Expanded(
            child: listsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) =>
                  Center(child: Text(context.l10n.errorDetail('$e'))),
              data: (lists) {
                if (lists.isEmpty && recentEntries.isEmpty) {
                  return _EmptyState(
                    onCreateList: () => _showCreateDialog(context, ref),
                  );
                }
                return _ListContent(
                  lists: lists,
                  selectedIndex: selectedIndex,
                  recentEntries: recentEntries,
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showCreateDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const CreateListDialog(),
    );
    if (name != null && name.isNotEmpty) {
      final service = ref.read(patientListServiceProvider);
      await service.createList(
        name: name,
        practitionerId: ref.read(currentPractitionerIdProvider),
      );
      ref.invalidate(patientListsProvider);
    }
  }
}

/// Navigate to a patient chart. Uses NavigationLog in tests,
/// AutoRoute in production.
void _navigateToPatient(BuildContext context, WidgetRef ref, String patientId) {
  final navLog = ref.read(navigationLogProvider);
  if (navLog != null) {
    navLog.pushedPatientIds.add(patientId);
  } else {
    // Navigation is fire and forget here; the caller is a tap handler with
    // nothing to await. unawaited says so deliberately rather than leaving a
    // dropped Future that reads like an oversight.
    unawaited(context.router.push(PatientShellRoute(patientId: patientId)));
  }
}

/// Extract patient ID from a FHIR reference string like 'Patient/p1'.
String _patientIdFromReference(String reference) {
  if (reference.startsWith('Patient/')) {
    return reference.substring('Patient/'.length);
  }
  return reference;
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onCreateList});

  final VoidCallback onCreateList;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.list_alt,
            size: 64,
            color: Theme.of(context).colorScheme.outline,
          ),
          const SizedBox(height: 16),
          Text(context.l10n.hubFirstList),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: onCreateList,
            icon: const Icon(Icons.add),
            label: Text(context.l10n.hubNewList),
          ),
        ],
      ),
    );
  }
}

class _ListContent extends ConsumerWidget {
  const _ListContent({
    required this.lists,
    required this.selectedIndex,
    required this.recentEntries,
  });

  final List<FhirList> lists;
  final int selectedIndex;
  final List<dynamic> recentEntries;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isWide = MediaQuery.sizeOf(context).width >= 800;

    if (isWide) {
      return Row(
        children: [
          SizedBox(
            width: 240,
            child: _ListSidebar(
              lists: lists,
              selectedIndex: selectedIndex,
              recentCount: recentEntries.length,
            ),
          ),
          const VerticalDivider(width: 1),
          Expanded(child: _SelectedListDetail(lists: lists)),
        ],
      );
    }

    // Narrow layout — show lists as a vertical list.
    return _NarrowLayout(
      lists: lists,
      recentCount: recentEntries.length,
    );
  }
}

class _ListSidebar extends ConsumerWidget {
  const _ListSidebar({
    required this.lists,
    required this.selectedIndex,
    required this.recentCount,
  });

  final List<FhirList> lists;
  final int selectedIndex;
  final int recentCount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListView(
      children: [
        if (lists.isNotEmpty)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 4),
            child: Text(
              context.l10n.hubMyLists,
              style: Theme.of(context).textTheme.labelMedium,
            ),
          ),
        for (var i = 0; i < lists.length; i++)
          ListTile(
            title: Text(lists[i].title?.valueString ?? context.l10n.untitled),
            selected: i == selectedIndex,
            onTap: () => ref.read(selectedListIndexProvider.notifier).update(i),
            onLongPress: () => _showListOptions(context, ref, lists[i]),
          ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.history),
          title: Text(context.l10n.hubRecent),
          trailing: recentCount > 0 ? Badge.count(count: recentCount) : null,
          onTap: () => ref.read(selectedListIndexProvider.notifier).update(-1),
          selected: selectedIndex == -1,
        ),
      ],
    );
  }

  Future<void> _showListOptions(
    BuildContext context,
    WidgetRef ref,
    FhirList list,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (_) => ListOptionsSheet(list: list),
    );
    ref.invalidate(patientListsProvider);
  }
}

class _SelectedListDetail extends ConsumerWidget {
  const _SelectedListDetail({required this.lists});

  final List<FhirList> lists;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedIndex = ref.watch(selectedListIndexProvider);

    if (selectedIndex == -1) {
      return const _RecentPatientsView();
    }

    if (selectedIndex >= lists.length) {
      return Center(child: Text(context.l10n.hubSelectList));
    }

    final list = lists[selectedIndex];
    final entries = list.entry ?? [];

    if (entries.isEmpty) {
      return Center(
        child: Text(
          context.l10n.hubListEmpty(
            list.title?.valueString ?? context.l10n.hubThisList,
          ),
          textAlign: TextAlign.center,
        ),
      );
    }

    return ListView.builder(
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final reference = entries[index].item.reference?.valueString ?? '';
        final patientId = _patientIdFromReference(reference);
        return _ResolvedPatientRow(patientId: patientId);
      },
    );
  }
}

class _ResolvedPatientRow extends ConsumerWidget {
  const _ResolvedPatientRow({required this.patientId});

  final String patientId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final patientAsync = ref.watch(patientByIdProvider(patientId));

    return patientAsync.when(
      data: (patient) => PatientRow(
        patient: patient,
        onTap: () => _navigateToPatient(context, ref, patientId),
      ),
      loading: () => ListTile(
        leading: const CircleAvatar(child: Icon(Icons.person)),
        title: Text(context.l10n.loading),
      ),
      error: (e, _) => ListTile(
        leading: const CircleAvatar(child: Icon(Icons.error)),
        title: Text(patientId),
        subtitle: Text(context.l10n.errorDetail('$e')),
      ),
    );
  }
}

class _RecentPatientsView extends ConsumerWidget {
  const _RecentPatientsView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recent = ref.watch(recentPatientsProvider);

    if (recent.isEmpty) {
      return Center(
        child: Text(context.l10n.hubNoRecent, textAlign: TextAlign.center),
      );
    }

    return ListView.builder(
      itemCount: recent.length,
      itemBuilder: (context, index) {
        final entry = recent[index];
        return _ResolvedPatientRow(patientId: entry.patientId);
      },
    );
  }
}

class _NarrowLayout extends ConsumerWidget {
  const _NarrowLayout({
    required this.lists,
    required this.recentCount,
  });

  final List<FhirList> lists;
  final int recentCount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DefaultTabController(
      length: lists.length + 1,
      child: Column(
        children: [
          TabBar(
            isScrollable: true,
            tabs: [
              for (final list in lists)
                Tab(text: list.title?.valueString ?? context.l10n.untitled),
              Tab(text: context.l10n.hubRecent),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                for (var i = 0; i < lists.length; i++)
                  _NarrowListView(list: lists[i]),
                const _RecentPatientsView(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NarrowListView extends ConsumerWidget {
  const _NarrowListView({required this.list});

  final FhirList list;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = list.entry ?? [];

    if (entries.isEmpty) {
      return Center(
        child: Text(
          context.l10n.hubListEmptyShort(
            list.title?.valueString ?? context.l10n.hubThisList,
          ),
        ),
      );
    }

    return ListView.builder(
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final reference = entries[index].item.reference?.valueString ?? '';
        final patientId = _patientIdFromReference(reference);
        return _ResolvedPatientRow(patientId: patientId);
      },
    );
  }
}

class _SearchResults extends ConsumerWidget {
  const _SearchResults({required this.searchResultsAsync});

  final AsyncValue<List<Patient>> searchResultsAsync;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return searchResultsAsync.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(8),
        child: LinearProgressIndicator(),
      ),
      error: (e, _) => Padding(
        padding: const EdgeInsets.all(8),
        child: Text(context.l10n.hubSearchError('$e')),
      ),
      data: (patients) {
        if (patients.isEmpty) {
          return Padding(
            padding: const EdgeInsets.all(8),
            child: Text(context.l10n.hubNoResults),
          );
        }
        return ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 300),
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: patients.length,
            itemBuilder: (context, index) {
              final patient = patients[index];
              final patientId = patient.id?.valueString ?? '';
              return PatientRow(
                patient: patient,
                onTap: () => _navigateToPatient(context, ref, patientId),
                trailing: IconButton(
                  icon: const Icon(Icons.playlist_add),
                  tooltip: context.l10n.hubAddToList,
                  onPressed: () => _addToCurrentList(context, ref, patientId),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Future<void> _addToCurrentList(
    BuildContext context,
    WidgetRef ref,
    String patientId,
  ) async {
    final listsAsync = ref.read(patientListsProvider);
    final selectedIndex = ref.read(selectedListIndexProvider);
    final lists = listsAsync.value ?? [];

    if (selectedIndex < 0 || selectedIndex >= lists.length) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.hubSelectListFirst)),
      );
      return;
    }

    final list = lists[selectedIndex];
    final listId = list.id?.valueString ?? '';
    final service = ref.read(patientListServiceProvider);
    await service.addPatientToList(listId: listId, patientId: patientId);
    ref.invalidate(patientListsProvider);
  }
}
