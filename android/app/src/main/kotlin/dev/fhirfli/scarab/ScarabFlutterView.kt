package dev.fhirfli.scarab

import android.content.Context
import android.util.SparseArray
import android.view.View
import android.view.ViewStructure
import android.view.autofill.AutofillValue
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputConnection
import android.view.inputmethod.InputConnectionWrapper
import io.flutter.embedding.android.FlutterSurfaceView
import io.flutter.embedding.android.FlutterView

/**
 * Flutter's view, with the keyboard's own Copy, Cut and Paste handed to
 * Scarab (164.312(a)(1); hipaa-program REQUEST-scarab item 15).
 *
 * A keyboard app can ask the field it types into to copy, cut or paste
 * (InputConnection.performContextMenuAction; Gboard's "Text editing" panel
 * does). Flutter's engine answers in Java, straight to and from the phone's
 * clipboard (InputConnectionAdaptor.doPerformContextMenuAction), so Dart,
 * and with it Scarab's own clipboard, never hears of it; an obscured field
 * is copied too. Measured 2026-12-28, Android 16 emulator, Gboard: Select
 * all then Copy put the field's words on the phone's clipboard
 * (flutter/flutter#199530).
 *
 * Here those three go to Dart instead ([keyboard], "copy", "cut" or
 * "paste"), which does it as a key press in the field would
 * (scarab_clipboard.dart). Everything else the keyboard asks goes on to
 * Flutter unchanged.
 *
 * It also hands the phone's autofill service no box and no value
 * (hipaa-program REQUEST-scarab item 18; Grey 2026-12-28: no box in
 * Scarab autofills). Flutter offers every text box to the service unless
 * the box turns it off (`autofillHints: null`), and some boxes cannot:
 * SearchBar has no such setting, nor have the note editor's link and
 * colour boxes (flutter_quill). Measured 2026-12-28, Android 16 emulator,
 * a test service that asks to save
 * (tool/device_tests/run_autofill_probe.sh): a name typed in Scarab was
 * handed to it when the person left Scarab and tapped Android's "Save".
 *
 * Here the view is marked not for autofill, with its boxes, and hands
 * over no boxes and takes no filled values. The mark alone is not enough:
 * Android still asks a view that is not for autofill for its boxes on a
 * manual request and under some phone settings
 * (ViewGroup.populateChildrenForAutofill, Android 16 source), so the two
 * overrides answer with none. What is left: for a box that does not turn
 * autofill off itself, Flutter's engine still tells Android the box was
 * entered (TextInputPlugin.notifyViewEntered), and the service gets one
 * request naming Scarab's screen with no box in it (measured, same run).
 * It learns that Scarab was in use, and when; not what was typed.
 *
 * Scarab's PIN is checked on the phone, never by a server, so NIST's
 * rule that verifiers allow password managers and autofill (SP 800-63B-4
 * section 3.1.1.2, "centrally verified passwords") is not about it. Its
 * rule is 3.2.10, activation secrets: "the activation secret SHALL remain
 * within the authenticator and its associated user endpoint" (both read
 * 2026-12-28 at pages.nist.gov/800-63-4/sp800-63b/authenticators/). The
 * section does not name password managers; a manager that copies what it
 * saves to its maker's servers takes the PIN off the phone.
 *
 * It also asks the keyboard not to learn from what is typed in any box
 * of Scarab's (hipaa-program REQUEST-scarab item 19; Grey 2026-12-30):
 * EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING, a request that the
 * keyboard "should not update any personalized data such as typing
 * history and personalized language model", of which Android says "the
 * flag is not a guarantee, and some IMEs may not respect it" (both read
 * 2026-12-29 in EditorInfo.java, SDK sources android-36). Flutter sets
 * the flag only for a box that asks (enableIMEPersonalizedLearning:
 * false), and the note editor (flutter_quill) cannot ask; set here, every
 * box carries it. Measured 2026-12-30, Android 16 emulator, Gboard
 * (tool/device_tests/run_keyboard_learning.sh): without it the box's
 * options reached the keyboard as 0x2000006 and 0x2000005, flag unset.
 * The cost: a keyboard that obeys stops learning names and words typed
 * in Scarab, so it does not offer them later, in Scarab or elsewhere.
 */
class ScarabFlutterView(
    context: Context,
    surface: FlutterSurfaceView,
    private val keyboard: (String) -> Unit,
) : FlutterView(context, surface) {
    init {
        // After Flutter's own constructor, which marks the view for autofill.
        importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS
    }

    override fun onProvideAutofillVirtualStructure(structure: ViewStructure, flags: Int) {}

    override fun autofill(values: SparseArray<AutofillValue>) {}

    override fun onCreateInputConnection(outAttrs: EditorInfo): InputConnection? {
        val box = super.onCreateInputConnection(outAttrs)
        // After Flutter has filled the options in: it sets them whole.
        // With no box too: Android hands the keyboard these options even
        // then (InputMethodManager.createInputConnection, SDK sources
        // android-36).
        outAttrs.imeOptions = outAttrs.imeOptions or EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING
        val flutters = box ?: return null
        return object : InputConnectionWrapper(flutters, false) {
            override fun performContextMenuAction(id: Int): Boolean {
                val action = when (id) {
                    android.R.id.copy -> "copy"
                    android.R.id.cut -> "cut"
                    android.R.id.paste -> "paste"
                    else -> return super.performContextMenuAction(id)
                }
                keyboard(action)
                return true
            }
        }
    }
}
