import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart' show Bidi;
import 'package:material_ui/material_ui.dart';
import 'package:scarab/app.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/language/language_choice.dart';
import 'package:scarab/core/security/key_vault.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/features/auth/screens/person_code_screens.dart';
import 'package:scarab/features/auth/screens/recovery_screens.dart';
import 'package:scarab/features/auth/screens/sign_in_screens.dart';
import 'package:scarab/features/auth/screens/verify_screen.dart';
import 'package:scarab/features/chart/screens/allergies_screen.dart';
import 'package:scarab/features/chart/screens/chart_screen.dart';
import 'package:scarab/features/chart/screens/demographics_screen.dart';
import 'package:scarab/features/chart/screens/history_screen.dart';
import 'package:scarab/features/chart/screens/medicines_screen.dart';
import 'package:scarab/features/chart/screens/not_built_screen.dart';
import 'package:scarab/features/chart/screens/notes_screen.dart';
import 'package:scarab/features/chart/screens/orders_screen.dart';
import 'package:scarab/features/chart/screens/overview_screen.dart';
import 'package:scarab/features/chart/screens/procedures_screen.dart';
import 'package:scarab/features/chart/screens/studies_screen.dart';
import 'package:scarab/features/language/language_screen.dart';
import 'package:scarab/features/patient_list_hub/screens/patient_list_hub_screen.dart';
import 'package:scarab/features/patient_list_hub/screens/register_screen.dart';
import 'package:scarab/features/patient_list_hub/widgets/create_list_dialog.dart';
import 'package:scarab/features/patient_list_hub/widgets/lock_dialog.dart';
import 'package:scarab/features/settings/screens/join_main_server_screen.dart';
import 'package:scarab/features/settings/screens/settings_screen.dart';
import 'package:scarab/features/sync/screens/sync_screen.dart';
import 'package:scarab/features/sync/sync_words.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';

import '../../helpers/helpers.dart';

/// Every screen, in every language the app ships, at a phone and a tablet
/// size, with the real app driving: nothing may overflow, and in a
/// right-to-left language every screen lays out right to left
/// (bumblebee ADR-011, ADR-015).
const _sizes = {'phone': Size(360, 640), 'tablet': Size(800, 1280)};

/// The public screens, dialogs and sheets in lib: the tour must reach each.
Set<String> _screensInLib() {
  final decl = RegExp(
    r'^class ([A-Z]\w*) extends (?:Consumer)?(?:Stateful|Stateless)?Widget',
    multiLine: true,
  );
  return {
    for (final f in Directory('lib/features').listSync(recursive: true))
      if (f is File &&
          (f.path.contains('/screens/') ||
              f.path.endsWith('_dialog.dart') ||
              f.path.endsWith('_sheet.dart') ||
              f.path.endsWith('language_screen.dart')))
        for (final m in decl.allMatches(f.readAsStringSync()))
          // A frame, card or button inside a screen is checked with its screen.
          if (!const {
            'SignInFrame',
            'ActionCard',
            'LanguageButton',
            'LanguageList',
          }.contains(m.group(1)))
            m.group(1)!,
  };
}

Future<void> _typePin(WidgetTester tester, String pin) async {
  for (final d in [...pin.split(''), 'OK']) {
    await _tap(tester, find.byKey(ValueKey('pin-key-$d')));
  }
}

/// Answers "Verify it's you" with [pin] on its own pad, once it is in
/// view and checked, and waits for it to close unless [stays] (a wrong
/// PIN keeps it open, with its error).
Future<void> _verify(
  WidgetTester tester,
  _Tour t,
  String pin, {
  bool stays = false,
}) async {
  await t.at(VerifyScreen);
  for (final d in [...pin.split(''), 'OK']) {
    await _tap(
      tester,
      find.descendant(
        of: find.byType(VerifyScreen),
        matching: find.byKey(ValueKey('pin-key-$d')),
      ),
    );
  }
  if (stays) {
    await _until(tester, find.byKey(const ValueKey('verify-error')));
    return;
  }
  await _until(tester, find.byType(VerifyScreen), gone: true);
}

