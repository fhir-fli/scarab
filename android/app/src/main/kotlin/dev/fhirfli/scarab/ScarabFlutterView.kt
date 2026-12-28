package dev.fhirfli.scarab

import android.content.Context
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
 * "paste"), which does what its own menu would (scarab_clipboard.dart).
 * Everything else the keyboard asks goes on to Flutter unchanged.
 */
class ScarabFlutterView(
    context: Context,
    surface: FlutterSurfaceView,
    private val keyboard: (String) -> Unit,
) : FlutterView(context, surface) {
    override fun onCreateInputConnection(outAttrs: EditorInfo): InputConnection? {
        val flutters = super.onCreateInputConnection(outAttrs) ?: return null
        return object : InputConnectionWrapper(flutters, false) {
            override fun performContextMenuAction(id: Int): Boolean {
                val action = when (id) {
                    android.R.id.copy -> "copy"
                    android.R.id.cut -> "cut"
                    android.R.id.paste, android.R.id.pasteAsPlainText -> "paste"
                    else -> return super.performContextMenuAction(id)
                }
                keyboard(action)
                return true
            }
        }
    }
}
