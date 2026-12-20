import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/app.dart';
import 'package:scarab/features/auth/screens/person_code_screens.dart';
import 'package:scarab/features/auth/screens/sign_in_screens.dart';
import 'package:scarab/features/patient_list_hub/screens/patient_list_hub_screen.dart';

import '../../../helpers/helpers.dart';

/// Lets real work finish and pumps until [finder] shows (or, with [gone],
/// has gone), or fails.
Future<void> _until(
  WidgetTester tester,
  Finder finder, {
  bool gone = false,
}) async {
  for (var i = 0; i < 1500; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    if (finder.evaluate().isEmpty == gone) return;
  }
  fail('${gone ? 'Never went' : 'Never showed'}: $finder');
}

Future<void> _typePin(WidgetTester tester, String pin) async {
  for (final d in pin.split('')) {
    await tester.tap(find.byKey(ValueKey('pin-key-$d')));
    await tester.pump();
  }
  await tester.tap(find.byKey(const ValueKey('pin-key-OK')));
  await tester.pump();
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.tap(f);
  await tester.pump();
}

const _okello = 'urn:uuid:3f2a9c1e-5b7d-4e8f-9a0b-1c2d3e4f5a6b';

/// A new phone set up for Achieng, at the People screen.
Future<SessionRig> _atPeople(WidgetTester tester) async {
  final rig = (await tester.runAsync(SessionRig.create))!;
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.625;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(overrides: rig.overrides().cast(), child: const ScarabApp()),
  );
  await _until(tester, find.text('Set up this device'));
  await enterName(tester, 'Achieng');
  await _typePin(tester, goodPin);
  await _typePin(tester, goodPin);
  await recordRecoveryCode(tester);
  await _until(tester, find.byType(PatientListHubScreen));
  await openPeople(tester);
  await _until(tester, find.byType(PeopleScreen));
  return rig;
}

/// As [_atPeople], then Add a person, with the name step showing.
Future<SessionRig> _atAddPerson(WidgetTester tester) async {
  final rig = await _atPeople(tester);
  await _tap(tester, find.text('Add a person'));
  await _until(tester, find.byType(AddPersonScreen));
  return rig;
}

Future<void> _addOkello(WidgetTester tester) async {
  await enterName(tester, 'Okello');
  await _typePin(tester, otherPin);
  await _typePin(tester, otherPin);
  await verifyWith(tester, goodPin);
}

void main() {
  testWidgets('a person added by scanning the code from their other phone '
      'keeps its id', (tester) async {
    final rig = await _atAddPerson(tester);
    rig.codeToScan = 'some other code';
    await _tap(tester, find.byKey(const ValueKey('person-from-other-phone')));
    await _until(tester, find.byType(ScanPersonCodeScreen));
    // A code that is not a person's is passed over; the camera keeps
    // looking.
    await _tap(tester, find.byKey(const ValueKey('fake-scanner')));
    expect(find.byType(ScanPersonCodeScreen), findsOneWidget);
    rig.codeToScan = _okello;
    await _tap(tester, find.byKey(const ValueKey('fake-scanner')));
    await _until(tester, find.byType(ScanPersonCodeScreen), gone: true);
    expect(find.byKey(const ValueKey('person-code-linked')), findsOneWidget);

    await _addOkello(tester);
    await _until(tester, find.byType(AddPersonScreen), gone: true);
    final okello = (await tester.runAsync(rig.registry.read))!.firstWhere(
      (a) => a.name == 'Okello',
    );
    expect(okello.personId, _okello);
  });

  testWidgets('a typed code is checked, and can be taken back', (
    tester,
  ) async {
    final rig = await _atAddPerson(tester);
    await _tap(tester, find.byKey(const ValueKey('person-from-other-phone')));
    await _until(tester, find.byType(ScanPersonCodeScreen));
    await tester.enterText(
      find.byKey(const ValueKey('person-code-typed')),
      'Okello',
    );
    await _tap(tester, find.byKey(const ValueKey('person-code-use')));
    expect(find.text("That is not a person's code."), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('person-code-typed')),
      _okello.substring(9).toUpperCase(),
    );
    await _tap(tester, find.byKey(const ValueKey('person-code-use')));
    await _until(tester, find.byType(ScanPersonCodeScreen), gone: true);
    expect(find.byKey(const ValueKey('person-code-linked')), findsOneWidget);

    // Not the same person after all: added as someone new.
    await _tap(tester, find.byKey(const ValueKey('person-code-unlink')));
    expect(find.byKey(const ValueKey('person-code-linked')), findsNothing);
    await _addOkello(tester);
    await _until(tester, find.byType(AddPersonScreen), gone: true);
    final okello = (await tester.runAsync(rig.registry.read))!.firstWhere(
      (a) => a.name == 'Okello',
    );
    expect(okello.personId, isNot(_okello));
  });

  testWidgets('someone already on the phone is not added again, and the '
      'person adding is told who', (tester) async {
    final rig = await _atAddPerson(tester);
    final mine = (await tester.runAsync(rig.registry.read))!.single.personId;
    rig.codeToScan = mine;
    await _tap(tester, find.byKey(const ValueKey('person-from-other-phone')));
    await _until(tester, find.byType(ScanPersonCodeScreen));
    await _tap(tester, find.byKey(const ValueKey('fake-scanner')));
    await _until(tester, find.byType(ScanPersonCodeScreen), gone: true);
    await _addOkello(tester);
    await _until(
      tester,
      find.text('Achieng already has an account on this phone.'),
    );
    expect(await tester.runAsync(rig.registry.read), hasLength(1));
  });

  testWidgets("the People screen shows a person's code as a QR code and as "
      'text', (tester) async {
    final rig = await _atPeople(tester);
    final me = (await tester.runAsync(rig.registry.read))!.single;
    await _until(tester, find.byKey(ValueKey('person-${me.id}')));
    await _tap(tester, find.byKey(ValueKey('person-${me.id}')));
    await _until(tester, find.byKey(ValueKey('show-code-${me.id}')));
    await _tap(tester, find.byKey(ValueKey('show-code-${me.id}')));
    await _until(tester, find.byType(PersonCodeScreen));
    expect(find.byKey(const ValueKey('person-code-qr')), findsOneWidget);
    final text = tester.widget(
      find.byKey(const ValueKey('person-code-text')),
    ) as SelectableText;
    expect(text.data, me.personId);
  });
}
