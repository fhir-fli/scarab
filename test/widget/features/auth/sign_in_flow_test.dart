import 'dart:io';

import 'package:flutter/services.dart'
    show JSONMethodCodec, MethodCall, SystemChannels;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/app.dart';
import 'package:scarab/core/security/key_vault.dart';
import 'package:scarab/core/security/scarab_clipboard.dart';
import 'package:scarab/features/auth/screens/sign_in_screens.dart';
import 'package:scarab/features/auth/widgets/password_field.dart';
import 'package:scarab/features/auth/widgets/pin_pad.dart';
import 'package:scarab/features/patient_list_hub/screens/patient_list_hub_screen.dart';
import 'package:scarab/features/settings/screens/settings_screen.dart';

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

Future<void> _typePassword(WidgetTester tester, String password) async {
  await tester.enterText(find.byKey(const ValueKey('password')), password);
  await tester.pump();
  await tester.tap(find.byKey(const ValueKey('password-ok')));
  await tester.pump();
}

Future<void> _pumpApp(
  WidgetTester tester,
  SessionRig rig, {
  bool biometricsAllowed = true,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.625;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: rig.overrides(biometricsAllowed: biometricsAllowed).cast(),
      child: const ScarabApp(),
    ),
  );
}

/// A new phone set up for Achieng with [goodPin], at the hub.
Future<SessionRig> _setUp(
  WidgetTester tester, {
  bool biometricsAllowed = true,
}) async {
  final rig = (await tester.runAsync(SessionRig.create))!;
  await _pumpApp(tester, rig, biometricsAllowed: biometricsAllowed);
  await _until(tester, find.text('Set up this device'));
  await enterName(tester, 'Achieng');
  await _typePin(tester, goodPin);
  await _typePin(tester, goodPin);
  await recordRecoveryCode(tester);
  await _until(tester, _hub);
  return rig;
}

Finder get _hub => find.byType(PatientListHubScreen);

/// The back button of the page on top. This file's flows pump without
/// moving the test clock, so a page just opened is still drawn over the
/// one below with both back buttons on screen; the last is the top one.
Future<void> _pageBack(WidgetTester tester) async {
  await tester.tap(find.byType(BackButton).last);
  await tester.pump();
}

/// Back from Settings, where People now is (the-tinkering join-v2), to
/// the hub.
Future<void> _leaveSettings(WidgetTester tester) async {
  // Past the page closing above, so the back button left is Settings'.
  await tester.pump(const Duration(seconds: 1));
  await _until(tester, find.byType(SettingsScreen));
  await _pageBack(tester);
  await tester.pump(const Duration(seconds: 1));
  expect(find.byType(SettingsScreen), findsNothing);
  await _until(tester, _hub);
}

/// On People, opens the signed-in person's own page.
Future<void> _openMe(WidgetTester tester) async {
  await _until(tester, find.textContaining('(you)'));
  await tester.tap(find.textContaining('(you)'));
  await _until(tester, find.byType(PersonDetail));
}

