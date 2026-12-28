package dev.fhirfli.scarab

import android.app.Activity
import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The phone's clipboard, for the two things Scarab asks of it
 * (lib/core/security/scarab_clipboard.dart):
 *
 * - When it last took a copy, by any app (the copy's time, its mark), so
 *   a paste in Scarab takes whichever was copied last, Scarab's own words
 *   or the phone's.
 * - The recovery code, the one thing Scarab puts there, so it can go to a
 *   password manager; marked sensitive, and cleared again.
 *
 * Android lets only the app in front (with input focus) read the clipboard,
 * even its description; any app may write or clear it
 * (ClipboardService.java, android11 to android17 release branches, read
 * 2026-12-27). Nothing says "clear only if still mine", and an app in the
 * background is not told the clip changed. So the recovery code is
 * cleared only while Scarab is in front and the clip is still the one
 * Scarab put there (same label and same copy time):
 *
 * - 60 seconds after the copy, if Scarab is in front then;
 * - otherwise when Scarab next comes back to the front after leaving it
 *   (for the password manager), whenever that is: the screen turned off
 *   and on, or the person back from another app ([back]).
 * - when the session ends with Scarab in front (lock, sign-out).
 *
 * Gap, by design: while Scarab is away, nothing here runs (a Scarab that
 * Android stopped meanwhile clears it once started again and in front). Android 13 and
 * later clear any clip an hour of awake time after it was copied
 * (DEFAULT_CLIPBOARD_TIMEOUT_MILLIS, ClipboardService.java); Android 11
 * and 12 never do, so there the code stays until Scarab is back or
 * something else is copied.
 */
class ScarabClipboard(private val activity: Activity) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "scarab/clipboard"

        /** The label the recovery code goes under, so it is known again. */
        const val LABEL = "Scarab recovery code"

        /** How long the recovery code stays while Scarab is in front. */
        const val CLEAR_AFTER_MS = 60_000L

        /** How long, and how often, a refused read on return is retried. */
        const val RETRY_FOR_MS = 10_000L
        const val RETRY_EVERY_MS = 500L

        private const val PREFS = "scarab_clipboard"
        private const val OURS = "recovery_code_copied_at"

        // ClipDescription.EXTRA_IS_SENSITIVE is API 33; the same string,
        // which Android's guide gives for earlier versions.
        private const val EXTRA_IS_SENSITIVE = "android.content.extra.IS_SENSITIVE"
    }

    private val clipboard =
        activity.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
    private val handler = Handler(Looper.getMainLooper())

    // The copy time of the recovery code Scarab put there, kept on disk
    // (the time only, never the code) so a Scarab that Android stopped
    // while the person was in the password manager still clears it when
    // started again.
    private val saved = activity.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private var ours: Long? = saved.getLong(OURS, 0L).takeIf { it != 0L }
        set(value) {
            field = value
            saved.edit().apply {
                if (value == null) remove(OURS) else putLong(OURS, value)
            }.apply()
        }

    /** Scarab left the front since the copy (onStop), or was started again. */
    private var leftSinceCopy = ours != null

    private val clearLater = Runnable {
        if (activity.hasWindowFocus()) clearIfOurs() else leftSinceCopy = true
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "systemMark" -> result.success(systemStamp())
            "copySensitive" -> {
                copySensitive(call.arguments as String)
                result.success(null)
            }
            // What the clip is marked, never what it holds: its label and
            // whether it is marked sensitive (integration_test/
            // clipboard_test.dart checks the recovery code's).
            "describeClip" -> result.success(
                clipboard.primaryClipDescription?.let {
                    mapOf(
                        "label" to it.label?.toString(),
                        "sensitive" to (it.extras?.getBoolean(EXTRA_IS_SENSITIVE) ?: false),
                    )
                },
            )
            "clearIfOurs" -> {
                if (clipboard.primaryClipDescription != null) clearIfOurs()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /** The clip's copy time, or null with none or none readable. */
    private fun systemStamp(): Long? {
        val stamp = clipboard.primaryClipDescription?.timestamp ?: return null
        return if (stamp == 0L) null else stamp
    }

    private fun copySensitive(text: String) {
        val clip = ClipData.newPlainText(LABEL, text)
        clip.description.extras = PersistableBundle().apply {
            putBoolean(EXTRA_IS_SENSITIVE, true)
        }
        clipboard.setPrimaryClip(clip)
        ours = systemStamp()
        leftSinceCopy = false
        handler.removeCallbacks(clearLater)
        handler.postDelayed(clearLater, CLEAR_AFTER_MS)
    }

    /** Clears the clip if it is still Scarab's recovery code. */
    private fun clearIfOurs() {
        val at = ours ?: return
        val now = clipboard.primaryClipDescription
        if (now != null && now.label == LABEL && now.timestamp == at) {
            clipboard.clearPrimaryClip()
        }
        // Not Scarab's any more: another copy replaced it, and is left.
        ours = null
        handler.removeCallbacks(clearLater)
    }

    /** MainActivity.onStop: Scarab has left the front. */
    fun stopped() {
        handler.removeCallbacks(retryBack)
        if (ours != null) leftSinceCopy = true
    }

    /**
     * MainActivity.onResume and onWindowFocusChanged: Scarab is back in
     * front. Clears the recovery code if it is still there. Android refuses
     * the read until Scarab has input focus, which comes after onResume,
     * and the activity is not always told: on the Android 13 emulator,
     * 2026-12-28, an activity brought back by `am start` had its read
     * refused at onResume ("application is not in focus"), was never sent
     * onWindowFocusChanged, yet could read the clipboard a few seconds
     * later. So a refused read is tried again every half second, for up
     * to [RETRY_FOR_MS], while Scarab stays in front.
     */
    fun back() {
        handler.removeCallbacks(retryBack)
        retriesLeft = (RETRY_FOR_MS / RETRY_EVERY_MS).toInt()
        tryBack()
    }

    private var retriesLeft = 0
    private val retryBack = Runnable { tryBack() }

    private fun tryBack() {
        if (!leftSinceCopy) return
        if (clipboard.primaryClipDescription == null) {
            if (retriesLeft-- > 0) handler.postDelayed(retryBack, RETRY_EVERY_MS)
            return
        }
        leftSinceCopy = false
        clearIfOurs()
    }
}
