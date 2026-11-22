import 'dart:async';
import 'dart:io';

import 'package:auto_route/auto_route.dart';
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
import 'package:scarab/core/theme/scarab_theme.dart';
import 'package:scarab/features/allergies/screens/allergy_list_screen.dart';
import 'package:scarab/features/allergies/widgets/add_allergy_dialog.dart';
import 'package:scarab/features/auth/screens/recovery_screens.dart';
import 'package:scarab/features/auth/screens/sign_in_screens.dart';
import 'package:scarab/features/language/language_screen.dart';
import 'package:scarab/features/medications/screens/medication_list_screen.dart';
import 'package:scarab/features/notes/screens/notes_list_screen.dart';
import 'package:scarab/features/patient_list_hub/screens/patient_list_hub_screen.dart';
import 'package:scarab/features/patient_list_hub/widgets/create_list_dialog.dart';
import 'package:scarab/features/patient_list_hub/widgets/list_options_sheet.dart';
import 'package:scarab/features/patient_summary/screens/patient_shell_screen.dart';
import 'package:scarab/features/patient_summary/screens/patient_summary_screen.dart';
import 'package:scarab/features/problems/screens/problem_list_screen.dart';
import 'package:scarab/features/problems/widgets/add_problem_dialog.dart';
import 'package:scarab/features/vitals/screens/vitals_screen.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';
import 'package:scarab/shared/widgets/patient_row.dart';

import '../../helpers/helpers.dart';

/// Every screen, in every language the app ships, at a phone and a tablet
/// size and at a phone with text at 200%, with the real app driving: nothing
/// may overflow, and in a right-to-left language every screen lays out right
/// to left (bumblebee ADR-011, ADR-015). Each screen also meets the rules of
/// UI-EVIDENCE.md section 0 that a test can check.
const _sizes = {
  'phone': (Size(360, 640), 1.0),
  'tablet': (Size(800, 1280), 1.0),
  // UI-EVIDENCE.md 11: text enlarged to 200% loses nothing (WCAG 1.4.4).
  'phone, text 200%': (Size(360, 640), 2.0),
};

/// UI-EVIDENCE.md 1 and 13: every tappable thing about 9.5 mm across.
const _clinicalTapTarget = MinimumTapTargetGuideline(
  size: Size.square(ScarabTheme.tapTarget),
  link: 'UI-EVIDENCE.md sections 1 and 13',
);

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

Future<void> _tap(WidgetTester tester, Finder f) async {
  // A long list builds only what is near the screen: scroll to it first.
  if (f.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      f,
      200,
      scrollable: find.byType(Scrollable).hitTestable().first,
    );
  }
  await tester.ensureVisible(f.first);
  await tester.pump();
  await tester.tap(f.first);
  await tester.pump();
}

/// The records a ward patient might have, so every list has rows to lay
/// out.
Future<void> _seed(FhirStore store) async {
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
    for (final (i, s) in [
      'active',
      'on-hold',
      'cancelled',
      'completed',
      'entered-in-error',
      'stopped',
      'draft',
      'unknown',
    ].indexed)
      buildMedicationRequest(
        id: 'm$i',
        patientId: pid,
        status: s,
        text: 'Artesunate 2.4 mg/kg IV at 0, 12 and 24 hours then daily',
      ),
    for (final (i, c) in ['low', 'high', 'unable-to-assess'].indexed)
      buildAllergy(
        id: 'a$i',
        patientId: pid,
        text: 'Sulfadoxine-pyrimethamine',
      ).copyWith(criticality: AllergyIntoleranceCriticality(c)),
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
      // Dark text on a light background, though the phone is set to dark
      // (UI-EVIDENCE.md 4.1).
      expect(
        Theme.of(element).brightness,
        Brightness.light,
        reason: '$screen',
      );
    }
    // UI-EVIDENCE.md section 0: targets big enough for a thumb on the move
    // (1, 13), each with a label (6, 8), text readable against its
    // background (4.1), and no more than five destinations always on
    // screen (6.1).
    await expectLater(tester, meetsGuideline(_clinicalTapTarget));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    for (final bar in tester.widgetList<NavigationBar>(
      find.byType(NavigationBar),
    )) {
      expect(bar.destinations.length, lessThanOrEqualTo(5), reason: '$screen');
    }
    for (final rail in tester.widgetList<NavigationRail>(
      find.byType(NavigationRail),
    )) {
      expect(rail.destinations.length, lessThanOrEqualTo(5), reason: '$screen');
    }
    seen.add('$screen');
  }

  Finder inNav(String label) => find.descendant(
    of: find.byWidgetPredicate(
      (w) => w is NavigationBar || w is NavigationRail,
    ),
    matching: find.text(label),
  );
}

