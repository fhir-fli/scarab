// Live updates on a phone (SYNC-PLAN F2), against a real fhirant main server
// on the laptop (tool/device_tests/live_main_server.dart). Run by
// tool/device_tests/run_live.sh, which reverses the main server's relay and
// control ports onto the phone and answers the phone's own screen-lock
// prompt.
//
// The person sets the phone up, joins the main server (the code comes from
// the main server, handed to a stand-in camera: a headless emulator has no
// camera frames), and is approved there. Then, with nobody touching the
// phone:
// 1. a patient written at the main server reaches the phone's store and
//    the patient list;
// 2. the network is cut, a second patient is written at the main server,
//    the network comes back, and that patient arrives too.
// Each step and its time go to live_steps.tsv in the app's files, as it
// ends, for run_live.sh to read.
import 'dart:io';

import 'package:fhir_r4/fhir_r4.dart' show Patient;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/sync/records_sync.dart' show SyncStatus;
import 'package:scarab/features/auth/screens/person_code_screens.dart'
    show codeScannerProvider;
import 'package:scarab/features/patient_list_hub/screens/patient_list_hub_screen.dart';
import 'package:scarab/features/settings/screens/settings_screen.dart';
import 'package:scarab/features/sync/sync_words.dart' show syncStatusProvider;
import 'package:scarab/main.dart' as app;
import 'package:scarab/shared/providers/patient_list_providers.dart'
    show allPatientsProvider;
import 'package:scarab/shared/providers/store_provider.dart';

import '../test/helpers/account_menu_helpers.dart';
import '../test/helpers/name_helpers.dart';
import '../test/helpers/recovery_helpers.dart';

/// Not one of the 2,035 refused PINs (assets/pin_blocklist.txt).
const _pin = '739215';
const _control = 'http://127.0.0.1:47132';

late File _steps;
final _start = DateTime.now();

void _step(String name, String result) {
  final s = DateTime.now().difference(_start).inMilliseconds / 1000;
  _steps.writeAsStringSync(
    '${s.toStringAsFixed(1)}\t$name\t$result\n',
    mode: FileMode.append,
    flush: true,
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('live updates reach the phone, and again after the network '
      'comes back', (tester) async {
    final dir = await getApplicationSupportDirectory();
    _steps = File('${dir.path}/live_steps.tsv')..writeAsStringSync('');
    final qr = (await http.get(Uri.parse('$_control/qr'))).body;
    _step('code', qr.contains('"code"') ? 'got' : 'none: $qr');

    var delivered = false;
    await app.runScarab(
      extra: [
        codeScannerProvider.overrideWithValue((onCode, {onRefused}) {
          if (!delivered) {
            delivered = true;
            WidgetsBinding.instance.addPostFrameCallback((_) => onCode(qr));
          }
          return const SizedBox.expand(key: ValueKey('stand-in-camera'));
        }),
      ],
    );

    await pumpUntil(tester, find.byKey(const ValueKey('person-name')));
    await enterName(tester, 'Live Tester');
    await _typePin(tester, _pin);
    await _typePin(tester, _pin);
    await recordRecoveryCode(tester);
    await pumpUntil(tester, find.byType(PatientListHubScreen));
    _step('setup', 'done');
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PatientListHubScreen)),
    );

    // Join, from Settings, as a person does.
    await tapAccountItem(tester, 'Settings');
    await pumpUntil(tester, find.byKey(const ValueKey('settings-main-server')));
    await _tap(tester, find.byKey(const ValueKey('settings-main-server')));
    await pumpUntil(tester, find.byKey(const ValueKey('join-continue')));
    await _tap(tester, find.byKey(const ValueKey('join-continue')));
    // "Verify it's you": the Scarab PIN; run_live.sh answers the phone's
    // own screen-lock prompt that follows.
    await pumpUntil(tester, find.byKey(const ValueKey('pin-key-OK')));
    await _typePin(tester, _pin);
    await pumpUntil(
      tester,
      find.byKey(const ValueKey('join-done')).hitTestable(),
    );
    _step('join', 'joined');
    await _tap(tester, find.byKey(const ValueKey('join-done')));
    // Back to the patient list once the join screen has gone (a back
    // button search finds both while it closes).
    await pumpUntil(tester, find.byType(SettingsScreen).hitTestable());
    Navigator.of(tester.element(find.byType(SettingsScreen))).pop();
    await tester.pump();
    await pumpUntil(tester, find.byType(PatientListHubScreen).hitTestable());

    final status = container.read(syncStatusProvider)!;
    final waited = await _waitFor(tester, status, (s) => s.live, 60);
    _step(
      'live after approval',
      waited == null
          ? 'not live in 60 s: ${_describe(status.value)}'
          : '${waited}s',
    );
    if (waited == null) {
      // What a person would do: Sync now. Recorded, so the report says it
      // was needed.
      await container.read(sessionProvider.notifier).syncNow();
      final again = await _waitFor(tester, status, (s) => s.live, 60);
      _step(
        'live after Sync now',
        again == null ? 'not live: ${_describe(status.value)}' : '${again}s',
      );
      expect(again, isNotNull, reason: 'live updates never opened');
    }

    // 1. Written at the main server, nobody touching the phone.
    await _post(tester, '/patient?id=live-alpha&family=Alphalive');
    _step('main server wrote', 'Patient/live-alpha');
    final inStore = await _waitStore(tester, container, 'live-alpha', 30);
    _step(
      'alpha in phone store',
      inStore == null ? 'not in 30 s' : '${inStore}s',
    );
    final shown = await _waitShown(tester, 'Alphalive', 10);
    if (shown == null) await _reread(tester, container, 'Alphalive');
    _step(
      'alpha on patient list',
      shown == null ? 'not shown in 10 s' : '${shown}s',
    );

    // 2. The network goes, a patient is written, the network comes back.
    await _post(tester, '/cut');
    _step('network', 'cut');
    final down = await _waitFor(tester, status, (s) => !s.live, 60);
    _step('live ended', down == null ? 'still live after 60 s' : '${down}s');
    await _post(tester, '/patient?id=live-bravo&family=Bravolive');
    _step('main server wrote', 'Patient/live-bravo');
    await _idle(tester, 5);
    final early = await _inStore(tester, container, 'live-bravo');
    _step('bravo while cut', early ? 'on phone (unexpected)' : 'not on phone');
    await _post(tester, '/restore');
    _step('network', 'back');
    final back = await _waitStore(tester, container, 'live-bravo', 150);
    _step('bravo in phone store', back == null ? 'not in 150 s' : '${back}s');
    final relive = await _waitFor(tester, status, (s) => s.live, 30);
    _step(
      'live again',
      relive == null
          ? 'not live: ${_describe(status.value)}'
          : '${relive}s after bravo',
    );
    final shownB = await _waitShown(tester, 'Bravolive', 10);
    if (shownB == null) await _reread(tester, container, 'Bravolive');
    _step(
      'bravo on patient list',
      shownB == null ? 'not shown in 10 s' : '${shownB}s',
    );

    expect(inStore, isNotNull, reason: 'alpha never reached the store');
    expect(back, isNotNull, reason: 'bravo never reached the store');
  }, timeout: const Timeout(Duration(minutes: 15)));
}

