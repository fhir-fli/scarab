// What holding the approval watch open costs a real phone (fhirant asked,
// 2026-12-24), against a real fhirant main server on the laptop reached
// over Wi-Fi (tool/device_tests/live_main_server.dart with PHONE_HOST and
// HOLD_APPROVAL). Run by tool/device_tests/run_approval_hold.sh, which
// reads Android's battery and network counts at each mark.
//
// The person sets the phone up and joins; the main server does not approve
// them yet. Then, with nobody touching the phone and the screen on (Scarab
// locks when it leaves the screen, which ends every socket):
// 1. waiting: the approval watch is the only socket, HOLD minutes;
// 2. the main server approves; the time until the phone is signed in and
//    live is the nudge, on a real phone;
// 3. live: live updates are the only socket, HOLD minutes;
// 4. none: locked and signed in again with live updates off, so no socket
//    is held, HOLD minutes: the baseline.
// Each phase starts and ends with POST /mark, for the battery reading.
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/features/patient_list_hub/screens/patient_list_hub_screen.dart';

import '../test/helpers/recovery_helpers.dart' show pumpUntil;
import 'device_steps.dart';

/// Minutes in each phase: under the 15-minute lock when untouched
/// (SessionController.idleLimit).
const _hold = int.fromEnvironment('HOLD', defaultValue: 12);

var _live = true;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'the approval watch held open on a real phone',
    timeout: const Timeout(Duration(hours: 2)),
    (tester) async {
      await startSteps('hold_steps.tsv');
      final (container, status) = await joinedPhone(
        tester,
        waitLive: false,
        extra: [liveUpdatesProvider.overrideWith((ref) => _live)],
      );
      final waiting = await waitFor(
        tester,
        status,
        (s) => s.awaitingApproval,
        60,
      );
      step(
        'waiting',
        waiting == null
            ? 'not waiting: ${describe(status.value)}'
            : '${waiting}s',
      );
      expect(waiting, isNotNull);

      // A tap where nothing is, so the 15-minute lock starts again.
      Future<void> touch() async {
        await tester.tapAt(const Offset(1, 300));
        await tester.pump();
      }

      // Real time with no frames asked for, as an untouched app.
      Future<void> hold(String phase) async {
        await post(tester, '/mark?phase=$phase-start');
        step(phase, 'start');
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(minutes: _hold)),
        );
        await tester.pump();
        await post(tester, '/mark?phase=$phase-end');
        step(phase, 'end: ${describe(status.value)}');
        if (phase != 'waiting') {
          expect(status.value.awaitingApproval, isFalse, reason: phase);
        }
      }

      await touch();
      await hold('waiting');

      await touch();
      await post(tester, '/approve');
      step('approved', 'at the main server');
      final nudged = await waitFor(
        tester,
        status,
        (s) => !s.awaitingApproval && s.live,
        60,
      );
      step(
        'signed in and live after approval',
        nudged == null
            ? 'not in 60 s: ${describe(status.value)}'
            : '${nudged}s',
      );
      // Without this the 2026-12-24 21:26 run passed on a build with no
      // nudge at all (cut before #83): the phone never heard, still waiting.
      expect(nudged, isNotNull, reason: 'the phone did not hear its approval');

      await touch();
      await hold('live');

      // Live updates off: locked, and signed in again.
      _live = false;
      container.invalidate(liveUpdatesProvider);
      await tester.runAsync(
        () => container.read(sessionProvider.notifier).lock(),
      );
      await tester.pump();
      await typePin(tester, devicePin);
      await pumpUntil(tester, find.byType(PatientListHubScreen).hitTestable());
      await waitFor(tester, status, (s) => !s.running, 60);
      step('signed in again', 'live=${status.value.live}');
      expect(status.value.awaitingApproval, isFalse);
      expect(status.value.live, isFalse);
      await touch();
      await hold('none');
    },
  );
}
