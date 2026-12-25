// What the device tests run by tool/device_tests/run_live.sh share: the
// steps file, the laptop main server's control port, setting the phone up
// and joining that main server as a person does, and waits measured in
// real time.
import 'dart:io';

import 'package:fhir_r4/fhir_r4.dart' show Patient;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/sync/records_sync.dart' show SyncStatus;
import 'package:scarab/features/auth/screens/person_code_screens.dart'
    show codeScannerProvider;
import 'package:scarab/features/patient_list_hub/screens/patient_list_hub_screen.dart';
import 'package:scarab/features/settings/screens/settings_screen.dart';
import 'package:scarab/features/sync/sync_words.dart' show syncStatusProvider;
import 'package:scarab/l10n/app_localizations.dart';
import 'package:scarab/main.dart' as app;
import 'package:scarab/shared/providers/store_provider.dart';

import '../test/helpers/account_menu_helpers.dart';
import '../test/helpers/recovery_helpers.dart' show pumpUntil;

/// Not one of the 2,035 refused PINs (assets/pin_blocklist.txt).
const devicePin = '739215';

/// The laptop main server's control port (live_main_server.dart):
/// through `adb reverse` unless CONTROL names it on the Wi-Fi
/// (run_approval_hold.sh).
const control = String.fromEnvironment(
  'CONTROL',
  defaultValue: 'http://127.0.0.1:47132',
);

late File _steps;
final _start = DateTime.now();

/// Starts the steps file [name] in the app's files, for run_live.sh to
/// read.
Future<void> startSteps(String name) async {
  final dir = await getApplicationSupportDirectory();
  _steps = File('${dir.path}/$name')..writeAsStringSync('');
}

/// Writes one step and its result, with the seconds since the test
/// started, as it ends.
void step(String name, String result) {
  final s = DateTime.now().difference(_start).inMilliseconds / 1000;
  // Also to the log: a profile build cannot be read with run-as, so
  // run_live.sh takes the steps from the log there.
  // ignore: avoid_print
  print('STEP\t${s.toStringAsFixed(1)}\t$name\t$result');
  _steps.writeAsStringSync(
    '${s.toStringAsFixed(1)}\t$name\t$result\n',
    mode: FileMode.append,
    flush: true,
  );
}

