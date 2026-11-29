import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/app.dart';
import 'package:scarab/core/security/key_vault.dart';
import 'package:scarab/features/auth/widgets/pin_pad.dart';
import 'package:scarab/features/patient_list_hub/screens/patient_list_hub_screen.dart';

import '../../../helpers/helpers.dart';

/// Lets real work finish (file I/O, the store's isolate, Argon2id) and
/// pumps until [finder] shows, or fails.
Future<void> _until(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 1500; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    if (finder.evaluate().isNotEmpty) return;
  }
  fail('Never showed: $finder');
}

Future<void> _typePin(WidgetTester tester, String pin) async {
  for (final d in pin.split('')) {
    await tester.tap(find.byKey(ValueKey('pin-key-$d')));
    await tester.pump();
  }
  await tester.tap(find.byKey(const ValueKey('pin-key-OK')));
  await tester.pump();
}

Future<void> _pumpApp(WidgetTester tester, SessionRig rig) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.625;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(overrides: rig.overrides().cast(), child: const ScarabApp()),
  );
}

Finder get _hub => find.byType(PatientListHubScreen);

String? get _message =>
    (find
                .byKey(const ValueKey('session-message'))
                .evaluate()
                .firstOrNull
                ?.widget
            as Text?)
        ?.data;

void main() {
  testWidgets('no screen lock: says so and offers nothing else', (
    tester,
  ) async {
    final rig = await tester.runAsync(
      () => SessionRig.create(
        vault: MemoryKeyVault(
          statusToReport: const VaultStatus(
            screenLockSet: false,
            securityLevel: VaultSecurityLevel.strongBox,
          ),
        ),
      ),
    );
    await _pumpApp(tester, rig!);
    await _until(tester, find.textContaining('Set a screen lock'));
    expect(find.byType(PinPad), findsNothing);
  });

  // Grey on the device, 2026-11-28: the PIN pad came first, the PIN he
  // chose was thrown away for want of a name, and Enter on the name did
  // nothing.
  testWidgets('setup asks for the name before the PIN; Enter moves on', (
    tester,
  ) async {
    final rig = (await tester.runAsync(SessionRig.create))!;
    await _pumpApp(tester, rig);
    await _until(tester, find.text('Set up this device'));
    expect(find.byType(PinPad), findsNothing);

    // Next does nothing until there is a name.
    await tester.tap(find.byKey(const ValueKey('person-name-next')));
    await tester.pump();
    expect(find.byType(PinPad), findsNothing);

    await tester.enterText(
      find.byKey(const ValueKey('person-name')),
      'Achieng',
    );
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pump();
    expect(find.byType(PinPad), findsOneWidget);
    expect(find.text('Achieng'), findsOneWidget);

    // The name can still be changed, and what was typed is kept.
    await tester.tap(find.byKey(const ValueKey('person-name-change')));
    await tester.pump();
    expect(find.byType(PinPad), findsNothing);
    expect(find.widgetWithText(TextField, 'Achieng'), findsOneWidget);
  });

  testWidgets('adding a person asks for their name before the PIN', (
    tester,
  ) async {
    final rig = (await tester.runAsync(SessionRig.create))!;
    await _pumpApp(tester, rig);
    await _until(tester, find.text('Set up this device'));
    await enterName(tester, 'Achieng');
    await _typePin(tester, goodPin);
    await _typePin(tester, goodPin);
    await recordRecoveryCode(tester);
    await _until(tester, _hub);

    await tester.tap(find.byTooltip('People on this device'));
    await _until(tester, find.text('Add a person'));
    await tester.tap(find.text('Add a person'));
    await _until(tester, find.text('Their name'));
    expect(find.byType(PinPad), findsNothing);
    await enterName(tester, 'Okello');
    expect(find.byType(PinPad), findsOneWidget);
  });

  testWidgets(
    'first account, lock, wrong PIN, right PIN',
    (tester) async {
      final rig = (await tester.runAsync(SessionRig.create))!;
      await _pumpApp(tester, rig);
      await _until(tester, find.text('Set up this device'));

      await enterName(tester, 'Achieng');
      // A common PIN is refused at once.
      await _typePin(tester, '123456');
      expect(
        find.byKey(const ValueKey('pin-problem')),
        findsOneWidget,
      );
      // Two different PINs start again.
      await _typePin(tester, goodPin);
      await _typePin(tester, otherPin);
      expect(
        find.text('The two PINs were different. Start again.'),
        findsOneWidget,
      );
      await _typePin(tester, goodPin);
      await _typePin(tester, goodPin);
      await recordRecoveryCode(tester);
      await _until(tester, _hub);

      await tester.tap(find.byTooltip('Lock'));
      await _until(tester, find.text('Achieng'));
      expect(_hub, findsNothing);

      await _typePin(tester, otherPin);
      await _until(tester, find.text('Wrong PIN. 9 tries left.'));
      expect(_message, 'Wrong PIN. 9 tries left.');

      await _typePin(tester, goodPin);
      await _until(tester, _hub);
    },
  );

  testWidgets('15 minutes untouched returns to the PIN screen', (
    tester,
  ) async {
    final rig = (await tester.runAsync(SessionRig.create))!;
    await _pumpApp(tester, rig);
    await _until(tester, find.text('Set up this device'));
    await enterName(tester, 'Achieng');
    await _typePin(tester, goodPin);
    await _typePin(tester, goodPin);
    await recordRecoveryCode(tester);
    await _until(tester, _hub);

    // The phone slept: no timer ran, the clock moved on, the app resumed.
    rig.clock.advance(const Duration(minutes: 15));
    // The order the framework allows (AppLifecycleListener).
    [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    await _until(tester, find.text('Locked after 15 minutes without use.'));
    expect(_hub, findsNothing);
  });

  testWidgets('adding a colleague lists them and they can sign in', (
    tester,
  ) async {
    final rig = (await tester.runAsync(SessionRig.create))!;
    await _pumpApp(tester, rig);
    await _until(tester, find.text('Set up this device'));
    await enterName(tester, 'Achieng');
    await _typePin(tester, goodPin);
    await _typePin(tester, goodPin);
    await recordRecoveryCode(tester);
    await _until(tester, _hub);

    await tester.tap(find.byTooltip('People on this device'));
    await _until(tester, find.text('Add a person'));
    await tester.tap(find.text('Add a person'));
    await _until(tester, find.text('Their name'));
    await enterName(tester, 'Okello');
    await _typePin(tester, otherPin);
    await _typePin(tester, otherPin);
    // Back on the People screen, with both listed.
    await _until(tester, find.widgetWithText(ListTile, 'Okello'));
    expect(find.text('Their name'), findsNothing);
    expect(find.widgetWithText(ListTile, 'Achieng'), findsOneWidget);

    await tester.pageBack();
    await _until(tester, _hub);
    await tester.tap(find.byTooltip('Lock'));
    await _until(tester, find.text('Who are you?'));
    await tester.tap(find.text('Okello'));
    await _until(tester, find.byType(PinPad));
    await _typePin(tester, otherPin);
    await _until(tester, _hub);

    // Okello is not a lead: he may change his own PIN, nothing else.
    await tester.tap(find.byTooltip('People on this device'));
    // The list of people is read from disk; wait for it.
    await _until(tester, find.text('Change my PIN'));
    expect(
      find.text('Only a lead can add people or set PINs.'),
      findsOneWidget,
    );
    expect(find.text('Add a person'), findsNothing);
    expect(find.byKey(const ValueKey('make-recovery-code')), findsNothing);
    expect(find.text('Make lead'), findsNothing);
    expect(find.text('Set new PIN'), findsNothing);
  });

  test('PIN keys are about 10 mm', () {
    // 1 dp = 1/160 inch; 10 mm is 63 dp.
    expect(pinKeySize, closeTo(63, 0.1));
  });
}
