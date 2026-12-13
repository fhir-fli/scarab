import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/app.dart';
import 'package:scarab/core/security/roles.dart';
import 'package:scarab/features/auth/screens/sign_in_screens.dart';
import 'package:scarab/features/patient_list_hub/screens/patient_list_hub_screen.dart';

import '../../../helpers/helpers.dart';

// People on a laptop-wide window: the list and the open person side by
// side from 840 wide (the-tinkering people-v1, after patients-v12), and a
// lead giving and taking roles with the switches.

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
  testWidgets('wide: list and person side by side; a lead gives Lead, then '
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

    await _tap(tester, find.byTooltip('People on this device'));
    await _until(tester, find.text('Choose a person'));
    await _tap(tester, find.text('Add a person'));
    await _until(tester, find.byType(AddPersonScreen));
    await enterName(tester, 'Okello');
    await _typePin(tester, otherPin);
    await _typePin(tester, otherPin);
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
    expect(_on(tester, _switch('lead', okello.id)), isFalse);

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
      'Generalist Medical Practitioners',
    );
    // Then a nurse, saved and logged.
    await _tap(tester, find.byKey(ValueKey('occupation-${okello.id}-1')));
    await tester.tap(find.text('Nursing Professionals').last);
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
    await _until(tester, find.byType(SnackBar), gone: true);

    // Achieng is the only lead: her Lead switch cannot be moved.
    await _tap(tester, find.text('Achieng (you)'));
    await _until(tester, _switch('lead', achieng.id));
    expect(_movable(tester, _switch('lead', achieng.id)), isFalse);
    expect(
      find.text(
        'The only lead on this phone. Make someone else a lead first',
      ),
      findsOneWidget,
    );

    // She makes Okello a lead; then her own switch can move.
    await _tap(tester, find.text('Okello'));
    await _until(tester, _switch('lead', okello.id));
    await _tap(tester, _switch('lead', okello.id));
    await _until(
      tester,
      find.text('Changed. Logged; everyone else on this phone is told.'),
    );
    await _until(
      tester,
      find.byWidgetPredicate(
        (w) =>
            w is SwitchListTile &&
            w.key == ValueKey('role-lead-${okello.id}') &&
            w.value,
      ),
    );
    expect(
      (await tester.runAsync(rig.registry.read))!
          .firstWhere((a) => a.id == okello.id)
          .lead,
      isTrue,
    );

    await _tap(tester, find.text('Achieng (you)'));
    await _until(
      tester,
      find.byWidgetPredicate(
        (w) =>
            w is SwitchListTile &&
            w.key == ValueKey('role-lead-${achieng.id}') &&
            w.onChanged != null,
      ),
    );
    // Giving up her own Lead: the Add button and every switch go, as she
    // is no longer a lead.
    await _tap(tester, _switch('lead', achieng.id));
    await _until(tester, find.text('Only a lead can change roles.'));
    // The Add button shrinks away over a moment.
    await _until(tester, find.text('Add a person'), gone: true);
    expect(_movable(tester, _switch('clinician', achieng.id)), isFalse);
    final stored = (await tester.runAsync(rig.registry.read))!;
    expect(
      [
        for (final a in stored)
          if (a.lead) a.name,
      ],
      ['Okello'],
    );
    expect(
      stored.firstWhere((a) => a.id == achieng.id).roles,
      {ScarabRole.clinician},
    );
  });
}