/// The phone set up with its first person, joined to the laptop main
/// server from Settings, approved there, and with live updates open.
/// Returns the app's container and its sync status. With [waitLive] false,
/// returns as soon as the join is done, approved or not. [extra] overrides
/// go to the app as well.
Future<(ProviderContainer, ValueListenable<SyncStatus>)> joinedPhone(
  WidgetTester tester, {
  bool waitLive = true,
  List<Override> extra = const [],
}) async {
  final qr = (await http.get(Uri.parse('$control/qr'))).body;
  step('code', qr.contains('"code"') ? 'got' : 'none: $qr');

  // The camera, stood in for: a headless emulator gets no camera frames.
  var delivered = false;
  await app.runScarab(
    extra: [
      ...extra,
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
  // As enterName and chooseWork do, waiting for each step to show: a
  // profile build gets to a tap before the next page has built.
  await typeInto(
    tester,
    find.byKey(const ValueKey('person-name')),
    'Live Tester',
  );
  await tester.pump();
  step(
    'name typed',
    tester
        .widget<TextField>(find.byKey(const ValueKey('person-name')))
        .controller!
        .text,
  );
  await tapOn(tester, find.byKey(const ValueKey('person-name-next')));
  await pumpUntil(tester, find.byKey(const ValueKey('work-role-clinician')));
  await tapOn(tester, find.byKey(const ValueKey('work-role-clinician')));
  await tapOn(tester, find.byKey(const ValueKey('work-occupation')));
  final l10n = AppLocalizations.of(
    tester.element(find.byKey(const ValueKey('work-occupation'))),
  );
  await pumpUntil(tester, find.text(l10n.occ2211));
  await tester.tap(find.text(l10n.occ2211).last);
  await tester.pump();
  await pumpUntil(tester, find.byKey(const ValueKey('work-next')));
  await tapOn(tester, find.byKey(const ValueKey('work-next')));
  await typePin(tester, devicePin);
  await typePin(tester, devicePin);
  // The recovery code: read it, type its last four characters back.
  final shown = find.byKey(const ValueKey('recovery-code'));
  await pumpUntil(tester, shown);
  final code = tester.widget<SelectableText>(shown).data!;
  await typeInto(
    tester,
    find.byKey(const ValueKey('recovery-code-check')),
    code.substring(code.length - 4),
  );
  await pumpUntil(tester, find.byKey(const ValueKey('recovery-code-recorded')));
  await tapOn(tester, find.byKey(const ValueKey('recovery-code-recorded')));
  await pumpUntil(tester, find.byType(PatientListHubScreen));
  step('setup', 'done');
  final container = ProviderScope.containerOf(
    tester.element(find.byType(PatientListHubScreen)),
  );

  // Join, from Settings, as a person does.
  await tapAccountItem(tester, 'Settings');
  await pumpUntil(tester, find.byKey(const ValueKey('settings-main-server')));
  await tapOn(tester, find.byKey(const ValueKey('settings-main-server')));
  await pumpUntil(tester, find.byKey(const ValueKey('join-continue')));
  await tapOn(tester, find.byKey(const ValueKey('join-continue')));
  // "Verify it's you": the Scarab PIN; run_live.sh answers the phone's own
  // screen-lock prompt that follows.
  await pumpUntil(tester, find.byKey(const ValueKey('pin-key-OK')));
  await typePin(tester, devicePin);
  step('join', 'PIN typed; the phone asks for its screen lock');
  // A person types the phone's screen lock on a real phone: up to ten
  // minutes (run_live.sh types it on an emulator within seconds).
  final joined = await waitShown(
    tester,
    find.byKey(const ValueKey('join-done')).hitTestable(),
    600,
  );
  if (joined == null) fail('the join did not finish in 10 minutes');
  step('join', 'joined');
  await tapOn(tester, find.byKey(const ValueKey('join-done')));
  // Back to the patient list once the join screen has gone (a back button
  // search finds both while it closes).
  await pumpUntil(tester, find.byType(SettingsScreen).hitTestable());
  Navigator.of(tester.element(find.byType(SettingsScreen))).pop();
  await tester.pump();
  await pumpUntil(tester, find.byType(PatientListHubScreen).hitTestable());

  final status = container.read(syncStatusProvider)!;
  if (!waitLive) return (container, status);
  final waited = await waitFor(tester, status, (s) => s.live, 60);
  step(
    'live after approval',
    waited == null
        ? 'not live in 60 s: ${describe(status.value)}'
        : '${waited}s',
  );
  if (waited == null) {
    // What a person would do: Sync now. Recorded, so the report says it
    // was needed.
    await container.read(sessionProvider.notifier).syncNow();
    final again = await waitFor(tester, status, (s) => s.live, 60);
    step(
      'live after Sync now',
      again == null ? 'not live: ${describe(status.value)}' : '${again}s',
    );
    expect(again, isNotNull, reason: 'live updates never opened');
  }
  return (container, status);
}

String describe(SyncStatus s) =>
    'mainServer=${s.mainServer} running=${s.running} problem=${s.problem} '
    'awaitingApproval=${s.awaitingApproval} unreached=${s.unreached} '
    'lastReached=${s.lastReached}';

/// Asks the laptop main server's control port for [path].
Future<String> post(WidgetTester tester, String path, {String? body}) async {
  final r = await tester.runAsync(
    () => http.post(Uri.parse('$control$path'), body: body),
  );
  if (r!.statusCode >= 300) fail('$path: ${r.statusCode} ${r.body}');
  return r.body;
}

/// Lets real time pass for [seconds], pumping frames.
Future<void> idle(WidgetTester tester, num seconds) async {
  for (var i = 0; i < seconds * 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
  }
}

/// Seconds until [test] holds for [status], or null after [limit] seconds.
Future<double?> waitFor(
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

/// How many patients the phone's store holds.
Future<int> patientsInStore(
  WidgetTester tester,
  ProviderContainer container,
) async {
  final found = await tester.runAsync(
    () => container.read(fhirStoreProvider).search(resourceType: 'Patient'),
  );
  return found!.length;
}

Future<bool> inStore(
  WidgetTester tester,
  ProviderContainer container,
  String id,
) async {
  final found = await tester.runAsync(
    () => container.read(fhirStoreProvider).search(resourceType: 'Patient'),
  );
  return found!.whereType<Patient>().any((p) => p.id?.valueString == id);
}

Future<double?> waitStore(
  WidgetTester tester,
  ProviderContainer container,
  String id,
  int limit,
) async {
  final t = Stopwatch()..start();
  while (t.elapsed.inSeconds < limit) {
    if (await inStore(tester, container, id)) {
      return t.elapsedMilliseconds / 1000;
    }
    await idle(tester, 1);
  }
  return null;
}

/// Seconds until [finder] shows, with no tap, or null after [limit]
/// seconds. Checked at every frame, so the time is to the frame.
Future<double?> waitShown(WidgetTester tester, Finder finder, int limit) async {
  final t = Stopwatch()..start();
  while (t.elapsed.inSeconds < limit) {
    if (finder.evaluate().isNotEmpty) return t.elapsedMilliseconds / 1000;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 8)),
    );
    await tester.pump();
  }
  return null;
}

Future<void> typePin(WidgetTester tester, String pin) async {
  for (final d in [...pin.split(''), 'OK']) {
    final key = find.byKey(ValueKey('pin-key-$d'));
    await pumpUntil(tester, key);
    await tester.tap(key);
    await tester.pump();
  }
}

Future<void> tapOn(WidgetTester tester, Finder f) async {
  // A profile build reaches a tap before the page has finished building
  // (measured 2026-12-23), so wait for the target to be there, hit-
  // testable, and, for a button, enabled.
  bool ready() {
    final hits = f.hitTestable().evaluate();
    if (hits.isEmpty) return false;
    final w = hits.first.widget;
    return w is! ButtonStyleButton || w.onPressed != null;
  }

  for (var i = 0; i < 1500 && !ready(); i++) {
    if (f.evaluate().isNotEmpty) {
      await tester.ensureVisible(f);
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
  if (!ready()) fail('Never ready to tap: $f');
  await tester.tap(f);
  await tester.pump();
}

/// Types [text] into the field [finder] finds, as the phone's keyboard
/// delivers it (EditableTextState.userUpdateTextEditingValue). Not
/// WidgetTester.enterText: the integration binding does not register the
/// test's text input (registerTestTextInput is false), and in a profile
/// build enterText left the field empty (measured 2026-12-23).
Future<void> typeInto(WidgetTester tester, Finder finder, String text) async {
  final editable = find.descendant(
    of: finder,
    matching: find.byType(EditableText),
    matchRoot: true,
  );
  await tapOn(tester, editable);
  tester
      .state<EditableTextState>(editable)
      .userUpdateTextEditingValue(
        TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        ),
        SelectionChangedCause.keyboard,
      );
  await tester.pump();
}
