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
 * It also tells the phone's autofill service nothing (hipaa-program
 * REQUEST-scarab item 18; Grey 2026-12-28: no box in Scarab autofills).
 * Flutter offers every text box to the service unless the box turns it
 * off (`autofillHints: null`), and some boxes cannot (SearchBar has no
 * such setting). Measured 2026-12-28, Android 16 emulator, a test service
 * that asks to save (tool/device_tests/run_autofill_probe.sh): a name
 * typed in Scarab was handed to it when the person left Scarab and tapped
 * Android's "Save". Here the view is marked not for autofill, with its
 * boxes, and hands over no boxes and takes no filled values. Scarab's PIN
 * is a secret that stays on the phone: "the activation secret SHALL
 * remain within the authenticator and its associated user endpoint" (NIST
 * SP 800-63B-4 section 3.2.10, read 2026-12-28).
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
        val flutters = super.onCreateInputConnection(outAttrs) ?: return null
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