/// Pumps, letting real work run and animations move on, until [f] shows
/// (or, with [gone], until it has gone).
Future<void> _until(WidgetTester tester, Finder f, {bool gone = false}) async {
  for (var i = 0; i < 1500; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
    if (f.evaluate().isEmpty == gone) return;
  }
  fail('${gone ? 'Never went' : 'Never showed'}: $f');
}

/// Lets [work] (begun in the test's zone, as the store's work is) finish,
/// pumping the way the app would while it runs.
Future<void> _settle(WidgetTester tester, Future<void> work) async {
  var done = false;
  Object? error;
  unawaited(
    work.then(
      (_) => done = true,
      onError: (Object e) {
        error = e;
        done = true;
      },
    ),
  );
  for (var i = 0; i < 1500 && !done; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
  expect(done, isTrue, reason: 'never finished');
  expect(error, isNull);
}

/// Leaves [screen] by the app bar's back button, found by its tooltip in
/// the language shown.
Future<void> _back(WidgetTester tester, Type screen) async {
  await _tap(
    tester,
    find.byTooltip(
      MaterialLocalizations.of(
        tester.element(find.byType(screen)),
      ).backButtonTooltip,
    ),
  );
  await _until(tester, find.byType(screen), gone: true);
}

/// The name, then the work step: checked as it first shows and with its
/// errors, then filled in ([chooseWork]), bringing up the PIN.
Future<void> _workStep(
  WidgetTester tester,
  _Tour t,
  Type screen,
  String name,
) async {
  await tester.enterText(find.byKey(const ValueKey('person-name')), name);
  await tester.pump();
  await _tap(tester, find.byKey(const ValueKey('person-name-next')));
  await t.at(screen);
  await _tap(tester, find.byKey(const ValueKey('work-next')));
  await t.at(screen);
  await chooseWork(tester);
}

/// Taps [f]; with [last], its last match (a menu item, not the page title
/// of the same words). `.last` on a finder throws when nothing is built
/// yet, so it is taken only after the scroll.
Future<void> _tap(WidgetTester tester, Finder f, {bool last = false}) async {
  // A long list builds only what is near the screen: scroll to it first.
  // With the chart menu open, the list to scroll is the menu's, not the
  // chart's behind it.
  if (f.evaluate().isEmpty) {
    final drawer = find.descendant(
      of: find.byType(Drawer),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      f,
      200,
      scrollable: drawer.evaluate().isNotEmpty
          ? drawer.first
          : find.byType(Scrollable).hitTestable().first,
    );
  }
  final one = last ? f.last : f.first;
  await tester.ensureVisible(one);
  await tester.pump();
  await tester.tap(one);
  await tester.pump();
}

/// The records a ward patient might have, so every list has rows to lay
/// out.
Future<void> _seed(DeviceStore store) async {
  const pid = 'tour-patient';
  final resources = <Resource>[
    buildPatient(
      id: pid,
      family: 'Oyella-Achieng',
      given: 'Nakato Florence',
      mrn: 'GUL-2026-004417',
      birthDate: '1987-03-14',
      gender: 'female',
    ),
    for (final (i, s) in [
      'active',
      'recurrence',
      'remission',
      'resolved',
    ].indexed)
      buildCondition(
        id: 'c$i',
        patientId: pid,
        clinicalStatus: s,
        displayText: 'Severe malaria with anaemia, Plasmodium falciparum',
      ),
    for (final i in [0, 1, 2])
      buildAllergy(
        id: 'a$i',
        patientId: pid,
        text: 'Sulfadoxine-pyrimethamine',
      ),
    for (final (i, (loinc, name)) in [
      ('8867-4', 'Heart rate'),
      ('8310-5', 'Body temperature'),
      ('9279-1', 'Respiratory rate'),
      ('59408-5', 'Oxygen saturation in Arterial blood by Pulse oximetry'),
    ].indexed)
      buildVitalSign(
        id: 'v$i',
        patientId: pid,
        effective: '2026-11-20T08:0$i:00Z',
        loinc: loinc,
        display: name,
      ),
  ];
  for (final r in resources) {
    await store.create(r);
  }
}

/// Where the tour got to, so a stopped run says where it stopped.
void _trace(String s) => File('build/every_screen_trace.txt')
  ..createSync(recursive: true)
  ..writeAsStringSync('$s\n', mode: FileMode.append, flush: true);

class _Tour {
  _Tour(this.tester, this.locale);

  final WidgetTester tester;
  final Locale locale;
  final seen = <String>{};

  AppLocalizations get l => lookupAppLocalizations(locale);

  /// Waits for [screen], then checks it laid out: no overflow, and the
  /// direction the language reads in, and, inside the real app (not the
  /// two screens pumped on their own), the 24-hour clock.
  Future<void> at(Type screen, {bool inApp = true}) async {
    _trace('${locale.toLanguageTag()} $screen');
    await _until(tester, find.byType(screen));
    // Past any page transition, so the layout checked is the one at rest.
    await tester.pump(const Duration(seconds: 1));
    expect(
      tester.takeException(),
      isNull,
      reason: '$screen in ${locale.toLanguageTag()}',
    );
    // The direction of the language the screen is in: before a choice is
    // made that is the fallback, after it the tour's language.
    final element = tester.element(find.byType(screen).first);
    final shown = Localizations.localeOf(element);
    if (screen != LanguageScreen && screen != UnavailableScreen) {
      expect(shown, locale, reason: '$screen');
    }
    expect(
      Directionality.of(element),
      Bidi.isRtlLanguage(shown.languageCode)
          ? TextDirection.rtl
          : TextDirection.ltr,
      reason: '$screen in ${shown.toLanguageTag()}',
    );
    // The 24-hour clock on every screen, in every language.
    if (inApp) {
      expect(
        MediaQuery.alwaysUse24HourFormatOf(element),
        isTrue,
        reason: '$screen in ${shown.toLanguageTag()}',
      );
    }
    await _clearOfBars(tester, screen, shown);
    seen.add('$screen');
  }
}

/// The phone's own bars, in logical pixels: a status bar at the top and a
/// three-button navigation bar at the bottom (Android 36 emulator,
/// 1080x2220 at 2.75: 24 and 48; measured by Scarab security 2026-12-19,
/// when Next sat under the navigation bar at 200% text).
const _statusBar = 24.0;
const _navigationBar = 48.0;

/// What [_clearOfBars] found under the navigation bar on this tour.
final _underBar = <String>{};

/// Nothing a person taps may sit under the phone's navigation bar once the
/// screen is scrolled as far as it goes: each scrolling part of [screen] is
/// moved to its end, every button is measured, and the scrolling is put
/// back.
Future<void> _clearOfBars(
  WidgetTester tester,
  Type screen,
  Locale shown,
) async {
  final height = tester.view.physicalSize.height / tester.view.devicePixelRatio;
  final scrollables = find
      .descendant(
        of: find.byType(screen).first,
        matching: find.byType(Scrollable),
      )
      .evaluate()
      .map((e) => (e as StatefulElement).state as ScrollableState)
      .where((s) => s.position.axis == Axis.vertical)
      .toList();
  final before = [for (final s in scrollables) s.position.pixels];
  for (final s in scrollables) {
    s.position.jumpTo(s.position.maxScrollExtent);
  }
  await tester.pump();
  final tappable = find.descendant(
    of: find.byType(screen).first,
    matching: find.byWidgetPredicate(
      (w) =>
          w is ButtonStyleButton ||
          w is IconButton ||
          w is FloatingActionButton ||
          w is Checkbox ||
          w is Switch,
    ),
  );
  for (final e in tappable.evaluate()) {
    final box = e.renderObject;
    if (box is! RenderBox || !box.hasSize || !box.attached) continue;
    var r = box.localToGlobal(Offset.zero) & box.size;
    // What a scrolling part clips away is not on the screen.
    for (
      var s = Scrollable.maybeOf(e);
      s != null;
      s = Scrollable.maybeOf(s.context)
    ) {
      final v = s.context.findRenderObject()! as RenderBox;
      r = r.intersect(v.localToGlobal(Offset.zero) & v.size);
    }
    if (r.isEmpty || r.height <= 0 || r.width <= 0) continue;
    if (r.bottom > height - _navigationBar + 0.5) {
      _underBar.add(
        '${e.widget.runtimeType} at ${r.top.round()}-${r.bottom.round()} of '
        '${height.round()} on $screen in ${shown.toLanguageTag()}',
      );
    }
  }
  for (final (i, s) in scrollables.indexed) {
    if (s.mounted) s.position.jumpTo(before[i]);
  }
  await tester.pump();
}

Future<Set<String>> _run(WidgetTester tester, Locale locale, Size size) async {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  // The phone's bars, as on an Android phone drawn edge to edge.
  tester.view.padding = const FakeViewPadding(
    top: _statusBar * 2,
    bottom: _navigationBar * 2,
  );
  tester.view.viewPadding = tester.view.padding;
  addTearDown(tester.view.reset);
  // A phone language the app does not have, so the language comes first.
  tester.platformDispatcher.localesTestValue = const [Locale('sw')];
  addTearDown(tester.platformDispatcher.clearLocalesTestValue);
  final t = _Tour(tester, locale);
  final l = t.l;

  // The screen for a phone that cannot hold records, on its own.
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const UnavailableScreen(
        status: VaultStatus(
          screenLockSet: false,
          securityLevel: VaultSecurityLevel.trustedEnvironment,
          platform: 'Android 15',
        ),
      ),
    ),
  );
  await t.at(UnavailableScreen, inApp: false);
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const StartingScreen(),
    ),
  );
  await t.at(StartingScreen, inApp: false);
  // Lock's question, which needs changes waiting for a main server: shown
  // on its own, as the app shows it, in a dialog: both ways it asks,
  // sending, and not sent.
  for (final dialog in [
    const LockDialog(count: 3, reach: SendReach.connected),
    const LockDialog(count: 3, reach: SendReach.noNetwork),
    const LockDialog.at(
      count: 3,
      reach: SendReach.connected,
      step: LockStep.sending,
    ),
    const LockDialog.at(
      count: 3,
      reach: SendReach.connected,
      step: LockStep.failed,
      why: LockWhy.notAnswering,
      left: 2,
    ),
  ]) {
    // A fresh app each time, not the last one with its dialog still open.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => dialog,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await _tap(tester, find.text('open'));
    await t.at(LockDialog, inApp: false);
  }
  // Gone before the app's own ProviderScope takes this one's place.
  await tester.pumpWidget(const SizedBox());

  final rig = (await tester.runAsync(SessionRig.create))!;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...rig.overrides().cast(),
        languageStoreProvider.overrideWithValue(MemoryLanguageStore()),
      ],
      child: const ScarabApp(),
    ),
  );
  final container = ProviderScope.containerOf(
    tester.element(find.byType(ScarabApp)),
  );

  // The language, chosen first.
  await t.at(LanguageScreen);
  await _tap(
    tester,
    find.byKey(ValueKey('language-${locale.toLanguageTag()}')),
  );

  // Setup, and the paper code.
  await t.at(FirstAccountScreen);
  await _workStep(tester, t, FirstAccountScreen, 'Achieng');
  await _typePin(tester, goodPin);
  await _typePin(tester, goodPin);
  await t.at(RecoveryCodeScreen);
  final paper = await recordRecoveryCode(tester);

  // The hub, with records in the store.
  await t.at(PatientListHubScreen);
  final store =
      (container.read(sessionProvider) as SessionUnlocked).deviceStore;
  await _settle(tester, _seed(store));

  // The Patients screen reads everyone once: again, now they are seeded.
  container.invalidate(allPatientsProvider);
  await _until(
    tester,
    find.textContaining('Nakato Florence', findRichText: true),
  );
  await t.at(PatientListHubScreen);

  // Lists: a new list, then adding to it.
  await _tap(tester, find.text(l.ptLists).last);
  await t.at(PatientListHubScreen);
  Finder fab(String label) => find.text(label).evaluate().isNotEmpty
      ? find.text(label)
      : find.byTooltip(label);
  await _tap(tester, fab(l.ptNewList));
  await t.at(CreateListDialog);
  await _tap(tester, find.text(l.create));
  await _until(tester, find.text(l.ptListNameNeeded));
  await t.at(CreateListDialog);
  await tester.enterText(
    find.descendant(
      of: find.byType(CreateListDialog),
      matching: find.byType(TextField),
    ),
    'Ward 3 medical, Monday',
  );
  await _tap(tester, find.text(l.create));
  await _until(tester, find.text(l.ptListEmpty));
  await t.at(PatientListHubScreen);
  await _tap(tester, fab(l.ptAddPatients));
  await _until(tester, find.text(l.ptTapToAdd));
  await t.at(PatientListHubScreen);
  await _tap(
    tester,
    find.textContaining('Nakato Florence', findRichText: true),
  );
  await _tap(tester, find.byTooltip(l.ptDoneAdding));
  await _until(tester, find.text(l.ptListCount(1)));
  await t.at(PatientListHubScreen);

  // Patients: a search, the patient opened in place, then the chart.
  await _tap(tester, find.text(l.ptPatients).last);
  await tester.enterText(
    find.descendant(
      of: find.byType(PatientListHubScreen),
      matching: find.byType(TextField),
    ),
    'Nakato',
  );
  await _until(tester, find.text(l.ptFound(1)));
  await _tap(
    tester,
    find.textContaining('Nakato Florence', findRichText: true),
  );
  await _until(tester, find.text(l.ptOpenChart));
  await t.at(PatientListHubScreen);
  await _tap(tester, find.text(l.ptOpenChart));
  await t.at(ChartScreen);
  await t.at(OverviewScreen);

  // The allergies pop-up, then every page of the menu.
  await _until(tester, find.text(l.allergiesKnown(3)));
  await _tap(tester, find.text(l.allergiesKnown(3)));
  await t.at(ChartScreen);
  await _tap(tester, find.text(l.allergiesViewAll));
  await _until(tester, find.byType(AllergiesScreen));
  await t.at(AllergiesScreen);
  final phone = find.text(l.chartMenu).evaluate().isNotEmpty;
  for (final s in ChartSection.values) {
    if (s == ChartSection.allergies || s == ChartSection.editMenu) continue;
    if (phone) {
      await _tap(tester, find.text(l.chartMenu));
      await tester.pump(const Duration(seconds: 1));
    }
    if (ChartSection.studies.index < s.index &&
        s.index <= ChartSection.tracings.index &&
        find.text(sectionLabel(l, s)).evaluate().isEmpty) {
      await _tap(tester, find.byTooltip(l.menuStudyGroups));
    }
    await _tap(tester, find.text(sectionLabel(l, s)), last: true);
    if (s == ChartSection.overview) {
      await t.at(OverviewScreen);
    } else if (const {
          ChartSection.history: HistoryScreen,
          ChartSection.meds: MedicinesScreen,
          ChartSection.notes: NotesScreen,
          ChartSection.procedures: ProceduresScreen,
          ChartSection.orders: OrdersScreen,
          ChartSection.demographics: DemographicsScreen,
        }[s]
        case final page?) {
      await _until(tester, find.byType(page));
      await t.at(page);
    } else if (ChartSection.studies.index <= s.index &&
        s.index <= ChartSection.tracings.index) {
      // The group this item opens, not the one already showing.
      await _until(
        tester,
        find.descendant(
          of: find.byType(StudiesScreen),
          matching: find.text(sectionLabel(l, s)),
        ),
      );
      await t.at(StudiesScreen);
    } else {
      // The page this item opens, not the one already showing.
      await _until(
        tester,
        find.descendant(
          of: find.byType(NotBuiltScreen),
          matching: find.text(sectionLabel(l, s)),
        ),
      );
      await t.at(NotBuiltScreen);
    }
  }

  // The one page still not built: the menu's own settings.
  if (phone) {
    await _tap(tester, find.text(l.chartMenu));
    await tester.pump(const Duration(seconds: 1));
  }
  await _tap(tester, find.byTooltip(l.menuEdit));
  await _until(tester, find.byType(NotBuiltScreen));
  await t.at(NotBuiltScreen);

  // The note pane, docked: every note type, each tab.
  if (find.text(l.closeNote).evaluate().isEmpty &&
      find.byTooltip(l.closeNote).evaluate().isEmpty) {
    await _tap(tester, find.text(l.writeNote));
  }
  for (final tab in [l.tabExam, l.tabAssessmentPlan]) {
    await _tap(tester, find.widgetWithText(Tab, tab));
    await t.at(ChartScreen);
  }
  for (final (from, to) in [
    (l.noteProgress, l.noteProcedure),
    (l.noteProcedure, l.noteCriticalCare),
  ]) {
    await _tap(tester, find.text(from));
    await tester.pump(const Duration(seconds: 1));
    await _tap(tester, find.text(to).last);
    await tester.pump(const Duration(seconds: 1));
    await t.at(ChartScreen);
  }

  await _tap(tester, find.byTooltip(l.chartBack));
  await _until(tester, find.byType(ChartScreen), gone: true);
  await t.at(PatientListHubScreen);

  // Registering: a search that finds no one, its row, the form with every
  // question it can ask, saved empty so each error shows.
  await tester.enterText(
    find.descendant(
      of: find.byType(PatientListHubScreen),
      matching: find.byType(TextField),
    ),
    'Qqzx',
  );
  await _until(tester, find.text(l.ptRegisterQuery('Qqzx')));
  await t.at(PatientListHubScreen);
  await _tap(tester, find.text(l.ptRegisterQuery('Qqzx')));
  await _until(tester, find.byType(RegisterScreen));
  await _tap(tester, find.text(l.rgSave));
  await t.at(RegisterScreen);
  // A date that is not one: its own error.
  for (final (label, v) in [(l.rgDay, '30'), (l.rgMonth, '2')]) {
    await tester.enterText(find.widgetWithText(TextField, label), v);
  }
  await tester.enterText(find.widgetWithText(TextField, l.rgYear), '2001');
  await _tap(tester, find.text(l.rgSave));
  await _until(tester, find.text(l.rgErrDobWrong));
  await t.at(RegisterScreen);
  // From the top down, as the tour's taps scroll down only.
  await tester.drag(
    find
        .descendant(
          of: find.byType(RegisterScreen),
          matching: find.byType(Scrollable),
        )
        .first,
    const Offset(0, 3000),
  );
  await tester.pumpAndSettle();
  await _tap(tester, find.text(l.rgNoName));
  // An age instead: the date boxes emptied, so the age box shows.
  for (final label in [l.rgDay, l.rgMonth, l.rgYear]) {
    await tester.enterText(find.widgetWithText(TextField, label), '');
  }
  await tester.pump();
  await tester.enterText(find.widgetWithText(TextField, l.rgAge), '30');
  await tester.pump();
  await _tap(tester, find.text(l.rgFemale));
  await _until(tester, find.text(l.rgPregnant));
  await t.at(RegisterScreen);
  await _tap(tester, find.text(l.rgMale));
  await _tap(tester, find.text(l.rgRecordPregnancy));
  await _until(tester, find.text(l.rgPregnant));
  await t.at(RegisterScreen);
  await _tap(tester, find.byTooltip(l.rgClose));
  // Something was typed: closing asks before throwing it away.
  await _until(tester, find.text(l.rgDiscardTitle));
  await t.at(RegisterScreen);
  await _tap(tester, find.text(l.rgDiscard));
  await _until(tester, find.byType(RegisterScreen), gone: true);
  await t.at(PatientListHubScreen);

  // The log of who looked, as the real session wrote it: the search by
  // what was typed, and each page of the walk above opened, then closed.
  var logged = <AuditEvent>[];
  await _settle(
    tester,
    container.read(sessionProvider.notifier).logged.then((_) async {
      logged = (await store.search(resourceType: 'AuditEvent'))
          .cast<AuditEvent>()
          .toList();
    }),
  );
  logged.sort(
    (a, b) => a.meta!.lastUpdated!.valueDateTime!.compareTo(
      b.meta!.lastUpdated!.valueDateTime!,
    ),
  );
  String? detail(AuditEvent e, String type) => e.entity!.first.detail
      ?.where((d) => d.type.valueString == type)
      .map((d) => (d.valueX as FhirString).valueString)
      .firstOrNull;
  expect(
    [
      for (final e in logged)
        if (e.type.code?.valueString == '110112')
          utf8.decode(base64.decode(e.entity!.single.query!.valueString!)),
    ],
    contains('Patient?_content=Nakato'),
  );
  final walked = [
    'overview',
    'allergies',
    for (final s in ChartSection.values)
      if (s != ChartSection.allergies && s != ChartSection.editMenu) s.name,
    ChartSection.editMenu.name,
  ];
  expect(
    [
      for (final e in logged)
        if (e.type.code?.valueString == '110110')
          '${detail(e, 'chart-view')} ${detail(e, 'chart-page')}',
    ],
    [
      for (final page in walked) ...['opened $page', 'closed $page'],
    ],
  );

  // Settings: the join screen's reason for the camera and its scan, then
  // People.
  await tapAccountItem(tester, l.settingsTitle);
  await t.at(SettingsScreen);
  await _until(tester, find.byKey(const ValueKey('settings-main-server')));
  await _tap(tester, find.byKey(const ValueKey('settings-main-server')));
  await t.at(JoinMainServerScreen);
  await _tap(tester, find.byKey(const ValueKey('join-continue')));
  await _until(tester, find.byKey(const ValueKey('fake-scanner')));
  await t.at(JoinMainServerScreen);
  await _back(tester, JoinMainServerScreen);
  await t.at(SettingsScreen);

  // People: your own page, add one, change their work, set a PIN.
  await _tap(tester, find.byKey(const ValueKey('settings-people')));
  await t.at(PeopleScreen);
  final meId = (container.read(sessionProvider) as SessionUnlocked).account.id;
  await _until(tester, find.byKey(ValueKey('person-$meId')));
  await _tap(tester, find.byKey(ValueKey('person-$meId')));
  await t.at(PersonDetail);
  await _tap(tester, find.byKey(ValueKey('show-code-$meId')));
  await t.at(PersonCodeScreen);
  await _back(tester, PersonCodeScreen);
  await t.at(PersonDetail);
  await _tap(tester, find.byKey(const ValueKey('change-my-pin')));
  await t.at(ChangePinScreen);
  await _typePin(tester, goodPin);
  await _typePin(tester, goodPin);
  // "Verify it's you": a wrong PIN first, for its error in each language.
  await _verify(tester, t, otherPin, stays: true);
  await _verify(tester, t, goodPin);
  await _until(tester, find.byType(ChangePinScreen), gone: true);
  await t.at(PersonDetail);
  await _back(tester, PersonDetail);
  await t.at(PeopleScreen);
  await _tap(tester, find.text(l.peopleAddPerson));
  await t.at(AddPersonScreen);
  await _tap(tester, find.byKey(const ValueKey('person-from-other-phone')));
  await t.at(ScanPersonCodeScreen);
  await _back(tester, ScanPersonCodeScreen);
  await t.at(AddPersonScreen);
  await _workStep(tester, t, AddPersonScreen, 'Okello');
  await _typePin(tester, otherPin);
  await _typePin(tester, otherPin);
  await _verify(tester, t, goodPin);
  await _until(tester, find.byType(AddPersonScreen), gone: true);
  await t.at(PeopleScreen);
  await _tap(tester, find.text('Okello'));
  await t.at(PersonDetail);
  await _tap(
    tester,
    find.byWidgetPredicate(
      (w) => w is SwitchListTile && '${w.key}'.contains('role-registration-'),
    ),
  );
  // A role given asks for both; one taken away would not.
  await _verify(tester, t, goodPin);
  await _until(tester, find.text(l.peopleChangeLogged));
  await t.at(PersonDetail);
  // The occupation's drop-down: the specialty's is under it.
  await _tap(
    tester,
    find.byWidgetPredicate(
      (w) => w is DropdownMenu<String> && '${w.key}'.contains('occupation-'),
    ),
  );
  await tester.tap(find.text(l.occupationOther).last);
  await tester.pump();
  await _until(tester, find.byKey(const ValueKey('occupation-words')));
  await t.at(PersonDetail);
  await tester.enterText(
    find.byKey(const ValueKey('occupation-words')),
    'Interpreter',
  );
  await _tap(tester, find.byKey(const ValueKey('occupation-words-save')));
  await _until(tester, find.text('Interpreter'));
  await t.at(PersonDetail);
  // The "Changed. Logged" message sits over the bottom of the page for
  // its 4 seconds, as a snack bar does; a longer language puts the button
  // under it.
  await _until(tester, find.byType(SnackBar), gone: true);
  await _tap(tester, find.text(l.peopleSetNewPin));
  await t.at(ResetPinScreen);
  await _typePin(tester, goodPin);
  await _typePin(tester, goodPin);
  await _verify(tester, t, goodPin);
  await _until(tester, find.byType(ResetPinScreen), gone: true);
  await t.at(PersonDetail);
  await _back(tester, PersonDetail);
  await t.at(PeopleScreen);
  await _back(tester, PeopleScreen);
  await t.at(SettingsScreen);
  await _back(tester, SettingsScreen);
  await t.at(PatientListHubScreen);
  // The Sync page: its words open it once the phone has joined a main
  // server; this phone has joined none, so it is opened as they open it.
  unawaited(openSync(tester.element(find.byType(PatientListHubScreen))));
  await _until(tester, find.byType(SyncScreen));
  await t.at(SyncScreen);
  await _back(tester, SyncScreen);
  await t.at(PatientListHubScreen);

  // Every screen a clinician opened was refused nothing: a page reading a
  // type no role grants would leave a Use of Restricted Function entry.
  final log = (await tester.runAsync(
    () => store.search(resourceType: 'AuditEvent'),
  ))!.cast<AuditEvent>();
  List<String> subtypes(String code) => [
    for (final e in log)
      for (final s in e.subtype ?? <Coding>[])
        if (s.code?.valueString == code) code,
  ];
  // The roles changed on the People page above are in it: the log is read.
  expect(subtypes('110136'), isNotEmpty);
  expect(subtypes('110132'), isEmpty);

  // Locked: a wrong PIN, then the recovery code.
  await tapAccountItem(tester, l.hubLock);
  await t.at(SignInScreen);
  await _tap(tester, find.text('Achieng'));
  await _typePin(tester, otherPin);
  await _until(tester, find.text(l.msgWrongPin(9)));
  await t.at(SignInScreen);
  await _tap(tester, find.byKey(const ValueKey('use-recovery-code')));
  await t.at(RecoveryEntry);
  await tester.enterText(
    find.byKey(const ValueKey('recovery-code-entry')),
    paper,
  );
  await _tap(tester, find.byKey(const ValueKey('recovery-code-submit')));
  await t.at(RecoveryCodeScreen);
  await recordRecoveryCode(tester);
  await _until(tester, find.text(l.recoveryTitle));
  await t.at(RecoveryScreen);
  await _tap(tester, find.byKey(const ValueKey('recovery-finish')));
  await _until(tester, find.text(l.msgRecoveryFinished));
  await t.at(SignInScreen);
  await _tap(tester, find.text('Achieng'));
  await _typePin(tester, goodPin);
  await t.at(RecoveryNoticesScreen);
  await _tap(tester, find.byKey(const ValueKey('recovery-notices-read')));
  await t.at(PatientListHubScreen);

  // Close the store before the app goes.
  await _settle(tester, container.read(sessionProvider.notifier).lock());
  await tester.pumpWidget(const SizedBox());
  return t.seen;
}

void main() {
  testWidgets('the check catches an overflow and reads direction', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Row(children: [Text('x' * 400, maxLines: 1, softWrap: false)]),
        ),
      ),
    );
    expect(tester.takeException(), isNotNull);
    expect(
      Directionality.of(tester.element(find.byType(Row))),
      TextDirection.rtl,
    );
  });

  final everyScreen = _screensInLib();
  test('the list of screens is found', () {
    // Proven by members named, from each kind of file it reads.
    expect(
      everyScreen,
      containsAll([
        'PatientListHubScreen',
        'RecoveryEntry',
        'CreateListDialog',
        'LanguageScreen',
      ]),
    );
  });

  for (final locale in AppLocalizations.supportedLocales) {
    for (final MapEntry(key: name, value: size) in _sizes.entries) {
      testWidgets('every screen, ${locale.toLanguageTag()}, $name', (
        tester,
      ) async {
        _underBar.clear();
        final seen = await _run(tester, locale, size);
        expect(everyScreen.difference(seen), isEmpty);
        expect(_underBar, isEmpty, reason: 'under the navigation bar');
      });
    }
  }
}
