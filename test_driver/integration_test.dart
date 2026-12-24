// The host side of `flutter drive` for integration_test/: runs a test on
// the phone and writes what it reports (frame timings from
// watchPerformance) to build/integration_response_data.json. As the
// integration_test package's README gives it (Flutter 3.47.0). Used by
// tool/device_tests/run_live.sh with PROFILE=1, so frame timings come from
// a profile build, as Flutter's performance guide asks.
import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver();
