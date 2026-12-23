// Lock from the account menu with a real main server in this process
// (Grey 2026-12-18; Miami screens' Lock dialog): with changes of the
// person's waiting it asks first; "Lock now" locks and leaves them on the
// phone; "Send, then lock" sends them and locks; with none waiting it
// locks at once.

import 'dart:async';
import 'dart:io';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/app.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/security/sign_in_audit.dart' show SessionEnd;
import 'package:scarab/features/auth/screens/sign_in_screens.dart';
import 'package:scarab/features/patient_list_hub/screens/patient_list_hub_screen.dart';
import 'package:scarab/features/patient_list_hub/widgets/lock_dialog.dart';
import 'package:scarab/l10n/l10n.dart';

import '../../../helpers/helpers.dart';

Future<void> _until(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 1500; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
    if (finder.evaluate().isNotEmpty) return;
  }
  fail('Never showed: $finder');
}

/// Waits for [future], made in the test's own zone, letting real time and
/// frames run meanwhile as the app's own calls get them.
Future<T> _wait<T>(WidgetTester tester, Future<T> future) async {
  var done = false;
  late T value;
  Object? error;
  unawaited(
    future.then(
      (v) {
        value = v;
        done = true;
      },
      onError: (Object e) {
        error = e;
        done = true;
      },
    ),
  );
  for (var i = 0; i < 3000 && !done; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  if (!done) fail('Never finished');
  // ignore: only_throw_errors
  if (error != null) throw error!;
  return value;
}

Future<void> _typePin(WidgetTester tester, String pin) async {
  for (final d in [...pin.split(''), 'OK']) {
    final key = find.byKey(ValueKey('pin-key-$d'));
    await tester.ensureVisible(key);
    await tester.tap(key);
    await tester.pump();
  }
}

Patient _patient(String id) => Patient(
  id: FhirString(id),
  name: [HumanName(family: FhirString('Akello'))],
);

void main() {
  // flutter_test answers every HTTP request 400 without sending it
  // (_binding_io.dart, HttpOverrides.global); this test talks to a real
  // main server in this process, so it takes the real client back.
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  late SessionRig rig;
  late MainServerRig main;

  /// Achieng on a phone joined to [main], one patient saved; she is not
  /// approved there, so what she saved waits.
  Future<ProviderContainer> setUpPhone(WidgetTester tester) async {
    // This screen's test, on the fake clock: live updates (their socket
    // and timers) are tested in session_sync_test.dart.
    rig = (await tester.runAsync(SessionRig.create))!..liveUpdates = false;
    main = (await tester.runAsync(MainServerRig.start))!;
    addTearDown(() => tester.runAsync(main.stop));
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
    final c = ProviderScope.containerOf(
      tester.element(find.byType(PatientListHubScreen)),
    );
    final ctl = c.read(sessionProvider.notifier);
    final code = (await tester.runAsync(main.invitation))!;
    await _wait(tester, ctl.joinMainServer(confirmPin: goodPin, code));
    await _wait(tester, ctl.syncIdle());
    final store = (c.read(sessionProvider) as SessionUnlocked).store;
    await _wait(tester, store.create(_patient('p1')));
    await _wait(tester, ctl.syncIdle());
    return c;
  }

  String me(ProviderContainer c) =>
      (c.read(sessionProvider) as SessionUnlocked).account.personId;

  testWidgets('changes waiting: Lock asks; "Lock now" locks, and they stay '
      'on the phone', (tester) async {
    final c = await setUpPhone(tester);
    final waiting = await _wait(
      tester,
      c.read(sessionProvider.notifier).changesToSendBeforeLock(),
    );
    expect(waiting, greaterThan(0));
    await tapAccountItem(tester, 'Lock');
    await _until(tester, find.text('$waiting changes not sent yet'));
    expect(find.text('Send, then lock'), findsOneWidget);
    await tester.tap(find.text('Lock now'));
    await tester.pump();
    await _until(tester, find.byType(SignInScreen));
    final above = await tester.runAsync(
      () => main.db.getResource(R4ResourceType.Patient, 'p1'),
    );
    expect(above, isNull);
  });

  testWidgets('"Send, then lock": they go to the main server, then it locks', (
    tester,
  ) async {
    final c = await setUpPhone(tester);
    final person = me(c);
    await tester.runAsync(() => main.approve(person));
    await tapAccountItem(tester, 'Lock');
    await _until(tester, find.text('Send, then lock'));
    await tester.tap(find.text('Send, then lock'));
    await tester.pump();
    await _until(tester, find.byType(SignInScreen));
    final savers = await tester.runAsync(() => main.savers('Patient/p1'));
    expect(savers, {'1': person});
  });

  testWidgets('sending: "Sending", the bar, only "Lock now", and Back does '
      'nothing; not approved there: "Not sent", why in words, and she is '
      'still signed in; approved, "Try again" sends and locks', (
    tester,
  ) async {
    final c = await setUpPhone(tester);
    final waiting = await _wait(
      tester,
      c.read(sessionProvider.notifier).changesToSendBeforeLock(),
    );
    await tapAccountItem(tester, 'Lock');
    await _until(tester, find.text('Send, then lock'));
    await tester.tap(find.text('Send, then lock'));
    await tester.pump();
    expect(find.text('Sending $waiting changes'), findsOneWidget);
    expect(
      find.text(
        lookupAppLocalizations(const Locale('en')).lockWhenTheyReach(waiting),
      ),
      findsOneWidget,
    );
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('Lock now'), findsOneWidget);
    expect(find.text('Send, then lock'), findsNothing);
    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    await navigator.maybePop();
    await tester.pump();
    expect(find.byType(LockDialog), findsOneWidget);

    await _until(tester, find.text('Not sent'));
    // Not approved there yet, told by fhirant's code; never its words.
    expect(
      find.textContaining(
        'The main server has not approved you yet. Ask someone who can add '
        'people.',
      ),
      findsOneWidget,
    );
    // fhirant's own words never reach the dialog (the hub behind it has
    // its own sync words).
    expect(
      find.descendant(
        of: find.byType(LockDialog),
        matching: find.textContaining('sync'),
      ),
      findsNothing,
    );
    expect(find.text('Try again'), findsOneWidget);
    expect(find.byType(PatientListHubScreen), findsOneWidget);

    final person = me(c);
    await tester.runAsync(() => main.approve(person));
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await _until(tester, find.byType(SignInScreen));
    final savers = await tester.runAsync(() => main.savers('Patient/p1'));
    expect(savers, {'1': person});
  });

  testWidgets('"Lock now" while sending locks at once', (tester) async {
    final c = await setUpPhone(tester);
    await tester.runAsync(() => main.approve(me(c)));
    await tapAccountItem(tester, 'Lock');
    await _until(tester, find.text('Send, then lock'));
    await tester.tap(find.text('Send, then lock'));
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.tap(find.text('Lock now'));
    await tester.pump();
    await _until(tester, find.byType(SignInScreen));
    expect(find.byType(LockDialog), findsNothing);
  });

  testWidgets('the main server not answering: offered all the same while '
      'the phone has a network; "Not sent" says it is not answering, not an '
      'old refusal', (tester) async {
    final c = await setUpPhone(tester);
    final ctl = c.read(sessionProvider.notifier);
    final store = (c.read(sessionProvider) as SessionUnlocked).store;
    // An old refusal: p1 and p2, saved while read-only there.
    await tester.runAsync(() => main.approve(me(c), role: 'readonly'));
    await _wait(tester, store.create(_patient('p2')));
    await _wait(tester, ctl.syncIdle());
    expect(
      [for (final r in ctl.syncStatus!.value.refused) r.key],
      contains('Patient/p1'),
    );
    await tester.runAsync(() => main.approve(me(c)));
    await _wait(tester, store.create(_patient('p3')));
    await _wait(tester, ctl.syncIdle());
    await tester.runAsync(main.stop);
    await _wait(tester, store.create(_patient('p4')));
    await _wait(tester, ctl.syncIdle());
    expect(ctl.syncStatus!.value.unreached, isTrue);
    await tapAccountItem(tester, 'Lock');
    await _until(tester, find.text('1 change not sent yet'));
    await tester.tap(find.text('Send, then lock'));
    await tester.pump();
    await _until(tester, find.text('Not sent'));
    expect(
      find.textContaining('The main server is not answering.'),
      findsOneWidget,
    );
    // The dialog's reason, not the old refusal (the hub behind it shows
    // the refused banner, as it should).
    expect(
      find.descendant(
        of: find.byType(LockDialog),
        matching: find.textContaining('refused'),
      ),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('refused-banner')), findsOneWidget);
    expect(find.byType(PatientListHubScreen), findsOneWidget);
  });

  testWidgets('refused by this send: "Not sent", the main server refused a '
      'change, and she is still signed in', (tester) async {
    final c = await setUpPhone(tester);
    await tester.runAsync(() => main.approve(me(c), role: 'readonly'));
    await tapAccountItem(tester, 'Lock');
    await _until(tester, find.text('Send, then lock'));
    await tester.tap(find.text('Send, then lock'));
    await tester.pump();
    await _until(tester, find.text('Not sent'));
    expect(
      find.textContaining('The main server refused a change.'),
      findsOneWidget,
    );
    expect(find.byType(PatientListHubScreen), findsOneWidget);
    final above = await tester.runAsync(
      () => main.db.getResource(R4ResourceType.Patient, 'p1'),
    );
    expect(above, isNull);
  });

  testWidgets('the network gone during the send: "Not sent", this phone has '
      'no network', (tester) async {
    final c = await setUpPhone(tester);
    await tester.runAsync(() => main.approve(me(c)));
    await tapAccountItem(tester, 'Lock');
    await _until(tester, find.text('Send, then lock'));
    await tester.runAsync(main.stop);
    rig.networkUp = false;
    await tester.tap(find.text('Send, then lock'));
    await tester.pump();
    await _until(tester, find.text('Not sent'));
    expect(
      find.textContaining('This phone has no network.'),
      findsOneWidget,
    );
  });

  testWidgets('what is waiting cannot be read: Lock still locks', (
    tester,
  ) async {
    final session = _CannotRead();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sessionProvider.overrideWith(() => session)],
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => lockAsking(context, ref),
              child: const Text('Lock'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Lock'));
    await tester.pump();
    await tester.pump();
    // Reported for the log, and locked.
    expect(tester.takeException(), isA<StateError>());
    expect(session.locked, isTrue);
    expect(find.byType(LockDialog), findsNothing);
  });

  testWidgets('nothing waiting: Lock locks at once, asking nothing', (
    tester,
  ) async {
    final c = await setUpPhone(tester);
    final ctl = c.read(sessionProvider.notifier);
    await tester.runAsync(() => main.approve(me(c)));
    final store = (c.read(sessionProvider) as SessionUnlocked).store;
    await _wait(tester, store.create(_patient('p2')));
    await _wait(tester, ctl.syncIdle());
    expect(await _wait(tester, ctl.changesToSendBeforeLock()), 0);
    await tapAccountItem(tester, 'Lock');
    await _until(tester, find.byType(SignInScreen));
    expect(find.text('Send, then lock'), findsNothing);
  });
}

/// A session whose waiting changes cannot be read, noting its lock.
class _CannotRead extends SessionController {
  bool locked = false;

  @override
  Future<int> changesToSendBeforeLock() =>
      Future.error(StateError('a record that cannot be read'));

  @override
  Future<void> lock({SessionMessage? message, SessionEnd? ended}) async =>
      locked = true;
}
