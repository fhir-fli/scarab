// The host side of `flutter drive` for a device test that runs longer than
// integrationDriver's 20-minute default (integration_test_driver.dart):
// integration_test/approval_hold_test.dart holds three phases of minutes
// each. Used by tool/device_tests/run_approval_hold.sh.
import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(timeout: const Duration(hours: 2));
