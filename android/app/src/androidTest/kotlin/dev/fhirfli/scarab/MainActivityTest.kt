package dev.fhirfli.scarab

import androidx.test.rule.ActivityTestRule
import dev.flutter.plugins.integration_test.FlutterTestRunner
import org.junit.Rule
import org.junit.runner.RunWith

/**
 * Runs the Dart tests in integration_test/ on a phone, copied from the
 * Kotlin example read in the Flutter SDK's packages/integration_test/README.md
 * (Flutter 3.47.0). Built once by
 * tool/device_tests/run_pair.sh and run on each phone with `am instrument`.
 */
@RunWith(FlutterTestRunner::class)
class MainActivityTest {
    @Rule
    @JvmField
    val rule: ActivityTestRule<MainActivity> =
        ActivityTestRule(MainActivity::class.java, true, false)
}
