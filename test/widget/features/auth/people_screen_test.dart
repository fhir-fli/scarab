import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/app.dart';
import 'package:scarab/core/security/roles.dart';
import 'package:scarab/features/auth/screens/sign_in_screens.dart';
import 'package:scarab/features/patient_list_hub/screens/patient_list_hub_screen.dart';
import 'package:scarab/l10n/app_localizations.dart';

import '../../../helpers/helpers.dart';

// People on a laptop-wide window: the list and the open person side by
// side from 840 wide (the-tinkering people-v1, after patients-v12), and a
// someone who can add people giving and taking roles with the switches.

/// Lets real work finish and moves the test clock on with it, so pages
/// finish opening and closing as on a phone, until [finder] shows (or,
/// with [gone], has gone).
Future<void> _until(
  WidgetTester tester,
  Finder finder, {
  bool gone = false,
}) async {
  for (var i = 0; i < 1500; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
    if (finder.evaluate().isEmpty == gone) return;
  }
  fail('${gone ? 'Never went' : 'Never showed'}: $finder');
}

Future<void> _typePin(WidgetTester tester, String pin) async {
  for (final d in [...pin.split(''), 'OK']) {
    final key = find.byKey(ValueKey('pin-key-$d'));
    await tester.ensureVisible(key);
    await tester.tap(key);
    await tester.pump();
  }
}

/// Taps [f] once any page opening has finished, as a person would.
Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.pump(const Duration(seconds: 1));
  await tester.ensureVisible(f);
  await tester.pump();
  await tester.tap(f);
  await tester.pump();
}

Finder _switch(String role, String accountId) =>
    find.byKey(ValueKey('role-$role-$accountId'));

bool? _on(WidgetTester tester, Finder f) =>
    tester.widget<SwitchListTile>(f).value;

bool _movable(WidgetTester tester, Finder f) =>
    tester.widget<SwitchListTile>(f).onChanged != null;

