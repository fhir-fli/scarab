import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter/rendering.dart' show RenderSliverMultiBoxAdaptor;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/patient_facts.dart';
import 'package:scarab/core/fhir/patient_list_service.dart';
import 'package:scarab/core/fhir/registration.dart';
import 'package:scarab/core/routing/router.gr.dart';
import 'package:scarab/core/security/access.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/features/messaging/conversations.dart';
import 'package:scarab/features/messaging/messages_pane.dart';
import 'package:scarab/features/patient_list_hub/screens/register_screen.dart';
import 'package:scarab/features/patient_list_hub/widgets/create_list_dialog.dart';
import 'package:scarab/features/patient_list_hub/widgets/lock_dialog.dart';
import 'package:scarab/features/patient_list_hub/widgets/patient_views.dart';
import 'package:scarab/features/settings/screens/settings_screen.dart';
import 'package:scarab/features/sync/sync_words.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';
import 'package:scarab/shared/providers/store_provider.dart';
import 'package:scarab/shared/widgets/text_menu.dart';

/// Patients and lists (the-tinkering patients-v15, accepted 2026-12-13).
///
/// Patients: one search box over everyone on this phone, narrowing as you
/// type; each row shows what the search matches (name, also known as,
/// born, sex, where they live, phone, number, caregiver). A tap opens the
/// row in place: what tells people apart, then where to go.
///
/// Lists: the person's own lists. For a clinician, a patient on a list
/// opens their chart; for others, it opens in place.
///
/// Messages (the-tinkering messages-v1; Grey chose a third destination
/// 2026-12-18; scarab SCREEN-MESSAGING.md), for whoever may read
/// Communication: the conversations, with the unread count on the tab.
@RoutePage()
class PatientListHubScreen extends ConsumerStatefulWidget {
  const PatientListHubScreen({super.key});

  @override
  ConsumerState<PatientListHubScreen> createState() => _HubState();
}

enum _Tab { patients, lists, messages }

class _HubState extends ConsumerState<PatientListHubScreen> {
  _Tab _tab = _Tab.patients;

  /// The patient opened in place, on any pane.
  String? _openId;

  /// The list shown, on the Lists tab.
  String? _listId;

  /// Adding patients to [_listId].
  bool _adding = false;
  String _addQuery = '';
  final _search = TextEditingController();
  final _addSearch = TextEditingController();

  /// Messages keeps its open conversation and search when the tab
  /// changes (Material 3 navigation bar: "an app that requires frequent
  /// switching between sections should preserve each section's state").
  String? _convoId;
  final _msgSearch = TextEditingController();
  final _msgScroll = ScrollController();

