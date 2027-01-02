import 'dart:async';
import 'dart:math' as math;

import 'package:auto_route/auto_route.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/routing/router.gr.dart';
import 'package:scarab/core/security/chart_audit.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/features/chart/allergy_record.dart';
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/features/chart/note_writer.dart';
import 'package:scarab/features/chart/widgets/allergy_form.dart';
import 'package:scarab/features/chart/widgets/chart_banner.dart';
import 'package:scarab/features/chart/widgets/chart_card.dart';
import 'package:scarab/features/chart/widgets/write_pane.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';
import 'package:scarab/shared/providers/store_provider.dart';

/// The pages of the chart, in menu order. Allergies is reached from the
/// banner only.
enum ChartSection {
  overview,
  notes,
  meds,
  history,
  studies,
  labs,
  micro,
  path,
  imaging,
  tracings,
  procedures,
  orders,
  demographics,
  allergies,
  editMenu,
}

const List<ChartSection> _studyGroups = [
  ChartSection.labs,
  ChartSection.micro,
  ChartSection.path,
  ChartSection.imaging,
  ChartSection.tracings,
];

/// The menu's groups, split by lines (Material 3 navigation drawer).
const List<List<ChartSection>> _groups = [
  [ChartSection.overview],
  [ChartSection.notes],
  [ChartSection.meds, ChartSection.history],
  [ChartSection.studies, ChartSection.procedures, ChartSection.orders],
  [ChartSection.demographics],
];

String sectionLabel(AppLocalizations l, ChartSection s) => switch (s) {
  ChartSection.overview => l.menuOverview,
  ChartSection.notes => l.menuNotes,
  ChartSection.meds => l.menuMeds,
  ChartSection.history => l.menuHistory,
  ChartSection.studies => l.menuStudies,
  ChartSection.labs => l.menuLabs,
  ChartSection.micro => l.menuMicro,
  ChartSection.path => l.menuPath,
  ChartSection.imaging => l.menuImaging,
  ChartSection.tracings => l.menuTracings,
  ChartSection.procedures => l.menuProcedures,
  ChartSection.orders => l.menuOrders,
  ChartSection.demographics => l.menuDemographics,
  ChartSection.allergies => l.sectionAllergies,
  ChartSection.editMenu => l.menuEdit,
};

/// Opens another page of the chart from inside a page (a procedure's note
/// link opens that note on Notes).
class ChartNav extends InheritedWidget {
  const ChartNav({
    required this.open,
    required super.child,
    this.copyIntoNote,
    this.allergies,
    super.key,
  });

  /// Opens [section]; on Notes, the note with id [note].
  final void Function(ChartSection section, {String? note}) open;

  /// Puts words copied from another note into the note being written,
  /// opening the note pane, marked with where they came from; false when
  /// the note cannot take them now (not yet back, or being signed).
  /// [from] is the id of the note they came from; [source] says it.
  final Future<bool> Function(
    List<Map<String, dynamic>> ops,
    String source, {
    required String from,
  })?
  copyIntoNote;

  /// The chart's allergy form, for the Allergies page's buttons.
  final AllergyDesk? allergies;

  static ChartNav of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ChartNav>()!;

  /// The chart's ChartNav, if this is inside a chart.
  static ChartNav? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ChartNav>();

  @override
  bool updateShouldNotify(ChartNav old) =>
      old.open != open ||
      old.copyIntoNote != copyIntoNote ||
      old.allergies != allergies;
}

/// Widths from the prototype: phone under 600, laptop over 1024; the menu
/// is 160 wide; the chart at most 1000 and the note pane at least 440.
const _phone = 600.0;
const _laptop = 1024.0;
const _menuWidth = 160.0;

/// The strip between the chart and the note, holding the drag handle:
/// Material 3's handle, 32 x 4 (Flutter bottom_sheet.dart _DragHandle).
const _handleHeight = 16.0;

/// The note's least height when the chart is above it: its title row (48),
/// tabs (48), four lines of the box with its padding (96 + 24) and the save
/// line (49), so none of them scrolls out of sight.
const _paneLeast = 265.0;
const _chartMax = 1000.0;
const _paneMin = 440.0;

/// One patient's chart: the banner on top, the menu of pages on the left,
/// the page, and a note pane docked beside it (laptop) or under it, never
/// over it, so the chart can be read while writing.
@RoutePage()
class ChartScreen extends ConsumerStatefulWidget {
  const ChartScreen({
    @PathParam('patientId') required this.patientId,
    super.key,
  });

  final String patientId;

  @override
  ConsumerState<ChartScreen> createState() => _ChartScreenState();
}