void main() {
  // Grey 2026-12-14 (the-tinkering people-v2): no "lead" title. A phone
  // with one person shows nothing about adding people; with two, the
  // switch appears, and its give-it-away note is only for someone who can.
  testWidgets('one person: no switch and no "Adds people"; a second person '
      'brings the switch, locked on the only one who can', (tester) async {
    final rig = (await tester.runAsync(SessionRig.create))!;
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: rig.overrides().cast(),
        child: const ScarabApp(),
      ),
    );
    await _until(tester, find.text('Set up this device'));
    await enterName(tester, 'Achieng');
    await _typePin(tester, goodPin);
    await _typePin(tester, goodPin);
    await recordRecoveryCode(tester);
    await _until(tester, find.byType(PatientListHubScreen));
    await openPeople(tester);
    await _until(tester, find.text('Choose a person'));
    final achieng = (await tester.runAsync(rig.registry.read))!.single;
    expect(achieng.addsPeople, isTrue);

    await _until(tester, find.byKey(ValueKey('person-${achieng.id}')));
    await _tap(tester, find.byKey(ValueKey('person-${achieng.id}')));
    await _until(tester, find.byType(PersonDetail));
    expect(_switch('adds-people', achieng.id), findsNothing);
    expect(find.textContaining('Adds people'), findsNothing);
    expect(find.text('Can add people and set PINs'), findsNothing);

    // The row of a one-person phone's only person, holding nothing else:
    // their occupation, not "No role".
    final l10n = lookupAppLocalizations(const Locale('en'));
    expect(roleLine(l10n, achieng.copyWith(roles: {}), people: 1), '');
    expect(
      roleLine(l10n, achieng.copyWith(roles: {}), people: 2),
      'Adds people',
    );
    expect(
      roleLine(l10n, achieng.copyWith(roles: {}, addsPeople: false), people: 1),
      'No role',
    );

    await _tap(tester, find.text('Add a person'));
    await _until(tester, find.byType(AddPersonScreen));
    await enterName(tester, 'Okello');
    await _typePin(tester, otherPin);
    await _typePin(tester, otherPin);
    await verifyWith(tester, goodPin);
    await _until(tester, find.byType(AddPersonScreen), gone: true);
    expect(find.textContaining('Adds people, Clinician'), findsOneWidget);

    await _tap(tester, find.byKey(ValueKey('person-${achieng.id}')));
    await _until(tester, _switch('adds-people', achieng.id));
    expect(_on(tester, _switch('adds-people', achieng.id)), isTrue);
    expect(_movable(tester, _switch('adds-people', achieng.id)), isFalse);
    expect(
      find.text('Nobody else on this phone can. Give it to someone else first'),
      findsOneWidget,
    );
  });

  testWidgets('someone who can add people gives a person a specialty on '
      'their page: saved, logged, and on their row', (tester) async {
    final rig = (await tester.runAsync(SessionRig.create))!;
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: rig.overrides().cast(),
        child: const ScarabApp(),
      ),
    );
    await _until(tester, find.text('Set up this device'));
    await enterName(tester, 'Achieng');
    await _typePin(tester, goodPin);
    await _typePin(tester, goodPin);
    await recordRecoveryCode(tester);
    await _until(tester, find.byType(PatientListHubScreen));
    await openPeople(tester);
    await _until(tester, find.text('Add a person'));
    await _tap(tester, find.text('Add a person'));
    await _until(tester, find.byType(AddPersonScreen));
    await enterName(tester, 'Okello');
    await _typePin(tester, otherPin);
    await _typePin(tester, otherPin);
    await verifyWith(tester, goodPin);
    await _until(tester, find.byType(AddPersonScreen), gone: true);
    final okello = (await tester.runAsync(rig.registry.read))!.firstWhere(
      (a) => a.name == 'Okello',
    );
    expect(okello.specialty, isNull);

    await _tap(tester, find.byKey(ValueKey('person-${okello.id}')));
    final field = find.descendant(
      of: find.byKey(ValueKey('specialty-${okello.id}-0')),
      matching: find.byType(TextField),
    );
    await _until(tester, field);
    await _tap(tester, field);
    await tester.enterText(field, 'cardiology');
    await tester.pump(const Duration(seconds: 1));
    await _tap(
      tester,
      find.descendant(
        of: find.byType(ListView),
        matching: find.text('Cardiology'),
      ),
    );
    await _until(
      tester,
      find.text('Changed. Logged; everyone else on this phone is told.'),
    );
    final now = (await tester.runAsync(rig.registry.read))!.firstWhere(
      (a) => a.id == okello.id,
    );
    expect(now.specialty?.code, '394579002');
    // The row, and the line under their name on their page.
    await _until(
      tester,
      find.text('Clinician · Generalist medical practitioner · Cardiology'),
    );
    await _until(
      tester,
      find.text('Generalist medical practitioner · Cardiology'),
    );
  });

  testWidgets('wide: list and person side by side; someone who can add '
      'people gives that, then '
      'gives up their own, and the switches follow', (tester) async {
    final rig = (await tester.runAsync(SessionRig.create))!;
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: rig.overrides().cast(),
        child: const ScarabApp(),
      ),
    );
    await _until(tester, find.text('Set up this device'));
    await enterName(tester, 'Achieng');
    await _typePin(tester, goodPin);
    await _typePin(tester, goodPin);
    await recordRecoveryCode(tester);
    await _until(tester, find.byType(PatientListHubScreen));

    await openPeople(tester);
    await _until(tester, find.text('Choose a person'));
    await _tap(tester, find.text('Add a person'));
    await _until(tester, find.byType(AddPersonScreen));
    await enterName(tester, 'Okello');
    await _typePin(tester, otherPin);
    await _typePin(tester, otherPin);
    await verifyWith(tester, goodPin);
    await _until(tester, find.byType(AddPersonScreen), gone: true);

    final accounts = (await tester.runAsync(rig.registry.read))!;
    final achieng = accounts.firstWhere((a) => a.name == 'Achieng');
    final okello = accounts.firstWhere((a) => a.name == 'Okello');

    // Opened beside the list, not over it.
    await _tap(tester, find.text('Okello'));
    await _until(tester, find.byType(PersonDetail));
    expect(find.byType(PeopleScreen), findsOneWidget);
    expect(find.text('Choose a person'), findsNothing);
    expect(_on(tester, _switch('clinician', okello.id)), isTrue);
    expect(_on(tester, _switch('adds-people', okello.id)), isFalse);

    // "Another occupation", then cancelled: nothing is saved, and the
    // drop-down shows the stored occupation again.
    await _tap(tester, find.byKey(ValueKey('occupation-${okello.id}-0')));
    await tester.tap(find.text('Another occupation').last);
    await _until(tester, find.byKey(const ValueKey('occupation-words')));
    await _tap(tester, find.text('Cancel'));
    await _until(tester, find.byKey(ValueKey('occupation-${okello.id}-1')));
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(ValueKey('occupation-${okello.id}-1')),
              matching: find.byType(TextField),
            ),
          )
          .controller
          ?.text,
      'Generalist medical practitioner',
    );
    // Then a nurse, saved and logged.
    await _tap(tester, find.byKey(ValueKey('occupation-${okello.id}-1')));
    await tester.tap(find.text('Professional nurse').last);
    await _until(
      tester,
      find.text('Changed. Logged; everyone else on this phone is told.'),
    );
    expect(
      (await tester.runAsync(rig.registry.read))!
          .firstWhere((a) => a.id == okello.id)
          .occupation
          .code,
      '2221',
    );
    // The record keeps the ILO's group title; only the screen says one
    // person's name for it.
    expect(
      (await tester.runAsync(rig.registry.read))!
          .firstWhere((a) => a.id == okello.id)
          .occupation
          .title,
      'Nursing Professionals',
    );
    await _until(tester, find.byType(SnackBar), gone: true);

    // Achieng is the only one who can add people: her switch for it
    // cannot be moved.
    await _tap(tester, find.byKey(ValueKey('person-${achieng.id}')));
    await _until(tester, _switch('adds-people', achieng.id));
    expect(_movable(tester, _switch('adds-people', achieng.id)), isFalse);
    expect(
      find.text(
        'Nobody else on this phone can. Give it to someone else first',
      ),
      findsOneWidget,
    );

    // She lets Okello add people; then her own switch can move.
    await _tap(tester, find.text('Okello'));
    await _until(tester, _switch('adds-people', okello.id));
    await _tap(tester, _switch('adds-people', okello.id));
    await verifyWith(tester, goodPin);
    await _until(
      tester,
      find.text('Changed. Logged; everyone else on this phone is told.'),
    );
    await _until(
      tester,
      find.byWidgetPredicate(
        (w) =>
            w is SwitchListTile &&
            w.key == ValueKey('role-adds-people-${okello.id}') &&
            w.value,
      ),
    );
    expect(
      (await tester.runAsync(rig.registry.read))!
          .firstWhere((a) => a.id == okello.id)
          .addsPeople,
      isTrue,
    );

    await _tap(tester, find.byKey(ValueKey('person-${achieng.id}')));
    await _until(
      tester,
      find.byWidgetPredicate(
        (w) =>
            w is SwitchListTile &&
            w.key == ValueKey('role-adds-people-${achieng.id}') &&
            w.onChanged != null,
      ),
    );
    // Giving it up herself: the Add button and every switch go, as she
    // can no longer add people.
    await _tap(tester, _switch('adds-people', achieng.id));
    await _until(
      tester,
      find.text(
        'Ask someone who can add people on this phone to change roles.',
      ),
    );
    // The Add button shrinks away over a moment.
    await _until(tester, find.text('Add a person'), gone: true);
    expect(_movable(tester, _switch('clinician', achieng.id)), isFalse);
    final stored = (await tester.runAsync(rig.registry.read))!;
    expect(
      [
        for (final a in stored)
          if (a.addsPeople) a.name,
      ],
      ['Okello'],
    );
    expect(
      stored.firstWhere((a) => a.id == achieng.id).roles,
      {ScarabRole.clinician},
    );
  });
}
