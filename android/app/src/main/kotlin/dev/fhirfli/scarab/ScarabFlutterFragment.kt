package dev.fhirfli.scarab

import android.content.ComponentCallbacks2
import android.os.Bundle
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import android.view.ViewTreeObserver
import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.android.FlutterSurfaceView
import io.flutter.embedding.android.RenderMode
import io.flutter.embedding.android.TransparencyMode
import io.flutter.embedding.engine.renderer.FlutterUiDisplayListener

/**
 * Flutter's fragment, showing a [ScarabFlutterView] in place of Flutter's
 * own view. Flutter makes its view inside its start-up code with no way to
 * supply another, so this uses the two openings it does give:
 * FlutterFragmentActivity.createFlutterFragment ("Subclasses may override
 * this method to return a specialization of FlutterFragment") and
 * [attachToEngineAutomatically] ("Returning false means that the task of
 * attaching the FlutterView to the engine will be taken over by the host
 * application"); both quoted from the Flutter 3.50.4 engine source.
 *
 * Flutter still makes its own view, which is never attached to the engine
 * and never put on screen. What its start-up code does with that view is
 * done here for ours, each from FlutterActivityAndFragmentDelegate (Flutter
 * 3.50.4): attach in onCreateView and detach in onDestroyView; hold
 * Android's first draw until Flutter has drawn (delayFirstAndroidViewDraw),
 * so the launch screen stays until then; tell the host the first frame is
 * up; hide the view in onStop and put it back in onStart; and tell Dart
 * when the phone is low on memory (onTrimMemory does that only once its
 * own view has drawn, isFirstFrameRendered, which it never does).
 * Everything else (the engine, plugins, back, lifecycle) stays Flutter's.
 *
 * After each Flutter upgrade: every line of that file naming
 * "flutterView", "flutterUiDisplayListener" or "isFirstFrameRendered" is
 * kept, with the Flutter version, in tool/flutter_upgrade/start_up_code.txt,
 * and test/unit/core/security/flutter_start_up_code_test.dart fails when
 * the Flutter in use differs. Check its new lines for a use not listed
 * above, then run tool/flutter_upgrade/record_start_up_code.sh: it runs
 * the test on a phone (tool/device_tests/run_keyboard_clipboard.sh) and
 * writes the file again only when that passes.
 */
class ScarabFlutterFragment : FlutterFragment() {
    private var shown: ScarabFlutterView? = null
    private var drawn = false
    private var everDrawn = false
    private var visibilityAtStop: Int? = null
    private var holdFirstDraw: ViewTreeObserver.OnPreDrawListener? = null

    private val firstFrame = object : FlutterUiDisplayListener {
        override fun onFlutterUiDisplayed() {
            drawn = true
            everDrawn = true
            this@ScarabFlutterFragment.onFlutterUiDisplayed()
        }

        override fun onFlutterUiNoLongerDisplayed() {
            drawn = false
            this@ScarabFlutterFragment.onFlutterUiNoLongerDisplayed()
        }
    }

    override fun attachToEngineAutomatically(): Boolean = false

    override fun onCreateView(
        inflater: LayoutInflater,
        container: ViewGroup?,
        savedInstanceState: Bundle?,
    ): View {
        // Flutter's own view: made, and left unattached and off screen.
        super.onCreateView(inflater, container, savedInstanceState)
        check(renderMode == RenderMode.surface) { "Scarab draws on a surface" }
        val context = requireContext()
        val view = ScarabFlutterView(
            context,
            FlutterSurfaceView(context, transparencyMode == TransparencyMode.transparent),
        ) { action -> (activity as? MainActivity)?.keyboard(action) }
        view.addOnFirstFrameRenderedListener(firstFrame)
        view.attachToFlutterEngine(checkNotNull(flutterEngine))
        view.id = FLUTTER_VIEW_ID
        if (requireArguments().getBoolean(ARG_SHOULD_DELAY_FIRST_ANDROID_VIEW_DRAW)) {
            val hold = object : ViewTreeObserver.OnPreDrawListener {
                override fun onPreDraw(): Boolean {
                    if (drawn) {
                        view.viewTreeObserver.removeOnPreDrawListener(this)
                        holdFirstDraw = null
                    }
                    return drawn
                }
            }
            view.viewTreeObserver.addOnPreDrawListener(hold)
            holdFirstDraw = hold
        }
        shown = view
        return view
    }

    override fun onStart() {
        super.onStart()
        visibilityAtStop?.let { shown?.visibility = it }
    }

    override fun onStop() {
        super.onStop()
        shown?.let {
            visibilityAtStop = it.visibility
            it.visibility = View.GONE
        }
    }

    override fun onTrimMemory(level: Int) {
        // Flutter's part: the renderer and platform views.
        super.onTrimMemory(level)
        if (everDrawn && level >= ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW) {
            flutterEngine?.let {
                it.dartExecutor.notifyLowMemoryWarning()
                it.systemChannel.sendMemoryPressureWarning()
            }
        }
    }

    override fun onDestroyView() {
        shown?.let { view ->
            holdFirstDraw?.let { view.viewTreeObserver.removeOnPreDrawListener(it) }
            holdFirstDraw = null
            view.detachFromFlutterEngine()
            view.removeOnFirstFrameRenderedListener(firstFrame)
        }
        shown = null
        super.onDestroyView()
    }
}
