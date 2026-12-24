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
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'device_steps.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('live updates reach the phone, and again after the network '
      'comes back', (tester) async {
    await startSteps('live_steps.tsv');
    final (container, status) = await joinedPhone(tester);

    // 1. Written at the main server, nobody touching the phone.
    await post(tester, '/patient?id=live-alpha&family=Alphalive');
    step('main server wrote', 'Patient/live-alpha');
    final stored = await waitStore(tester, container, 'live-alpha', 30);
    step('alpha in phone store', stored == null ? 'not in 30 s' : '${stored}s');
    final shown = await waitShown(tester, find.textContaining('Alphalive'), 10);
    step(
      'alpha on patient list',
      shown == null ? 'not shown in 10 s' : '${shown}s',
    );

    // 2. The network goes, a patient is written, the network comes back.
    await post(tester, '/cut');
    step('network', 'cut');
    final down = await waitFor(tester, status, (s) => !s.live, 60);
    step('live ended', down == null ? 'still live after 60 s' : '${down}s');
    await post(tester, '/patient?id=live-bravo&family=Bravolive');
    step('main server wrote', 'Patient/live-bravo');
    await idle(tester, 5);
    final early = await inStore(tester, container, 'live-bravo');
    step('bravo while cut', early ? 'on phone (unexpected)' : 'not on phone');
    await post(tester, '/restore');
    step('network', 'back');
    final back = await waitStore(tester, container, 'live-bravo', 150);
    step('bravo in phone store', back == null ? 'not in 150 s' : '${back}s');
    final relive = await waitFor(tester, status, (s) => s.live, 30);
    step(
      'live again',
      relive == null
          ? 'not live: ${describe(status.value)}'
          : '${relive}s after bravo',
    );
    final shownB = await waitShown(
      tester,
      find.textContaining('Bravolive'),
      10,
    );
    step(
      'bravo on patient list',
      shownB == null ? 'not shown in 10 s' : '${shownB}s',
    );

    expect(stored, isNotNull, reason: 'alpha never reached the store');
    expect(shown, isNotNull, reason: 'alpha never showed on the list');
    expect(early, isFalse, reason: 'bravo arrived with the network cut');
    expect(back, isNotNull, reason: 'bravo never reached the store');
    expect(shownB, isNotNull, reason: 'bravo never showed on the list');
  }, timeout: const Timeout(Duration(minutes: 15)));
}
