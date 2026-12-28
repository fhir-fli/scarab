package dev.fhirfli.scarab

import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * A FragmentActivity, because the screen-lock prompt (BiometricPrompt)
 * needs one.
 */
class MainActivity : FlutterFragmentActivity() {
    private var clipboard: ScarabClipboard? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // No screenshots or screen recording of records, and a blank card in
        // the recent-apps view (WindowManager.LayoutParams.FLAG_SECURE).
        window.setFlags(
            WindowManager.LayoutParams.FLAG_SECURE,
            WindowManager.LayoutParams.FLAG_SECURE,
        )
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, KeyVault.CHANNEL)
        channel.setMethodCallHandler(KeyVault(this, channel))
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, HardwareKeys.CHANNEL)
            .setMethodCallHandler(HardwareKeys(this))
        val clip = ScarabClipboard(this)
        clipboard = clip
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, ScarabClipboard.CHANNEL)
            .setMethodCallHandler(clip)
    }

    override fun onResume() {
        super.onResume()
        clipboard?.back()
    }

    override fun onStop() {
        super.onStop()
        clipboard?.stopped()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) clipboard?.back()
    }
}