String _describe(SyncStatus s) =>
    'mainServer=${s.mainServer} running=${s.running} problem=${s.problem} '
    'awaitingApproval=${s.awaitingApproval} unreached=${s.unreached} '
    'lastReached=${s.lastReached}';

Future<void> _post(WidgetTester tester, String path) async {
  final r = await tester.runAsync(() => http.post(Uri.parse('$_control$path')));
  if (r!.statusCode >= 300) fail('$path: ${r.statusCode} ${r.body}');
}

/// Lets real time pass for [seconds], pumping frames.
Future<void> _idle(WidgetTester tester, int seconds) async {
  for (var i = 0; i < seconds * 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
  }
}

/// Seconds until [test] holds for [status], or null after [limit] seconds.
Future<double?> _waitFor(
  WidgetTester tester,
  ValueListenable<SyncStatus> status,
  bool Function(SyncStatus) test,
  int limit,
) async {
  final t = Stopwatch()..start();
  while (t.elapsed.inSeconds < limit) {
    if (test(status.value)) return t.elapsedMilliseconds / 1000;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
  }
  return null;
}

Future<bool> _inStore(
  WidgetTester tester,
  ProviderContainer container,
  String id,
) async {
  final found = await tester.runAsync(
    () => container.read(fhirStoreProvider).search(resourceType: 'Patient'),
  );
  return found!.whereType<Patient>().any((p) => p.id?.valueString == id);
}

Future<double?> _waitStore(
  WidgetTester tester,
  ProviderContainer container,
  String id,
  int limit,
) async {
  final t = Stopwatch()..start();
  while (t.elapsed.inSeconds < limit) {
    if (await _inStore(tester, container, id)) {
      return t.elapsedMilliseconds / 1000;
    }
    await _idle(tester, 1);
  }
  return null;
}

/// Seconds until [family] shows on screen, with no tap, or null.
Future<double?> _waitShown(
  WidgetTester tester,
  String family,
  int limit,
) async {
  final t = Stopwatch()..start();
  while (t.elapsed.inSeconds < limit) {
    if (find.textContaining(family).evaluate().isNotEmpty) {
      return t.elapsedMilliseconds / 1000;
    }
    await _idle(tester, 1);
  }
  return null;
}

/// The control for a patient the list did not show: the list read again
/// from the store, as opening the screen anew would. Shown then, the record
/// was there and the list had not been told.
Future<void> _reread(
  WidgetTester tester,
  ProviderContainer container,
  String family,
) async {
  container.invalidate(allPatientsProvider);
  final t = await _waitShown(tester, family, 5);
  _step(
    '$family after the list is read again',
    t == null ? 'still not shown' : 'shown in ${t}s',
  );
}

Future<void> _typePin(WidgetTester tester, String pin) async {
  for (final d in [...pin.split(''), 'OK']) {
    final key = find.byKey(ValueKey('pin-key-$d'));
    await pumpUntil(tester, key);
    await tester.tap(key);
    await tester.pump();
  }
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pump();
  await tester.tap(f);
  await tester.pump();
}
