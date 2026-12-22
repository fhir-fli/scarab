// Joining the main server from Settings (SCREEN-JOIN.md section 4; the
// the-tinkering join-v2, Grey 2026-12-14 "I think join-v2 is ok"), against
// a real fhirant main server running in this process over https: each
// answer's message, word for word, and the log of each try.
import 'dart:async';
import 'dart:io';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/app.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/security/sign_in_audit.dart';
import 'package:scarab/features/patient_list_hub/screens/patient_list_hub_screen.dart';
import 'package:scarab/features/settings/screens/join_main_server_screen.dart';
import 'package:scarab/features/settings/screens/settings_screen.dart';

import '../../../helpers/helpers.dart';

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

/// Runs [work] in the test's own zone and lets real time and the test's
/// clock both move until it ends. Once joined, the phone's sync runs on
/// the test's clock and can hold the store; [WidgetTester.runAsync] alone
/// moves only real time, so a read inside it can wait on that sync forever
/// (seen on Flutter 3.50.4, where it hung every run).
Future<T> _whileRunning<T>(
  WidgetTester tester,
  Future<T> Function() work,
) async {
  late T value;
  Object? error;
  StackTrace? stack;
  var done = false;
  unawaited(
    work().then(
      (v) {
        value = v;
        done = true;
      },
      onError: (Object e, StackTrace s) {
        error = e;
        stack = s;
        done = true;
      },
    ),
  );
  for (var i = 0; i < 1500 && !done; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  if (!done) fail('Never finished');
  if (error != null) Error.throwWithStackTrace(error!, stack!);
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

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.pump(const Duration(seconds: 1));
  await tester.ensureVisible(f);
  await tester.pump();
  await tester.tap(f);
  await tester.pump();
}

final Finder _scanner = find.byKey(const ValueKey('fake-scanner'));
final Finder _problem = find.byKey(const ValueKey('join-problem'));

/// Points the stand-in camera at [text], answers "Verify it's you", and
/// lets the join run to its answer.
Future<void> _scan(WidgetTester tester, SessionRig rig, String text) async {
  rig.codeToScan = text;
  await _tap(tester, _scanner);
  await verifyWith(tester, goodPin);
  await _until(tester, find.textContaining('Joining'), gone: true);
}

/// Each join request's deadline, as the app's (joinDeadlineProvider).
const _deadline = Duration(seconds: 30);
void main() {
  // flutter_test answers every HTTP request 400 without sending it
  // (_binding_io.dart, HttpOverrides.global); this test talks to a real
  // main server in this process, so it takes the real client back.
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  late SessionRig rig;
  late MainServerRig main;

  Future<ProviderContainer> setUpPhone(WidgetTester tester) async {
    rig = (await tester.runAsync(SessionRig.create))!;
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
    return ProviderScope.containerOf(
      tester.element(find.byType(PatientListHubScreen)),
    );
  }

  Future<void> openJoin(WidgetTester tester) async {
    await tapAccountItem(tester, 'Settings');
    await _until(tester, find.text('Not joined'));
    await _tap(tester, find.byKey(const ValueKey('settings-main-server')));
    await _until(tester, find.byType(JoinMainServerScreen));
  }

  testWidgets('the reason first, then the camera; other codes ignored; '
      'each refusal in its words with the camera still on; then joined, and '
      'every try logged', (tester) async {
    final container = await setUpPhone(tester);
    await openJoin(tester);

    // The reason, before the phone asks for the camera.
    expect(
      find.text(
        'On the main server: Administration, Apps, Add a phone. Then scan '
        'the code it shows.',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        "Scarab needs the camera to read the main server's code. Android "
        'asks you next.',
      ),
      findsOneWidget,
    );
    expect(_scanner, findsNothing);
    await _tap(tester, find.byKey(const ValueKey('join-continue')));
    await _until(tester, _scanner);
    expect(find.text('The camera reads the code by itself.'), findsOneWidget);

    // Another QR code: nothing happens.
    rig.codeToScan = 'https://example.org/not-a-main-server';
    await _tap(tester, _scanner);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('Joining'), findsNothing);
    expect(_problem, findsNothing);

    // A certificate other than the code's.
    final other = List.filled(32, 'ab').join(':');
    await _scan(
      tester,
      rig,
      (await tester.runAsync(() => main.invitation(pin: other)))!.toQr(),
    );
    expect(
      tester.widget<Text>(_problem).data,
      'The main server answered with a different certificate. Do not join; '
      'tell its administrator.',
    );
    expect(_scanner, findsOneWidget);

    // A code the main server never made.
    final made = (await tester.runAsync(main.invitation))!;
    await _scan(
      tester,
      rig,
      '{"url":"${made.mainServer}","sha256":"${made.certificate}",'
      '"code":"not-a-code-it-made"}',
    );
    expect(
      tester.widget<Text>(_problem).data,
      'That code has been used or has run out. Ask for a new one on the '
      'main server.',
    );

    // The right code.
    await _scan(tester, rig, made.toQr());
    expect(find.text('Joined ${main.base}.'), findsOneWidget);
    expect(_problem, findsNothing);
    await _tap(tester, find.byKey(const ValueKey('join-done')));
    await _until(tester, find.byType(JoinMainServerScreen), gone: true);
    expect(find.byType(SettingsScreen), findsOneWidget);
    await _until(tester, find.text(main.base));
    // Joined: the entry shows where; moving to another main server comes
    // with a store for each (SCREEN-JOIN section 5), not yet.
    final entry = tester.widget<ListTile>(
      find.byKey(const ValueKey('settings-main-server')),
    );
    expect(entry.onTap, isNull);

    // Each try logged, as Security Alert, Network Configuration: two
    // refused, one joined.
    final store =
        (container.read(sessionProvider) as SessionUnlocked).deviceStore;
    final events = (await _whileRunning(
      tester,
      () => store.search(resourceType: 'AuditEvent'),
    )).cast<AuditEvent>().where(SignInAudit.isJoin).toList();
    expect(
      events.map((e) => e.outcome?.valueString).toList()..sort(),
      ['0', '4', '4'],
    );
    for (final e in events) {
      expect(e.entity!.single.name!.valueString, main.base);
      expect(e.agent.single.name!.valueString, 'Achieng');
    }

    // Joined, the phone's records sync started; it ends with the session.
    // Its requests are real and its timers the test's, so both are let run
    // until the lock has closed the store.
    var locked = false;
    unawaited(
      container
          .read(sessionProvider.notifier)
          .lock()
          .then((_) => locked = true),
    );
    for (var i = 0; i < 1500 && !locked; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(locked, isTrue);
  });

  testWidgets('the same phone again: already registered', (tester) async {
    final container = await setUpPhone(tester);
    final store =
        (container.read(sessionProvider) as SessionUnlocked).deviceStore;
    // Registered at the main server, and the store then forgot where (as a
    // phone whose join answer was lost on the way).
    await tester.runAsync(() async {
      await store.joinMainServer(await main.invitation(), deadline: _deadline);
      await store.forgetMainServerForTest();
    });
    await openJoin(tester);
    await _tap(tester, find.byKey(const ValueKey('join-continue')));
    await _until(tester, _scanner);
    await _scan(tester, rig, (await tester.runAsync(main.invitation))!.toQr());
    expect(
      tester.widget<Text>(_problem).data,
      'This phone is already registered there. Remove it on the main '
      "server's Apps tab, then scan a new code.",
    );
  });

  testWidgets('a main server that cannot be reached', (tester) async {
    await setUpPhone(tester);
    await openJoin(tester);
    await _tap(tester, find.byKey(const ValueKey('join-continue')));
    await _until(tester, _scanner);
    final code = (await tester.runAsync(main.invitation))!;
    await tester.runAsync(main.stop);
    await _scan(tester, rig, code.toQr());
    expect(
      tester.widget<Text>(_problem).data,
      'Could not reach ${main.base}. Check both phones are on the same '
      'network.',
    );
  });

  // Found by the review of #27: a dropped connection left "Joining..." up
  // with no way out; plain http at the address was told as a certificate.
  testWidgets('a main server that goes wrong: each told, never stuck on '
      'Joining', (tester) async {
    await setUpPhone(tester);
    await openJoin(tester);
    await _tap(tester, find.byKey(const ValueKey('join-continue')));
    await _until(tester, _scanner);
    for (final (breakage, message) in [
      (
        Breakage.drop,
        (String a) =>
            'Could not reach $a. Check both phones are on the same network.',
      ),
      (
        Breakage.plainHttp,
        (String a) =>
            'Could not reach $a. Check both phones are on the same network.',
      ),
      (
        Breakage.oddAnswer,
        (String a) =>
            'The main server refused this phone (503). Tell its '
            'administrator.',
      ),
      (
        Breakage.status,
        (String a) =>
            'The main server refused this phone (503). Tell its '
            'administrator.',
      ),
    ]) {
      final broken = (await tester.runAsync(
        () => BrokenMainServer.start(breakage),
      ))!;
      await _scan(tester, rig, broken.invitation().toQr());
      expect(
        tester.widget<Text>(_problem).data,
        message(broken.base),
        reason: '$breakage',
      );
      expect(_scanner, findsOneWidget, reason: '$breakage');
      await tester.runAsync(broken.stop);
    }
  });

  testWidgets('the camera refused: said, no settings link, Ask again once', (
    tester,
  ) async {
    await setUpPhone(tester);
    await openJoin(tester);
    rig.cameraRefused = true;
    await _tap(tester, find.byKey(const ValueKey('join-continue')));
    await _until(tester, _scanner);
    await _tap(tester, _scanner);
    await _until(
      tester,
      find.text(
        "Scarab needs the camera to read the main server's code. Without it "
        'this phone cannot join.',
      ),
    );
    expect(find.textContaining('ettings'), findsNothing);
    await _tap(tester, find.byKey(const ValueKey('join-ask-again')));
    await _until(tester, _scanner);
    await _tap(tester, _scanner);
    await _until(
      tester,
      find.byKey(const ValueKey('join-ask-again')),
      gone: true,
    );
    // Refused twice: Android no longer asks, so neither does Scarab.
    expect(find.text('Back'), findsOneWidget);
    await _tap(tester, find.text('Back'));
    await _until(tester, find.byType(SettingsScreen));
  });
}