class _ChartScreenState extends ConsumerState<ChartScreen> {
  final _scaffold = GlobalKey<ScaffoldState>();
  // The page and the note move between layouts when the screen turns or
  // the window is resized: the keys carry them, with what was typed.
  final GlobalKey _pageKey = GlobalKey();
  final GlobalKey _paneKey = GlobalKey();
  ChartSection _section = ChartSection.overview;

  /// The page router, followed so the menu marks the page shown however it
  /// was opened (the menu, a link in a page, a deep link).
  StackRouter? _pages;
  var _studiesOpen = false;

  /// Null until the first layout: the pane starts open only where it fits
  /// beside the chart.
  bool? _writing;

  /// The note's share of the height under the banner, when the chart and
  /// the note are one above the other. Dragging the handle changes it.
  double _share = 0.5;

  /// The allergy form's share, in the same place: two thirds, as the
  /// prototype gives it.
  double _formShare = 2 / 3;

  /// The allergy form, docked where the note is while it is shown.
  late final _allergies = AllergyDesk(
    keep: ref.read(allergyKeepProvider(widget.patientId)),
  );
  var _saves = 0;

  void _allergyChanged() {
    if (!mounted) return;
    setState(() {});
    // The Allergies page says what a save came to; from another page it is
    // said here.
    if (_allergies.saves != _saves) {
      _saves = _allergies.saves;
      if (_section != ChartSection.allergies) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_allergies.said)));
      }
    }
  }

  /// The note takes the form's place, open.
  void _toNote() {
    _allergies.toNote();
    setState(() => _writing = true);
  }

  /// Back, with an allergy started and not saved: the form asks first.
  void _leave() {
    // The menu is over the form: Back closes it, and nothing else.
    if (_scaffold.currentState?.isDrawerOpen ?? false) {
      _scaffold.currentState!.closeDrawer();
      return;
    }
    _allergies.cancel();
    if (_allergies.draft != null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  /// Holds focus for the whole note, to tell whether the typing is in it:
  /// with the keyboard up on a phone, the note then takes all the room
  /// above it. Asked, not remembered: a note closed while it had focus
  /// never reports losing it (Focus drops its listener before it lets go).
  final _noteFocus = FocusNode(canRequestFocus: false, skipTraversal: true);

  /// What was typed in the note, kept while the pane is hidden.
  NoteDraft? _made;
  NoteDraft get _draft => _made ??= NoteDraft(
    patientId: widget.patientId,
    store: ref.read(fhirStoreProvider),
    writer: () => ref.read(noteAuthorProvider),
    // Notes shows a draft as it is saved, and the note once signed.
    onSaved: () {
      if (mounted) ref.invalidate(notesProvider(widget.patientId));
    },
  );

  @override
  void initState() {
    super.initState();
    _log = ref.read(chartLogProvider);
    _allergies.addListener(_allergyChanged);
    unawaited(_allergies.restore(() => context.l10n));
    _leaving = AppLifecycleListener(onInactive: _allergies.keepNow);
    unawaited(
      Future.microtask(() {
        ref.read(recentPatientsServiceProvider).addRecent(widget.patientId);
        ref.invalidate(recentPatientsProvider);
      }),
    );
  }

  @override
  void dispose() {
    _pages?.removeListener(_follow);
    _log.chartClosed(widget.patientId);
    _made?.dispose();
    _noteFocus.dispose();
    _leaving.dispose();
    _allergies.dispose();
    super.dispose();
  }

  /// Inactive comes before the hidden that locks.
  late final AppLifecycleListener _leaving;

  /// Held from the start, since dispose cannot read providers.
  late final ChartLog _log;

  /// Marks in the menu the page the router shows, and logs it as shown
  /// (ACCESS-ROLES.md, "The log of who looked"): every way a page opens
  /// (the menu, a link in a page, a deep link) passes here.
  void _follow() {
    final current = _pages?.current;
    // Before its first page the inner router reports the chart itself.
    if (current == null || current.name == ChartRoute.name || !mounted) {
      return;
    }
    final s = switch (current.name) {
      OverviewRoute.name => ChartSection.overview,
      HistoryRoute.name => ChartSection.history,
      MedicinesRoute.name => ChartSection.meds,
      NotesRoute.name => ChartSection.notes,
      ProceduresRoute.name => ChartSection.procedures,
      OrdersRoute.name => ChartSection.orders,
      DemographicsRoute.name => ChartSection.demographics,
      AllergiesRoute.name => ChartSection.allergies,
      _ => ChartSection.values.asNameMap()[current.params.optString('section')],
    };
    final patient = ref.read(chartPatientProvider(widget.patientId)).value;
    if (patient != null) {
      _log.pageShown(
        ChartPatient(
          id: widget.patientId,
          name: bannerName(context.l10n, patient),
        ),
        s?.name ?? current.params.optString('section') ?? current.name,
      );
    }
    if (s != null && s != _section) setState(() => _section = s);
  }

  /// Copy into my note (the-tinkering visit-v55): the pane opens if it
  /// was hidden, and the words go in at its cursor.
  /// The pane opens first: a note it was never opened for is looked for
  /// (NoteDraft.restore) as it opens, and takes the words once back.
  Future<bool> _copyIntoNote(
    List<Map<String, dynamic>> ops,
    String source, {
    required String from,
  }) async {
    _toNote();
    return _draft.copyInto(ops, source, from: from);
  }

  void _go(ChartSection s, {String? note}) {
    setState(() => _section = s);
    _scaffold.currentState?.closeDrawer();
    unawaited(
      AutoRouter.innerRouterOf(context, ChartRoute.name)?.replace(
        switch (s) {
          ChartSection.overview => OverviewRoute(),
          ChartSection.history => HistoryRoute(),
          ChartSection.meds => MedicinesRoute(),
          ChartSection.notes => NotesRoute(noteId: note),
          ChartSection.procedures => ProceduresRoute(),
          ChartSection.orders => OrdersRoute(),
          ChartSection.demographics => DemographicsRoute(),
          ChartSection.allergies => AllergiesRoute(),
          ChartSection.studies ||
          ChartSection.labs ||
          ChartSection.micro ||
          ChartSection.path ||
          ChartSection.imaging ||
          ChartSection.tracings => StudiesRoute(section: s.name),
          _ => NotBuiltRoute(section: s.name),
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final patient = ref.watch(chartPatientProvider(widget.patientId));
    final width = MediaQuery.sizeOf(context).width;
    final phone = width < _phone;
    final laptop = width > _laptop;
    final noting = _writing ??= laptop;
    final form = _allergies.shown ? _allergies.draft : null;
    // Whether the dock is open, with the note or the allergy form in it.
    final writing = noting || form != null;
    final typing =
        phone &&
        _noteFocus.hasFocus &&
        MediaQuery.viewInsetsOf(context).bottom > 0;

    return patient.when(
      loading: () => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => Scaffold(
        appBar: AppBar(leading: const AutoLeadingButton()),
        body: Center(child: Text(l.patientLoadFailed('$e'))),
      ),
      data: (p) {
        final banner = ChartBanner(
          patient: p,
          allergies: ref.watch(allergyRecordProvider(widget.patientId)),
          phone: phone,
          // On a phone the banner takes at most 40% of the room between
          // the status bar and the keyboard: at 200% text it would
          // otherwise fill the screen (764 points on a 640-point phone)
          // and leave no chart or note.
          maxHeight: phone
              ? 0.4 *
                    (MediaQuery.sizeOf(context).height -
                        MediaQuery.paddingOf(context).top -
                        MediaQuery.viewInsetsOf(context).bottom)
              : null,
          onDemographics: () => _go(ChartSection.demographics),
          onAllAllergies: () => _go(ChartSection.allergies),
        );
        final page = ChartNav(
          open: _go,
          copyIntoNote: _copyIntoNote,
          allergies: _allergies,
          // The page is a route, and a route's barrier hides from a screen
          // reader everything painted before it up to the next container
          // (BlockSemantics): without this one, the banner with the
          // allergies, the strip and the menu.
          child: Semantics(
            container: true,
            child: AutoRouter(key: _pageKey),
          ),
        );
        if (_pages == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || _pages != null) return;
            _pages = AutoRouter.innerRouterOf(context, ChartRoute.name)
              ?..addListener(_follow);
            _follow();
          });
        }
        final pane = Focus(
          focusNode: _noteFocus,
          onFocusChange: (_) => setState(() {}),
          child: form != null
              ? AllergyForm(
                  // Carried whole when turning the phone moves the dock:
                  // the box being typed in keeps the keyboard.
                  key: GlobalObjectKey(form),
                  patientId: widget.patientId,
                  desk: _allergies,
                  draft: form,
                  onNote: _toNote,
                )
              : WritePane(
                  key: _paneKey,
                  draft: _draft,
                  onClose: () => setState(() => _writing = false),
                ),
        );
        final menu = _Menu(
          section: _section,
          studiesOpen: _studiesOpen,
          onStudies: () => setState(() => _studiesOpen = !_studiesOpen),
          onTap: _go,
        );

        Widget body;
        if (laptop) {
          final rest = width - _menuWidth;
          final chart = writing ? math.min(_chartMax, rest - _paneMin) : rest;
          body = Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: _menuWidth, child: menu),
              SizedBox(width: chart, child: page),
              if (writing) Expanded(child: pane),
            ],
          );
        } else {
          final column = !writing
              ? page
              : LayoutBuilder(
                  builder: (context, box) {
                    final room = box.maxHeight;
                    final h = math.max(0, room - _handleHeight).toDouble();
                    // Typing, or no room for the handle (very large text
                    // on a small phone): the note takes all of it.
                    final alone = typing || h == 0;
                    final least = math.min(_paneLeast, h);
                    final dock = form == null ? _share : _formShare;
                    void size(double share) => setState(() {
                      if (form == null) {
                        _share = share;
                      } else {
                        _formShare = share;
                      }
                    });
                    final note = (h * dock).clamp(least, h);
                    return Column(
                      children: [
                        // Kept, not rebuilt, while the note has the room.
                        Offstage(
                          offstage: alone,
                          child: SizedBox(
                            height: alone ? h * (1 - dock) : h - note,
                            child: page,
                          ),
                        ),
                        Offstage(
                          offstage: alone,
                          child: _SplitHandle(
                            share: h == 0 ? 1 : note / h,
                            label: form == null
                                ? l.noteSize
                                : l.allergyFormSize,
                            onDrag: (dy) => size(((note - dy) / h).clamp(0, 1)),
                            least: h == 0 ? 1 : least / h,
                            onStep: size,
                          ),
                        ),
                        SizedBox(
                          height: alone ? room : note,
                          child: pane,
                        ),
                      ],
                    );
                  },
                );
          body = phone
              ? column
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(width: _menuWidth, child: menu),
                    Expanded(child: column),
                  ],
                );
        }

        final chart = Scaffold(
          key: _scaffold,
          drawer: phone ? Drawer(child: SafeArea(child: menu)) : null,
          body: SafeArea(
            child: Column(
              children: [
                banner,
                if (_allergies.held && !typing)
                  _HeldAllergy(
                    typedAt: _allergies.draft?.restoredAt,
                    onContinue: _allergies.resume,
                  ),
                Expanded(child: body),
              ],
            ),
          ),
          // Phones (visit-v48): the menu and the note are in a bar along
          // the bottom, in reach of the thumb; back stays at the top.
          bottomNavigationBar: phone
              ? _PhoneBar(
                  writing: noting && form == null,
                  onMenu: () => _scaffold.currentState?.openDrawer(),
                  onWrite: () => form == null
                      ? setState(() => _writing = !noting)
                      : _toNote(),
                )
              : null,
          floatingActionButton: writing || phone
              ? null
              : FloatingActionButton.extended(
                  onPressed: () => setState(() => _writing = true),
                  icon: const Icon(Icons.edit),
                  label: Text(l.writeNote),
                ),
        );
        return PopScope(
          canPop: _allergies.mayLeave,
          onPopInvokedWithResult: (popped, _) {
            if (!popped) _leave();
          },
          child: chart,
        );
      },
    );
  }
}

