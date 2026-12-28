package dev.fhirfli.scarab

import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * A FragmentActivity, because the screen-lock prompt (BiometricPrompt)
 * needs one.
 */
class MainActivity : FlutterFragmentActivity() {
    private var clipboard: ScarabClipboard? = null
    private var clipboardChannel: MethodChannel? = null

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
        clipboardChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, ScarabClipboard.CHANNEL)
                .also { it.setMethodCallHandler(clip) }
    }

    /**
     * Flutter's fragment, as Flutter would make it, but showing Scarab's
     * view ([ScarabFlutterFragment]).
     */
    override fun createFlutterFragment(): FlutterFragment =
        ScarabFlutterFragment().apply { arguments = super.createFlutterFragment().arguments }

    /** The keyboard's own "copy", "cut" or "paste", for Dart to do. */
    fun keyboard(action: String) {
        clipboardChannel?.invokeMethod("keyboard", action)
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