Future<Set<String>> _run(
  WidgetTester tester,
  Locale locale,
  Size size,
  double textScale,
) async {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  // The phone is set to dark; the app stays light (UI-EVIDENCE.md 4.1).
  tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  final semantics = tester.ensureSemantics();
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
  await tester.enterText(
    find.byKey(const ValueKey('first-account-name')),
    'Achieng',
  );
  await _typePin(tester, goodPin);
  await _typePin(tester, goodPin);
  await t.at(RecoveryCodeScreen);
  final paper = await recordRecoveryCode(tester);

  // The hub, with records in the store.
  await t.at(PatientListHubScreen);
  final store = (container.read(sessionProvider) as SessionUnlocked).store;
  await _settle(tester, _seed(store));

  await _tap(tester, find.byTooltip(l.hubNewList));
  await t.at(CreateListDialog);
  await tester.enterText(
    find.descendant(
      of: find.byType(CreateListDialog),
      matching: find.byType(TextField),
    ),
    'Ward 3 medical, Monday',
  );
  await _tap(tester, find.text(l.create));
  await _until(
    tester,
    find.descendant(
      of: find.byType(PatientListHubScreen),
      matching: find.text('Ward 3 medical, Monday'),
    ),
  );
  final listTile = find.descendant(
    of: find.byType(ListTile),
    matching: find.text('Ward 3 medical, Monday'),
  );
  if (listTile.evaluate().isNotEmpty) {
    await tester.longPress(listTile);
  } else {
    // On a phone the lists are tabs, which offer no way to the sheet: it is
    // opened here so its layout is still checked.
    final list = container.read(patientListsProvider).value!.single;
    // Not awaited: it completes when the sheet is closed, below.
    showModalBottomSheet<void>(
      context: tester.element(find.byType(PatientListHubScreen)),
      builder: (_) => ListOptionsSheet(list: list),
    );
  }
  await tester.pump();
  await t.at(ListOptionsSheet);
  Navigator.of(tester.element(find.byType(ListOptionsSheet))).pop();
  await tester.pump();

  // A patient chart, every tab.
  await tester.enterText(
    find.descendant(
      of: find.byType(PatientListHubScreen),
      matching: find.byType(TextField),
    ),
    'Nakato',
  );
  await _until(tester, find.byType(PatientRow));
  await _tap(tester, find.byType(PatientRow));
  await t.at(PatientShellScreen);
  await t.at(PatientSummaryScreen);

  await _tap(tester, t.inNav(l.tabProblems));
  await t.at(ProblemListScreen);
  await _tap(tester, find.byTooltip(l.addProblemTooltip));
  await t.at(AddProblemDialog);
  await _tap(tester, find.text(l.cancel));

  await _tap(tester, t.inNav(l.tabMeds));
  await t.at(MedicationListScreen);

  await _tap(tester, t.inNav(l.tabAllergies));
  await t.at(AllergyListScreen);
  await _tap(tester, find.byTooltip(l.addAllergyTooltip));
  await t.at(AddAllergyDialog);
  await _tap(tester, find.text(l.cancel));

  await _tap(tester, t.inNav(l.tabVitals));
  await t.at(VitalsScreen);

  await _tap(tester, t.inNav(l.tabNotes));
  await t.at(NotesListScreen);

  await _tap(tester, find.byType(AutoLeadingButton));
  await _until(tester, find.byType(PatientShellScreen), gone: true);
  await t.at(PatientListHubScreen);

  // People: add one, set a PIN.
  await _tap(tester, find.byTooltip(l.hubPeople));
  await t.at(PeopleScreen);
  await _tap(tester, find.text(l.peopleAddPerson));
  await t.at(AddPersonScreen);
  await tester.enterText(
    find.descendant(
      of: find.byType(AddPersonScreen),
      matching: find.byType(TextField),
    ),
    'Okello',
  );
  await _typePin(tester, otherPin);
  await _typePin(tester, otherPin);
  await _until(tester, find.byType(AddPersonScreen), gone: true);
  await t.at(PeopleScreen);
  await _tap(tester, find.text(l.peopleSetNewPin));
  await t.at(ResetPinScreen);
  await _typePin(tester, goodPin);
  await _typePin(tester, goodPin);
  await _until(tester, find.byType(ResetPinScreen), gone: true);
  await t.at(PeopleScreen);
  // The app bar's back button, by its tooltip in the language shown.
  await _tap(
    tester,
    find.byTooltip(
      MaterialLocalizations.of(
        tester.element(find.byType(PeopleScreen)),
      ).backButtonTooltip,
    ),
  );

  await _until(tester, find.byType(PeopleScreen), gone: true);
  await t.at(PatientListHubScreen);

  // Locked: a wrong PIN, then the recovery code.
  await _tap(tester, find.byTooltip(l.hubLock));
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
  semantics.dispose();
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

  testWidgets('the target check finds a small target and passes a big one', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    Future<void> button(double side) => tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox.square(
            dimension: side,
            child: Semantics(
              button: true,
              label: 'x',
              child: GestureDetector(onTap: () {}),
            ),
          ),
        ),
      ),
    );
    await button(48);
    expect((await _clinicalTapTarget.evaluate(tester)).passed, isFalse);
    await button(ScarabTheme.tapTarget);
    expect((await _clinicalTapTarget.evaluate(tester)).passed, isTrue);
    semantics.dispose();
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
        'ListOptionsSheet',
        'LanguageScreen',
      ]),
    );
  });

  for (final locale in AppLocalizations.supportedLocales) {
    for (final MapEntry(key: name, value: (size, scale)) in _sizes.entries) {
      testWidgets('every screen, ${locale.toLanguageTag()}, $name', (
        tester,
      ) async {
        final seen = await _run(tester, locale, size, scale);
        expect(everyScreen.difference(seen), isEmpty);
      });
    }
  }
}