/// Says an allergy was started and is not saved, on every page of the chart
/// while the form is put aside.
class _HeldAllergy extends StatelessWidget {
  const _HeldAllergy({required this.typedAt, required this.onContinue});

  /// When a form brought back from an earlier sign-in was last typed in.
  final DateTime? typedAt;

  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final at = typedAt;
    final words = Semantics(
      liveRegion: true,
      child: Text(
        at == null ? l.allergyHeld : l.allergyHeldSince(dayAndTime(l, at)),
        style: TextStyle(color: scheme.onSecondaryContainer),
      ),
    );
    final go = TextButton(
      onPressed: onContinue,
      child: Text(l.allergyContinue),
    );
    // At large text the button goes under the words, which then have the
    // width, and scroll past a fifth of the screen: the chart keeps its
    // room on a small phone.
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    return ColoredBox(
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 8, 0),
        child: large
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(context).height / 5,
                    ),
                    child: SingleChildScrollView(child: words),
                  ),
                  Align(alignment: AlignmentDirectional.centerEnd, child: go),
                ],
              )
            : Row(
                children: [
                  Expanded(child: words),
                  go,
                ],
              ),
      ),
    );
  }
}

/// The strip between the chart and the note: drag it to give one more room.
/// A screen reader gets it as an adjustable "Note size" that steps between
/// small, half and all.
class _SplitHandle extends StatelessWidget {
  const _SplitHandle({
    required this.label,
    required this.share,
    required this.least,
    required this.onDrag,
    required this.onStep,
  });