  /// Patients and the Lists index, so re-selecting the tab can take them
  /// back to the top as Messages does.
  final _patientsScroll = ScrollController();
  final _listsScroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _search.text = ref.read(patientSearchQueryProvider);
  }

  @override
  void dispose() {
    _search.dispose();
    _addSearch.dispose();
    _msgSearch.dispose();
    _msgScroll.dispose();
    _patientsScroll.dispose();
    _listsScroll.dispose();
    super.dispose();
  }

  DateTime get _today => ref.read(clockProvider)();

  void _toggle(PatientFacts p) => setState(() {
    _openId = _openId == p.id ? null : p.id;
    // patients-v15 openPatient: the note stays only on the new patient.
    if (_justRegistered != _openId) _justRegistered = null;
  });

  /// The patient just registered: their opened row says to tell them
  /// their number (patients-v15 justReg).
  String? _justRegistered;

  void _snack(String text, {Duration? duration}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          duration: duration ?? const Duration(milliseconds: 4000),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final width = MediaQuery.sizeOf(context).width;
    final medium = width >= tableWidth;
    final wide = width >= listDetailWidth;
    final tabs = [_Tab.patients, _Tab.lists, if (_mayMessage) _Tab.messages];
    // Someone who may not read Communication never sees Messages.
    if (!tabs.contains(_tab)) _tab = _Tab.patients;
    final pane = switch (_tab) {
      _Tab.messages => _messagesPane(context, wide: wide),
      _Tab.patients => _patientsPane(context),
      _Tab.lists when _listId != null && _adding => _addPane(context),
      _Tab.lists when _listId != null => _onePane(context),
      _Tab.lists => _listsPane(context),
    };
    final fab = _fab(context, extended: !medium);
    void go(int i) {
      final to = tabs[i];
      // Material 3: "Re-selecting the currently active destination should
      // reset the scroll position to the top of the page."
      // Inside one list, re-selecting Lists goes back to the index first.
      final top = switch (to) {
        _ when to != _tab => null,
        _Tab.messages => _msgScroll,
        _Tab.patients => _patientsScroll,
        _Tab.lists when _listId == null => _listsScroll,
        _Tab.lists => null,
      };
      if (top != null) {
        if (top.hasClients) {
          top.animateTo(
            0,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
        }
        if (to == _Tab.messages) return;
      }
      setState(() {
        _tab = to;
        _listId = null;
        _adding = false;
        _openId = null;
      });
    }

    final unread = _mayMessage
        ? unreadTotal(ref.watch(conversationsProvider))
        : 0;
    // The count shows until Messages is open (Material 3 badges: "hide the
    // badge once the destination has been selected").
    final counted = unread > 0 && _tab != _Tab.messages;
    Widget messagesIcon(IconData icon, {Key? key}) => ExcludeSemantics(
      key: key,
      child: Badge.count(
        count: unread,
        isLabelVisible: counted,
        child: Icon(icon),
      ),
    );
    final destinations = [
      (Icons.person_outline, Icons.person, l.ptPatients, null),
      (Icons.list, Icons.list, l.ptLists, null),
      if (_mayMessage)
        (
          Icons.chat_outlined,
          Icons.chat,
          l.msgMessages,
          counted ? l.msgTabUnread(unread) : null,
        ),
    ];
    final messagesOpen = _tab == _Tab.messages && _convoId != null;
    final messagesPlace = _mayMessage
        ? MaterialLocalizations.of(context).tabLabel(
            tabIndex: tabs.indexOf(_Tab.messages) + 1,
            tabCount: tabs.length,
          )
        : '';
    if (!medium) {
      if (messagesOpen) {
        // A phone: the conversation fills the screen, with back; the
        // phone's own back goes back to the list too.
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) setState(() => _convoId = null);
          },
          child: Scaffold(body: SafeArea(child: pane)),
        );
      }
      return Scaffold(
        body: SafeArea(child: pane),
        floatingActionButton: fab,
        bottomNavigationBar: NavigationBar(
          selectedIndex: tabs.indexOf(_tab),
          onDestinationSelected: go,
          destinations: [
            for (final (icon, selected, label, spoken) in destinations)
              if (label == l.msgMessages && spoken != null)
                // NavigationDestination's label is plain text, so with a
                // count the whole destination is said as the rail says it:
                // "Messages, 4 unread", then its place among the tabs.
                Semantics(
                  container: true,
                  button: true,
                  selected: false,
                  label: [spoken, messagesPlace].join('\n'),
                  onTap: () => go(tabs.indexOf(_Tab.messages)),
                  child: ExcludeSemantics(
                    child: NavigationDestination(
                      icon: messagesIcon(
                        icon,
                        key: const ValueKey('open-messaging'),
                      ),
                      selectedIcon: messagesIcon(selected),
                      label: label,
                    ),
                  ),
                )
              else if (label == l.msgMessages)
                NavigationDestination(
                  icon: messagesIcon(
                    icon,
                    key: const ValueKey('open-messaging'),
                  ),
                  selectedIcon: messagesIcon(selected),
                  label: label,
                )
              else
                NavigationDestination(
                  icon: Icon(icon),
                  selectedIcon: Icon(selected),
                  label: label,
                ),
          ],
        ),
      );
    }
    return Scaffold(
      body: SafeArea(
        child: Row(
          children: [
            NavigationRail(
              selectedIndex: tabs.indexOf(_tab),
              onDestinationSelected: go,
              labelType: NavigationRailLabelType.all,
              leading: fab,
              destinations: [
                for (final (icon, selected, label, spoken) in destinations)
                  if (label == l.msgMessages)
                    NavigationRailDestination(
                      icon: messagesIcon(
                        icon,
                        key: const ValueKey('open-messaging'),
                      ),
                      selectedIcon: messagesIcon(selected),
                      label: Text(label, semanticsLabel: spoken),
                    )
                  else
                    NavigationRailDestination(
                      icon: Icon(icon),
                      selectedIcon: Icon(selected),
                      label: Text(label),
                    ),
              ],
            ),
            Expanded(child: pane),
          ],
        ),
      ),
    );
  }

  /// New patient on Patients (patients-v12: "new patient is a button in
  /// the corner"), for someone whose roles may register; New list on the
  /// Lists tab; Add patients on a list.
  Widget? _fab(BuildContext context, {required bool extended}) {
    final l = context.l10n;
    // Start chat comes with the screen for picking people, designed next.
    if (_tab == _Tab.messages) return null;
    if (_adding) return null;
    if (_tab == _Tab.patients && !_mayRegister) return null;
    final (icon, label, onPressed) = _tab == _Tab.patients
        ? (
            Icons.person_add_alt_1,
            l.ptNewPatient,
            () => unawaited(_register(ref.read(patientSearchQueryProvider))),
          )
        : _listId == null
        ? (Icons.add, l.ptNewList, () => unawaited(_newList()))
        : (
            Icons.person_add_alt,
            l.ptAddPatients,
            () => setState(() {
              _adding = true;
              _addQuery = '';
              _addSearch.clear();
            }),
          );
    return extended
        ? FloatingActionButton.extended(
            heroTag: null,
            onPressed: onPressed,
            icon: Icon(icon),
            label: Text(label),
          )
        : FloatingActionButton(
            heroTag: null,
            tooltip: label,
            onPressed: onPressed,
            child: Icon(icon),
          );
  }

  // ---- Patients ----

  Widget _patientsPane(BuildContext context) {
    final l = context.l10n;
    final query = ref.watch(patientSearchQueryProvider);
    final hits = ref.watch(patientHitsProvider);
    final all = ref.watch(allPatientsProvider).value ?? const [];
    return CustomScrollView(
      controller: _patientsScroll,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: _SearchBox(
              controller: _search,
              hint: l.ptSearchHint,
              label: l.ptSearchLabel,
              onChanged: (q) {
                ref.read(patientSearchQueryProvider.notifier).update(q);
                setState(() => _openId = null);
              },
              trailing: [_AccountButton(onSettings: _settings)],
            ),
          ),
        ),
        const SliverToBoxAdapter(child: RefusedBanner()),
        ...hits.when(
          loading: () => [
            const SliverToBoxAdapter(child: LinearProgressIndicator()),
          ],
          error: (e, _) => [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(l.errorDetail('$e')),
              ),
            ),
          ],
          data: (found) => [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 4, 0),
                // The sync words beside the count, scrolling away with the
                // list (UI-EVIDENCE §16: Simple's line sits above its
                // patient list); they wrap under it when there is no room.
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 16,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          query.trim().isEmpty
                              ? l.ptOnPhone(found.length)
                              : l.ptFound(found.length),
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                    ),
                    if (query.trim().isEmpty) const SyncLine(),
                  ],
                ),
              ),
            ),
            if (found.isEmpty)
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        query.trim().isEmpty
                            ? l.ptNoneYet
                            : l.ptNoneFound(query.trim()),
                      ),
                    ),
                    // patients-v15: the search carried into the form.
                    if (query.trim().isNotEmpty && _mayRegister)
                      ListTile(
                        leading: const Icon(Icons.person_add_alt_1),
                        title: Text(l.ptRegisterQuery(query.trim())),
                        onTap: () => unawaited(_register(query)),
                      ),
                  ],
                ),
              )
            else
              _patients(context, found, all, RowActions(onTap: _toggle)),
            const SliverToBoxAdapter(child: SizedBox(height: 96)),
          ],
        ),
      ],
    );
  }

  /// [hits] as a table or a phone's list (a sliver: only the rows on
  /// screen are built), with similar names marked among them; a patient
  /// opened in place shows similar names among [all].
  Widget _patients(
    BuildContext context,
    List<SearchHit> hits,
    List<PatientFacts> all,
    RowActions actions,
  ) {
    // Worked out once for each list of hits, not on every redraw (a row
    // opened or closed redraws the list).
    final similar = _similarOf[hits] ??= similarAmong([
      for (final h in hits) h.patient,
    ]);
    final wide = MediaQuery.sizeOf(context).width >= tableWidth;
    Widget opened(PatientFacts p, RowLayout layout) => _Opened(
      key: _openedKey,
      patient: p,
      layout: layout,
      all: all,
      justRegistered: p.id == _justRegistered,
      onChart: () => _openChart(p.id),
      onAddToList: () => unawaited(_pickLists(p)),
    );
    return wide
        ? PatientTable(
            hits: hits,
            similar: similar,
            today: _today,
            actions: actions,
            openId: _openId,
            opened: opened,
            rowsKey: _rowsKey,
          )
        : PatientTiles(
            hits: hits,
            similar: similar,
            today: _today,
            actions: actions,
            openId: _openId,
            opened: opened,
            rowsKey: _rowsKey,
          );
  }

  void _openChart(String patientId) {
    final navLog = ref.read(navigationLogProvider);
    if (navLog != null) {
      navLog.pushedPatientIds.add(patientId);
    } else {
      unawaited(context.router.push(ChartRoute(patientId: patientId)));
    }
  }

  /// Whether the person may read Communication: who sees Messages
  /// (access.dart; Miami screens 2026-12-18: decide by the permission,
  /// not the role's name).
  bool get _mayMessage =>
      ref.read(fhirStoreProvider).allows(Interaction.read, 'Communication');

  // ---- Messages ----

  Widget _messagesPane(BuildContext context, {required bool wide}) {
    final l = context.l10n;
    final list = ConversationList(
      controller: _msgScroll,
      query: _msgSearch.text,
      openId: wide ? _convoId : null,
      onOpen: (id) => setState(() => _convoId = id),
      // The list only, never an open chat, where it would read as a
      // message refused (Tremulator, 2026-12-19).
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SearchBox(
            key: const ValueKey('conversation-search'),
            controller: _msgSearch,
            hint: l.msgSearchHint,
            label: l.msgSearchLabel,
            onChanged: (_) => setState(() {}),
            trailing: [_AccountButton(onSettings: _settings)],
          ),
          const RefusedBanner(padding: EdgeInsets.only(top: 8)),
        ],
      ),
    );
    if (wide) {
      // Material 3 list-detail: the list beside the open conversation.
      return Row(
        children: [
          SizedBox(width: listPaneWidth, child: list),
          const VerticalDivider(width: 1),
          Expanded(
            child: _convoId == null
                ? Center(child: Text(l.msgPick))
                : ConversationPane(conversationId: _convoId!),
          ),
        ],
      );
    }
    if (_convoId != null) {
      return ConversationPane(
        conversationId: _convoId!,
        back: BackButton(onPressed: () => setState(() => _convoId = null)),
      );
    }
    return list;
  }

  /// Whether the person's roles let them register a patient.
  bool get _mayRegister =>
      ref.read(fhirStoreProvider).allows(Interaction.create, 'Patient');

  /// The register form, filled from [query]; then the patient's row,
  /// opened (patients-v15 commit and dupSame).
  Future<void> _register(String query) async {
    final l = context.l10n;
    final all = await ref.read(allPatientsProvider.future);
    if (!mounted) return;
    final outcome = await Navigator.of(context).push(
      MaterialPageRoute<RegisterOutcome>(
        fullscreenDialog: true,
        builder: (_) => RegisterScreen(
          form: RegisterForm.fromSearch(query),
          all: all,
        ),
      ),
    );
    if (outcome == null || !mounted) return;
    if (outcome is NewPatient) ref.invalidate(allPatientsProvider);
    _search.clear();
    ref.read(patientSearchQueryProvider.notifier).update('');
    setState(() {
      _tab = _Tab.patients;
      _listId = null;
      _adding = false;
      _openId = outcome.patientId;
      _justRegistered = outcome is NewPatient ? outcome.patientId : null;
    });
    if (outcome case NewPatient(:final name, :final number)) {
      // patients-v15 snack(): six seconds.
      _snack(
        l.rgRegistered(name, number),
        duration: const Duration(seconds: 6),
      );
    }
    // Scroll the opened row into view once it is drawn.
    await _revealOpened(await ref.read(patientHitsProvider.future));
  }

  /// Scrolls the patient opened in place into view. Only the rows near the
  /// screen are built, so a row further down is first brought near: from
  /// the rows built, where they sit and how tall they are, the list jumps
  /// to where the patient's row should be, and looks again.
  Future<void> _revealOpened(List<SearchHit> hits) async {
    final at = hits.indexWhere((h) => h.patient.id == _openId);
    if (at < 0) return;
    for (var tries = 0; tries < 8 && mounted; tries++) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final opened = _openedKey.currentContext;
      if (opened != null && opened.mounted) {
        await Scrollable.ensureVisible(opened, alignment: 0.1);
        return;
      }
      final rows = _rowsKey.currentContext?.findRenderObject();
      if (rows is! RenderSliverMultiBoxAdaptor || !_patientsScroll.hasClients) {
        return;
      }
      final first = rows.firstChild;
      final last = rows.lastChild;
      if (first == null || last == null) return;
      final lo = rows.indexOf(first);
      final hi = rows.indexOf(last);
      final loAt = rows.childScrollOffset(first)!;
      final perRow = hi > lo
          ? (rows.childScrollOffset(last)! - loAt) / (hi - lo)
          : first.size.height;
      final position = _patientsScroll.position;
      _patientsScroll.jumpTo(
        (rows.constraints.precedingScrollExtent + loAt + (at - lo) * perRow)
            .clamp(0, position.maxScrollExtent)
            .toDouble(),
      );
    }
  }

  /// The Patients list's rows ([_revealOpened]).
  final GlobalKey _rowsKey = GlobalKey();

  /// The patient opened in place, to scroll to.
  final GlobalKey _openedKey = GlobalKey();

  /// The similar names among each list of hits shown ([_patients]).
  final _similarOf = Expando<Map<String, List<String>>>('similar names');

  // People on this phone is in Settings (the-tinkering join-v2).
  void _settings() => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));

  // ---- Lists ----

  Widget _listsPane(BuildContext context) {
    final l = context.l10n;
    final lists = ref.watch(patientListsProvider);
    return CustomScrollView(
      controller: _listsScroll,
      slivers: [
        SliverToBoxAdapter(
          child: _Bar(
            title: l.ptLists,
            actions: [_AccountButton(onSettings: _settings)],
          ),
        ),
        const SliverToBoxAdapter(child: RefusedBanner()),
        SliverToBoxAdapter(
          child: lists.when(
            loading: () => const LinearProgressIndicator(),
            error: (e, _) => Padding(
              padding: const EdgeInsets.all(16),
              child: Text(l.errorDetail('$e')),
            ),
            data: (lists) => lists.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(l.ptNoLists),
                  )
                : Column(
                    children: [
                      for (final list in lists)
                        ListTile(
                          leading: const Icon(Icons.list),
                          title: Text(_title(l, list)),
                          subtitle: Text(
                            l.ptListCount(list.entry?.length ?? 0),
                          ),
                          onTap: () => setState(() {
                            _listId = list.id?.valueString;
                            _openId = null;
                          }),
                        ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }

  String _title(AppLocalizations l, FhirList list) =>
      list.title?.valueString ?? l.untitled;

  FhirList? _shownList() => ref
      .watch(patientListsProvider)
      .value
      ?.where((x) => x.id?.valueString == _listId)
      .firstOrNull;

  /// The patients on [list], in name order; a reference to a patient not
  /// on this phone is left out.
  ///
  /// Kept while the list and everyone on the phone stay the same, so a
  /// row opened or closed does not search again.
  List<SearchHit> _onList(FhirList list, List<PatientFacts> all) {
    final kept = _onListKept;
    if (kept != null && identical(kept.$1, list) && identical(kept.$2, all)) {
      return kept.$3;
    }
    final ids = {
      for (final e in list.entry ?? <ListEntry>[])
        e.item.reference?.valueString?.replaceFirst('Patient/', ''),
    };
    final hits = searchPatients(
      all.where((p) => ids.contains(p.id)),
      '',
      _today,
    );
    _onListKept = (list, all, hits);
    return hits;
  }

  (FhirList, List<PatientFacts>, List<SearchHit>)? _onListKept;

  /// The patients who may be added to a list, as [_addPane] last searched
  /// them: the list, everyone, the search, and what it found.
  (FhirList, List<PatientFacts>, String, List<SearchHit>)? _toAddKept;

  Widget _onePane(BuildContext context) {
    final l = context.l10n;
    final list = _shownList();
    final all = ref.watch(allPatientsProvider).value;
    if (list == null || all == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final name = _title(l, list);
    final hits = _onList(list, all);
    final chart = ref.watch(opensChartsProvider);
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: _Bar(
            title: name,
            back: IconButton(
              tooltip: l.ptBackToLists,
              icon: const BackButtonIcon(),
              onPressed: () => setState(() {
                _listId = null;
                _openId = null;
              }),
            ),
            actions: [
              IconButton(
                tooltip: l.ptDeleteList,
                icon: const Icon(Icons.delete_outline),
                onPressed: () => unawaited(_deleteList(list, hits.length)),
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(l.ptListCount(hits.length)),
          ),
        ),
        if (hits.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(l.ptListEmpty),
            ),
          )
        else
          _patients(
            context,
            hits,
            all,
            RowActions(
              // A clinician has this list to treat them: the chart.
              onTap: chart ? (p) => _openChart(p.id) : _toggle,
              expands: !chart,
              trailing: (p) => IconButton(
                tooltip: l.ptRemoveFrom(shownName(l, p)),
                icon: const Icon(Icons.close),
                onPressed: () => unawaited(_remove(list, p)),
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 96)),
      ],
    );
  }

  Widget _addPane(BuildContext context) {
    final l = context.l10n;
    final list = _shownList();
    final all = ref.watch(allPatientsProvider).value;
    if (list == null || all == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final kept = _toAddKept;
    final List<SearchHit> hits;
    if (kept != null &&
        identical(kept.$1, list) &&
        identical(kept.$2, all) &&
        kept.$3 == _addQuery) {
      hits = kept.$4;
    } else {
      final on = {for (final h in _onList(list, all)) h.patient.id};
      hits = searchPatients(
        all.where((p) => !on.contains(p.id)),
        _addQuery,
        _today,
      );
      _toAddKept = (list, all, _addQuery, hits);
    }
    final q = _addQuery.trim();
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: _Bar(
            title: l.ptAddTo(_title(l, list)),
            back: IconButton(
              tooltip: l.ptDoneAdding,
              icon: const BackButtonIcon(),
              onPressed: () => setState(() => _adding = false),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _SearchBox(
              controller: _addSearch,
              hint: l.ptSearchHint,
              label: l.ptSearchToAdd,
              onChanged: (v) {
                if (v.trim() != _addQuery.trim()) {
                  logPatientSearch(ref.read(chartLogProvider), v);
                }
                setState(() => _addQuery = v);
              },
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(l.ptTapToAdd),
          ),
        ),
        if (hits.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(q.isEmpty ? l.ptNoneToAdd : l.ptNoneFoundAdd(q)),
            ),
          )
        else
          _patients(
            context,
            hits,
            all,
            RowActions(
              expands: false,
              onTap: (p) => unawaited(_add(list, p)),
            ),
          ),
      ],
    );
  }

  PatientListService get _lists => ref.read(patientListServiceProvider);

  Future<void> _add(FhirList list, PatientFacts p) async {
    final l = context.l10n;
    await _lists.addPatientToList(
      listId: list.id!.valueString!,
      patientId: p.id,
    );
    ref.invalidate(patientListsProvider);
    if (mounted) _snack(l.ptAdded(shownName(l, p), _title(l, list)));
  }

  Future<void> _remove(FhirList list, PatientFacts p) async {
    final l = context.l10n;
    final name = shownName(l, p);
    final yes = await _confirm(
      l.ptRemoveTitle(name),
      l.ptRemoveBody(_title(l, list)),
      l.ptRemove,
    );
    if (!yes) return;
    await _lists.removePatientFromList(
      listId: list.id!.valueString!,
      patientId: p.id,
    );
    ref.invalidate(patientListsProvider);
    if (mounted) _snack(l.ptRemoved(name, _title(l, list)));
  }

  Future<void> _deleteList(FhirList list, int count) async {
    final l = context.l10n;
    final name = _title(l, list);
    final yes = await _confirm(
      l.ptDeleteTitle(name),
      l.ptDeleteBody(count),
      l.delete,
    );
    if (!yes) return;
    await _lists.deleteList(listId: list.id!.valueString!);
    ref.invalidate(patientListsProvider);
    if (!mounted) return;
    setState(() => _listId = null);
    _snack(l.ptDeleted(name));
  }

  Future<bool> _confirm(String title, String body, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(context.l10n.cancel),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(yes),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _newList() async {
    final l = context.l10n;
    final lists = await ref.read(patientListsProvider.future);
    if (!mounted) return;
    final name = await showDialog<String>(
      context: context,
      builder: (_) => CreateListDialog(
        taken: [for (final x in lists) _title(l, x)],
      ),
    );
    if (name == null) return;
    final made = await _lists.createList(
      name: name,
      practitionerId: ref.read(currentPractitionerIdProvider),
    );
    ref.invalidate(patientListsProvider);
    if (!mounted) return;
    setState(() => _listId = made.id?.valueString);
    _snack(l.ptListCreated(name));
  }

  /// Add to list: every list, ticked when the patient is on it.
  Future<void> _pickLists(PatientFacts p) async {
    final l = context.l10n;
    final lists = await ref.read(patientListsProvider.future);
    if (!mounted) return;
    bool has(FhirList x) => (x.entry ?? []).any(
      (e) => e.item.reference?.valueString == 'Patient/${p.id}',
    );
    final chosen = await showDialog<Set<String>>(
      context: context,
      builder: (_) => _PickLists(
        patient: shownName(l, p),
        lists: [for (final x in lists) (x.id!.valueString!, _title(l, x))],
        on: {
          for (final x in lists)
            if (has(x)) x.id!.valueString!,
        },
      ),
    );
    if (chosen == null) return;
    for (final x in lists) {
      final id = x.id!.valueString!;
      if (chosen.contains(id) && !has(x)) {
        await _lists.addPatientToList(listId: id, patientId: p.id);
      } else if (!chosen.contains(id) && has(x)) {
        await _lists.removePatientFromList(listId: id, patientId: p.id);
      }
    }
    ref.invalidate(patientListsProvider);
    if (mounted) _snack(l.ptListsUpdated);
  }
}

/// A Material 3 search bar.
class _SearchBox extends StatelessWidget {
  const _SearchBox({
    super.key,
    required this.controller,
    required this.hint,
    required this.label,
    required this.onChanged,
    this.trailing = const [],
  });

  final TextEditingController controller;
  final String hint;
  final String label;
  final ValueChanged<String> onChanged;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Semantics(
        label: label,
        child: SearchBar(
          contextMenuBuilder: scarabTextMenu,
          controller: controller,
          hintText: hint,
          elevation: const WidgetStatePropertyAll(0),
          leading: const Icon(Icons.search),
          onChanged: onChanged,
          trailing: [
            if (controller.text.isNotEmpty)
              IconButton(
                tooltip: l.ptClearSearch,
                icon: const Icon(Icons.close),
                onPressed: () {
                  controller.clear();
                  onChanged('');
                },
              ),
            ...trailing,
          ],
        ),
      ),
    );
  }
}

/// A pane's top bar: back, title, actions.
class _Bar extends StatelessWidget {
  const _Bar({required this.title, this.back, this.actions = const []});

  final String title;
  final Widget? back;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 8, 8),
      child: Row(
        children: [
          ?back,
          Expanded(
            child: Padding(
              padding: EdgeInsetsDirectional.only(start: back == null ? 12 : 4),
              child: Semantics(
                header: true,
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

/// The signed-in person's initials; its menu names them and offers People
/// and Lock.
class _AccountButton extends ConsumerWidget {
  const _AccountButton({required this.onSettings});

  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final name = ref.watch(signedInNameProvider) ?? '';
    final initials = name
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .map((w) => w[0].toUpperCase())
        .take(2)
        .join();
    return MenuAnchor(
      menuChildren: [
        MenuItemButton(child: Text(name)),
        MenuItemButton(
          leadingIcon: const Icon(Icons.settings_outlined),
          onPressed: onSettings,
          child: Text(l.settingsTitle),
        ),
        MenuItemButton(
          leadingIcon: const Icon(Icons.lock_outline),
          onPressed: () => unawaited(lockAsking(context, ref)),
          child: Text(l.hubLock),
        ),
      ],
      builder: (context, menu, _) => IconButton(
        key: const ValueKey('account-menu'),
        tooltip: l.ptAccount(name),
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
        icon: CircleAvatar(
          radius: 15,
          child: Text(
            initials,
            style: Theme.of(context).textTheme.labelMedium,
          ),
        ),
      ),
    );
  }
}

/// A patient opened in place: only what tells people apart and is not in
/// their row, then where to go (patients-v15 expandHtml). Start visit is
/// left out until the visit screens are built.
class _Opened extends ConsumerWidget {
  const _Opened({
    super.key,
    required this.patient,
    required this.layout,
    required this.all,
    required this.onChart,
    required this.onAddToList,
    this.justRegistered = false,
  });

  final PatientFacts patient;

  /// How its row is drawn: the opened row adds what that row leaves out.
  final RowLayout layout;
  final List<PatientFacts> all;
  final VoidCallback onChart;
  final VoidCallback onAddToList;

  /// Just registered: say to tell them their number.
  final bool justRegistered;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final p = patient;
    final phone = layout == RowLayout.rows;
    final roomy = layout == RowLayout.roomyTable;
    final scheme = Theme.of(context).colorScheme;
    final lists = ref.watch(patientListsProvider).value ?? const [];
    final on = [
      for (final x in lists)
        if ((x.entry ?? []).any(
          (e) => e.item.reference?.valueString == 'Patient/${p.id}',
        ))
          x.title?.valueString ?? l.untitled,
    ];
    final similar = [
      for (final x in all)
        if (x.id != p.id && x.name != null && p.name != null && x.similarTo(p))
          x.name!,
    ];
    final facts = <(String, String)>[
      if (phone) (l.ptFactPhone, p.phone ?? l.ptNotRecorded),
      if (phone && p.aka.isNotEmpty) (l.ptFactAka, p.aka.join(', ')),
      if (!roomy && p.caregivers.isNotEmpty)
        (l.ptFactCaregiver, p.caregivers.join(', ')),
      if (p.twin) (l.ptFactTwin, l.ptYes),
      if (similar.isNotEmpty) (l.ptFactSimilar, similar.join(', ')),
      (l.ptFactLists, on.isEmpty ? l.ptNoList : on.join('\n')),
    ];
    final text = Theme.of(context).textTheme;
    final number = p.number;
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (justRegistered && number != null)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text.rich(
              TextSpan(
                children: [
                  for (final (i, part)
                      in l.ptTellNumber('\u0000').split('\u0000').indexed) ...[
                    if (i > 0)
                      TextSpan(
                        text: number,
                        style: numberStyle(text.bodyMedium),
                      ),
                    TextSpan(text: part),
                  ],
                ],
              ),
              style: text.bodyMedium,
            ),
          ),
        LayoutBuilder(
          builder: (context, box) => Wrap(
            spacing: 16,
            children: [
              for (final (k, v) in facts)
                ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: phone ? (box.maxWidth - 16) / 2 : 172,
                    maxWidth: phone ? (box.maxWidth - 16) / 2 : 260,
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: scheme.outlineVariant),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          k,
                          style: text.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        Text(v, style: text.bodyLarge),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (ref.watch(opensChartsProvider))
              FilledButton.tonal(
                onPressed: onChart,
                child: Text(l.ptOpenChart),
              ),
            TextButton.icon(
              onPressed: onAddToList,
              icon: const Icon(Icons.playlist_add),
              label: Text(l.ptAddToList),
            ),
          ],
        ),
      ],
    );
    return Container(
      color: scheme.surfaceContainerLow,
      padding: EdgeInsetsDirectional.fromSTEB(phone ? 16 : 88, 16, 16, 16),
      child: phone
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PatientPhoto(p, size: 80),
                const SizedBox(height: 16),
                body,
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PatientPhoto(p, size: 120),
                const SizedBox(width: 24),
                Expanded(child: body),
              ],
            ),
    );
  }
}

/// Add to list: a tick for each list.
class _PickLists extends StatefulWidget {
  const _PickLists({
    required this.patient,
    required this.lists,
    required this.on,
  });

  final String patient;
  final List<(String, String)> lists;
  final Set<String> on;

  @override
  State<_PickLists> createState() => _PickListsState();
}

class _PickListsState extends State<_PickLists> {
  late final Set<String> _on = {...widget.on};

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      title: Text(l.ptAddToList),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.patient),
            if (widget.lists.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(l.ptNoLists),
              ),
            for (final (id, title) in widget.lists)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _on.contains(id),
                title: Text(title),
                onChanged: (v) =>
                    setState(() => v! ? _on.add(id) : _on.remove(id)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _on),
          child: Text(l.ptSave),
        ),
      ],
    );
  }
}