/// Scrolls the open person's page until [f] is built: the page is a list
/// that builds only what is near the screen, and the PIN button sits under
/// the roles, occupation and specialty.
Future<void> _scrollPersonTo(WidgetTester tester, Finder f) async {
  await _until(tester, find.byType(PersonDetail));
  await tester.scrollUntilVisible(
    f,
    200,
    scrollable: find
        .descendant(
          of: find.byType(PersonDetail),
          matching: find.byType(Scrollable),
        )
        .first,
  );
}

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
  testWidgets('setup asks for the name, then the work, before the PIN; '
      'Enter moves on', (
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
    expect(find.text('Your work'), findsOneWidget);
    expect(find.byType(PinPad), findsNothing);

    // The one who sets up can add people and needs no other role, but must
    // give an occupation (people-v1).
    expect(
      find.byKey(const ValueKey('work-always-adds-people')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('work-role-adds-people')), findsNothing);
    await tester.ensureVisible(find.byKey(const ValueKey('work-next')));
    await tester.tap(find.byKey(const ValueKey('work-next')));
    await tester.pump();
    expect(find.text('Choose your occupation'), findsOneWidget);
    expect(find.byType(PinPad), findsNothing);

    await chooseWork(tester);
    expect(find.byType(PinPad), findsOneWidget);
    expect(find.text('Achieng'), findsOneWidget);

    // The name can still be changed, and what was typed is kept; then the
    // work step again, with what was chosen kept.
    await tester.tap(find.byKey(const ValueKey('person-name-change')));
    await tester.pump();
    expect(find.byType(PinPad), findsNothing);
    expect(find.widgetWithText(TextField, 'Achieng'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('person-name-next')));
    await tester.pump();
    final clinician = tester.widget<CheckboxListTile>(
      find.byKey(const ValueKey('work-role-clinician')),
    );
    expect(clinician.value, isTrue);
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

    await openPeople(tester);
    await _until(tester, find.text('Add a person'));
    await tester.tap(find.text('Add a person'));
    await _until(tester, find.text('Their name'));
    expect(find.byType(PinPad), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('person-name')), 'Okello');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('person-name-next')));
    await tester.pump();
    // Adding someone needs a role; adding people is offered (people-v1).
    expect(find.text('Their work'), findsOneWidget);
    expect(find.byKey(const ValueKey('work-role-adds-people')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('work-next')));
    await tester.tap(find.byKey(const ValueKey('work-next')));
    await tester.pump();
    expect(find.text('Choose at least one'), findsOneWidget);
    expect(find.text('Choose their occupation'), findsOneWidget);
    expect(find.byType(PinPad), findsNothing);
    await chooseWork(tester);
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

      await tapAccountItem(tester, 'Lock');
      await _until(tester, find.text('Achieng'));
      expect(_hub, findsNothing);

      await _typePin(tester, otherPin);
      await _until(tester, find.text('Wrong PIN. 9 tries left.'));
      expect(_message, 'Wrong PIN. 9 tries left.');

      await _typePin(tester, goodPin);
      await _until(tester, _hub);
    },
  );

  testWidgets('put in the background returns to the PIN screen; the '
      'notification shade does not', (tester) async {
    final rig = (await tester.runAsync(SessionRig.create))!;
    await _pumpApp(tester, rig);
    await _until(tester, find.text('Set up this device'));
    await enterName(tester, 'Achieng');
    await _typePin(tester, goodPin);
    await _typePin(tester, goodPin);
    await recordRecoveryCode(tester);
    await _until(tester, _hub);

    // Shade pulled down and pushed back: still on screen, still signed in.
    [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    for (var i = 0; i < 25; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(_hub, findsOneWidget);

    // The home button: out of sight, then back.
    [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    await _until(tester, find.text('Achieng'));
    expect(_hub, findsNothing);
  });

  testWidgets('words copied while signed in are gone once the app locks', (
    tester,
  ) async {
    await _setUp(tester);
    // Without ScarabBinding (a test binding), so put the copy in as the
    // binding's clipboard would take it.
    await ScarabClipboard.instance.intercept(
      SystemChannels.platform.name,
      const JSONMethodCodec().encodeMethodCall(
        const MethodCall('Clipboard.setData', {'text': 'BP 150/95'}),
      ),
      (_) => null,
    );
    await tester.pump();
    expect(ScarabClipboard.instance.text, 'BP 150/95');
    [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    await _until(tester, find.text('Achieng'));
    expect(ScarabClipboard.instance.text, isNull);
  });

  testWidgets('a right PIN whose records will not open says so, and the '
      'PIN pad works again', (tester) async {
    // Pixel 7, 2026-12-24: the open threw, unhandled, and the PIN pad
    // stayed disabled with no message until the app was killed.
    final rig = (await tester.runAsync(SessionRig.create))!;
    await _pumpApp(tester, rig);
    await _until(tester, find.text('Set up this device'));
    await enterName(tester, 'Achieng');
    await _typePin(tester, goodPin);
    await _typePin(tester, goodPin);
    await recordRecoveryCode(tester);
    await _until(tester, _hub);
    // Out of sight and back: locked.
    [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    await _until(tester, find.byType(PinPad));
    // Locked and closed before the file is touched.
    for (var i = 0; i < 25; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }

    // The store's files replaced by random bytes: a damaged file.
    await tester.runAsync(() async {
      final dir = rig.storeFile.parent;
      for (final f in dir.listSync().whereType<File>()) {
        f.deleteSync();
      }
      rig.storeFile.writeAsBytesSync(List.generate(65536, (i) => i * 7 % 251));
    });
    final reported = <FlutterErrorDetails>[];
    final before = FlutterError.onError;
    FlutterError.onError = reported.add;
    try {
      await _typePin(tester, goodPin);
      await _until(
        tester,
        find.textContaining('records on this phone could not be opened'),
      );
      final key = tester.widget<FilledButton>(
        find.byKey(const ValueKey('pin-key-1')),
      );
      expect(key.onPressed, isNotNull, reason: 'the PIN pad works again');
      expect(reported, isNotEmpty);
    } finally {
      FlutterError.onError = before;
    }
  });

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

    await openPeople(tester);
    await _until(tester, find.text('Add a person'));
    await tester.tap(find.text('Add a person'));
    await _until(tester, find.text('Their name'));
    await enterName(tester, 'Okello');
    await _typePin(tester, otherPin);
    await _typePin(tester, otherPin);
    await verifyWith(tester, goodPin);
    // Back on the People screen, with both listed.
    await _until(tester, find.widgetWithText(ListTile, 'Okello'));
    expect(find.text('Their name'), findsNothing);
    expect(find.widgetWithText(ListTile, 'Achieng (you)'), findsOneWidget);
    expect(
      find.widgetWithText(
        ListTile,
        'Clinician · Generalist medical practitioner',
      ),
      findsOneWidget,
    );

    await _pageBack(tester);
    await _leaveSettings(tester);
    await tapAccountItem(tester, 'Lock');
    await _until(tester, find.text('Who are you?'));
    await tester.tap(find.text('Okello'));
    await _until(tester, find.byType(PinPad));
    await _typePin(tester, otherPin);
    await _until(tester, _hub);

    // Okello cannot add people: he may change his own PIN, nothing else.
    // Settings does not offer him the main server (SCREEN-JOIN section 2).
    await tapAccountItem(tester, 'Settings');
    await _until(tester, find.byKey(const ValueKey('settings-people')));
    expect(find.byKey(const ValueKey('settings-main-server')), findsNothing);
    expect(find.text('Main server'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('settings-people')));
    await tester.pump();
    // The list of people is read from disk; wait for it.
    await _until(
      tester,
      find.text(
        'You cannot add people or set PINs and passwords on this phone. '
        'Ask someone who can.',
      ),
    );
    expect(find.text('Add a person'), findsNothing);
    expect(find.byKey(const ValueKey('make-recovery-code')), findsNothing);
    await _openMe(tester);
    await _scrollPersonTo(tester, find.text('Change my PIN or password'));
    expect(
      find.text(
        'Ask someone who can add people on this phone to change roles.',
      ),
      findsOneWidget,
    );
    // Every role switch is there, and none can be moved.
    final switches = tester.widgetList<SwitchListTile>(
      find.byType(SwitchListTile),
    );
    expect(switches.length, greaterThanOrEqualTo(4));
    expect(
      switches.where((s) => s.key != const ValueKey('biometric-switch')),
      everyElement(
        isA<SwitchListTile>().having((s) => s.onChanged, 'onChanged', isNull),
      ),
    );
    await _pageBack(tester);
    await _until(tester, find.text('Achieng'));
    await tester.tap(find.text('Achieng'));
    await _until(tester, find.byType(PersonDetail));
    expect(find.text('Set new PIN or password'), findsNothing);
    expect(find.text('Show code for another phone'), findsNothing);
  });

  // Grey, 2026-11-29: "We should allow letters, but we shouldn't call it a
  // pin, we should call it a password".
  testWidgets('setup with a password; sign-in then asks for the password', (
    tester,
  ) async {
    final rig = (await tester.runAsync(SessionRig.create))!;
    await _pumpApp(tester, rig);
    await _until(tester, find.text('Set up this device'));
    await enterName(tester, 'Achieng');
    // A PIN is the default.
    expect(find.byType(PinPad), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('secret-kind-password')));
    await tester.pump();
    expect(find.byType(PinPad), findsNothing);
    expect(
      find.text('Choose a password of 6 or more characters'),
      findsOneWidget,
    );

    // Common, and the person's own name, are refused with the reason.
    await _typePassword(tester, 'iloveyou');
    expect(
      find.text('This password is one of the most often used. Pick another.'),
      findsOneWidget,
    );
    await _typePassword(tester, 'achieng');
    expect(
      find.text("Do not use your name or the app's name. Pick another."),
      findsOneWidget,
    );
    await _typePassword(tester, 'mango-tree-41');
    expect(find.text('Enter it again'), findsOneWidget);
    await _typePassword(tester, 'mango-tree-41');
    await recordRecoveryCode(tester);
    await _until(tester, _hub);

    await tapAccountItem(tester, 'Lock');
    await _until(tester, find.byType(PasswordField));
    expect(find.byType(PinPad), findsNothing);
    await _typePassword(tester, 'mango-tree-42');
    await _until(tester, find.text('Wrong password. 9 tries left.'));
    await _typePassword(tester, 'mango-tree-41');
    await _until(tester, _hub);
  });

  testWidgets('the password can be shown while it is typed', (tester) async {
    final rig = (await tester.runAsync(SessionRig.create))!;
    await _pumpApp(tester, rig);
    await _until(tester, find.text('Set up this device'));
    await enterName(tester, 'Achieng');
    await tester.tap(find.byKey(const ValueKey('secret-kind-password')));
    await tester.pump();
    final field = find.byKey(const ValueKey('password'));
    bool hidden() => tester.widget<TextField>(field).obscureText;
    expect(hidden(), isTrue);
    await tester.tap(find.byKey(const ValueKey('password-show')));
    await tester.pump();
    expect(hidden(), isFalse);
  });

  // Grey, 2026-11-29: "yes, we should use a fingerprint or face".
  testWidgets('after a second person is added, People shows the '
      'shared-phone note, not the fingerprint switch', (tester) async {
    await _setUp(tester);
    await openPeople(tester);
    await _openMe(tester);
    await _until(tester, find.byKey(const ValueKey('biometric-switch')));
    await _pageBack(tester);

    await _until(tester, find.text('Add a person'));
    await tester.tap(find.text('Add a person'));
    await _until(tester, find.text('Their name'));
    await enterName(tester, 'Okello');
    await _typePin(tester, otherPin);
    await _typePin(tester, otherPin);
    await verifyWith(tester, goodPin);
    await _until(tester, find.widgetWithText(ListTile, 'Okello'));
    await _openMe(tester);

    // Seen on the OnePlus CPH2749, 2026-12-08: the switch stayed.
    await _until(tester, find.byKey(const ValueKey('biometric-note')));
    expect(find.byKey(const ValueKey('biometric-switch')), findsNothing);
  });

  testWidgets('fingerprint turned on in People signs in without the PIN', (
    tester,
  ) async {
    final rig = await _setUp(tester);
    await openPeople(tester);
    await _openMe(tester);
    await _until(tester, find.byKey(const ValueKey('biometric-switch')));
    await tester.tap(find.byKey(const ValueKey('biometric-switch')));
    await verifyWith(tester, goodPin);
    await _until(
      tester,
      find.byWidgetPredicate(
        (w) =>
            w is SwitchListTile &&
            w.key == const ValueKey('biometric-switch') &&
            w.value,
      ),
    );
    await _pageBack(tester);
    await _until(tester, find.byType(PeopleScreen));
    // Past the person's page closing, so the back button left is People's.
    await tester.pump(const Duration(seconds: 1));
    await _pageBack(tester);
    await _leaveSettings(tester);

    final before = rig.vault.reads.length;
    await tapAccountItem(tester, 'Lock');
    // The sign-in screen asks for the fingerprint at once; the fake phone
    // matches it, so the hub opens with no PIN typed.
    await _until(tester, find.byType(PinPad));
    await _until(tester, _hub);
    expect(rig.vault.reads.skip(before).single.$2, VaultGate.biometric);
  });

  testWidgets('a dismissed fingerprint prompt leaves the button and the PIN', (
    tester,
  ) async {
    final rig = await _setUp(tester);
    await openPeople(tester);
    await _openMe(tester);
    await _until(tester, find.byKey(const ValueKey('biometric-switch')));
    await tester.tap(find.byKey(const ValueKey('biometric-switch')));
    await verifyWith(tester, goodPin);
    await _until(
      tester,
      find.byWidgetPredicate(
        (w) =>
            w is SwitchListTile &&
            w.key == const ValueKey('biometric-switch') &&
            w.value,
      ),
    );
    await _pageBack(tester);
    await _until(tester, find.byType(PeopleScreen));
    // Past the person's page closing, so the back button left is People's.
    await tester.pump(const Duration(seconds: 1));
    await _pageBack(tester);
    await _leaveSettings(tester);

    rig.vault.nextFailure = const VaultCancelled();
    await tapAccountItem(tester, 'Lock');
    // The first prompt is asked by itself and dismissed; the button stays,
    // and is not used up.
    await _until(tester, find.byKey(const ValueKey('use-biometric')));
    final enabled = find.byWidgetPredicate(
      (w) =>
          w is OutlinedButton &&
          w.key == const ValueKey('use-biometric') &&
          w.onPressed != null,
    );
    // While the first prompt is up the button is greyed; it comes back
    // once the prompt is dismissed.
    await _until(
      tester,
      find.byWidgetPredicate(
        (w) =>
            w is OutlinedButton &&
            w.key == const ValueKey('use-biometric') &&
            w.onPressed == null,
      ),
    );
    // The prompt is asked once the last session's store is closed
    // (SessionController._closed), after the button greys.
    await _until(tester, enabled);
    expect(rig.vault.nextFailure, isNull, reason: 'asked once by itself');
    expect(find.byType(PinPad), findsOneWidget);
    // Not asked again by itself: the read count stays where it is.
    final reads = rig.vault.reads.length;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    expect(rig.vault.reads, hasLength(reads));
    await tester.tap(find.byKey(const ValueKey('use-biometric')));
    await _until(tester, _hub);
  });

  testWidgets('turned off by the organisation, People has no switch', (
    tester,
  ) async {
    await _setUp(tester, biometricsAllowed: false);
    await openPeople(tester);
    await _openMe(tester);
    await _scrollPersonTo(tester, find.text('Change my PIN or password'));
    await tester.pump();
    expect(find.byKey(const ValueKey('biometric-switch')), findsNothing);
    expect(find.byKey(const ValueKey('biometric-note')), findsNothing);
  });

  testWidgets('no fingerprint on the phone: People says to add one', (
    tester,
  ) async {
    final rig = (await tester.runAsync(
      () => SessionRig.create(
        vault: MemoryKeyVault(biometric: BiometricAvailability.notEnrolled),
      ),
    ))!;
    await _pumpApp(tester, rig);
    await _until(tester, find.text('Set up this device'));
    await enterName(tester, 'Achieng');
    await _typePin(tester, goodPin);
    await _typePin(tester, goodPin);
    await recordRecoveryCode(tester);
    await _until(tester, _hub);
    await openPeople(tester);
    await _openMe(tester);
    await _until(
      tester,
      find.text("Add a fingerprint or face in the phone's settings first."),
    );
    expect(find.byKey(const ValueKey('biometric-switch')), findsNothing);
  });

  test('PIN keys are about 10 mm', () {
    // 1 dp = 1/160 inch; 10 mm is 63 dp.
    expect(pinKeySize, closeTo(63, 0.1));
  });
}
