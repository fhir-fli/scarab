// F00 of the Tremulator feature list (tremulator docs/features.json): a test
// that drives Scarab on phones. tool/device_tests/run_pair.sh builds this once,
// installs it fresh on two phones, tells each phone its role and runs it on
// both at the same time. The laptop side (notifications, the server's rows,
// the gallery) is in run_pair.sh.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:scarab/main.dart' as app;

import '../test/helpers/name_helpers.dart';
import '../test/helpers/recovery_helpers.dart';

/// Not one of the 2,035 refused PINs (assets/pin_blocklist.txt).
const _pin = '739215';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('F00: a clinician signs in and reads their conversation list', (
    tester,
  ) async {
    final role = await _role();
    await app.main();

    // A fresh install opens on setting up the device: make the first
    // account.
    await pumpUntil(tester, find.byKey(const ValueKey('person-name')));
    await enterName(tester, 'Clinician $role');
    await _typePin(tester, _pin);
    await _typePin(tester, _pin);
    await recordRecoveryCode(tester);
    await pumpUntil(tester, find.byKey(const ValueKey('account-menu')));

    // Messaging, from Scarab's own screens: no second sign-in.
    await pumpUntil(tester, find.byKey(const ValueKey('open-messaging')));
    await tester.tap(find.byKey(const ValueKey('open-messaging')));
    await tester.pump();
    await pumpUntil(tester, find.byKey(const ValueKey('conversation-list')));
    expect(find.byKey(const ValueKey('conversation-row')), findsNothing);
  });
}

/// The role run_pair.sh wrote into the app's own files before the run: A or
/// B. A phone run with no role is a harness fault, not a pass.
Future<String> _role() async {
  final dir = await getApplicationSupportDirectory();
  final f = File('${dir.path}/device_test_role');
  final role = f.existsSync() ? f.readAsStringSync().trim() : '';
  if (role != 'A' && role != 'B') {
    fail('No device test role in ${f.path}: run it with run_pair.sh');
  }
  return role;
}

Future<void> _typePin(WidgetTester tester, String pin) async {
  for (final d in [...pin.split(''), 'OK']) {
    final key = find.byKey(ValueKey('pin-key-$d'));
    await pumpUntil(tester, key);
    await tester.tap(key);
    await tester.pump();
  }
}