  final String label;

  /// The note's share now, and the least it can have.
  final double share;
  final double least;
  final ValueChanged<double> onDrag;
  final ValueChanged<double> onStep;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // The steps a screen reader takes: the least, half, and all. Half is
    // skipped when the least is above it (a small phone); a step that
    // would not move the note is not offered.
    final up = share < 0.5 ? 0.5 : 1.0;
    final down = share > 0.5 ? math.max(0.5, least) : least;
    final canUp = up > share + 0.005;
    final canDown = down < share - 0.005;
    String percent(double s) => '${(s * 100).round()}%';
    return Semantics(
      label: label,
      value: percent(share),
      increasedValue: canUp ? percent(up) : null,
      decreasedValue: canDown ? percent(down) : null,
      onIncrease: canUp ? () => onStep(up) : null,
      onDecrease: canDown ? () => onStep(down) : null,
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeRow,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragUpdate: (d) => onDrag(d.delta.dy),
          child: ColoredBox(
            color: scheme.surfaceContainerLow,
            child: SizedBox(
              height: _handleHeight,
              child: Center(
                child: Container(
                  width: 32,
                  height: 4,
                  decoration: BoxDecoration(
                    color: scheme.onSurfaceVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The phone's bottom bar: "Menu" opens the chart menu; "Write note" opens
/// the note and reads "Hide note" while it is open (what was typed is
/// kept). Icon and word on both: an unlabelled menu icon is used less
/// (the-tinkering EVIDENCE Q.7).
class _PhoneBar extends StatelessWidget {
  const _PhoneBar({
    required this.writing,
    required this.onMenu,
    required this.onWrite,
  });

  final bool writing;
  final VoidCallback onMenu;
  final VoidCallback onWrite;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    // A line above, as under the banner: the bar is the chart's frame, not
    // part of the page.
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: scheme.outline, width: 2)),
      ),
      // A border is drawn inside the box: room for it above the bar.
      child: Padding(
        padding: const EdgeInsets.only(top: 2),
        child: BottomAppBar(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          child: Row(
            children: [
              Expanded(
                // The menu is a drawer: closed whenever the bar can be seen.
                child: MergeSemantics(
                  child: Semantics(
                    expanded: false,
                    child: TextButton.icon(
                      onPressed: onMenu,
                      icon: const Icon(Icons.menu),
                      label: Text(l.chartMenu),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: MergeSemantics(
                  child: Semantics(
                    expanded: writing,
                    child: FilledButton.tonalIcon(
                      onPressed: onWrite,
                      icon: const Icon(Icons.edit),
                      label: Text(writing ? l.hideNote : l.writeNote),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The chart menu: words only, grouped by lines, the open page marked by
/// the Material 3 drawer's pill.
class _Menu extends StatelessWidget {
  const _Menu({
    required this.section,
    required this.studiesOpen,
    required this.onStudies,
    required this.onTap,
  });

  final ChartSection section;
  final bool studiesOpen;
  final VoidCallback onStudies;
  final ValueChanged<ChartSection> onTap;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;

    Widget item(ChartSection s, {double indent = 0}) {
      final selected = s == section;
      return Padding(
        padding: EdgeInsetsDirectional.only(start: 8 + indent, end: 8),
        child: Material(
          color: selected ? scheme.secondaryContainer : Colors.transparent,
          shape: const StadiumBorder(),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: () => onTap(s),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    sectionLabel(l, s),
                    style: TextStyle(
                      fontWeight: selected ? FontWeight.w700 : null,
                      color: selected ? scheme.onSecondaryContainer : null,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: BorderDirectional(
          end: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          for (final (i, group) in _groups.indexed) ...[
            if (i > 0) const Divider(height: 13),
            for (final s in group) ...[
              if (s == ChartSection.studies)
                Row(
                  children: [
                    Expanded(child: item(s)),
                    IconButton(
                      tooltip: l.menuStudyGroups,
                      onPressed: onStudies,
                      icon: Icon(
                        studiesOpen ? Icons.expand_less : Icons.expand_more,
                      ),
                    ),
                  ],
                )
              else
                item(s),
              if (s == ChartSection.studies && studiesOpen)
                for (final g in _studyGroups) item(g, indent: 16),
            ],
          ],
          const Divider(height: 13),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 8),
              child: IconButton(
                tooltip: l.menuEdit,
                onPressed: () => onTap(ChartSection.editMenu),
                icon: const Icon(Icons.settings),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
