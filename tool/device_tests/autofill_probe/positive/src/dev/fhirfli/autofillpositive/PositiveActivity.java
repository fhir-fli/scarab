package dev.fhirfli.autofillpositive;

import android.app.Activity;
import android.os.Bundle;
import android.view.View;
import android.view.WindowManager;
import android.widget.EditText;

/**
 * One ordinary text box, marked for autofill and focused on opening.
 *
 * The window is marked secure, as Scarab's is, so Android keeps no
 * picture of it when it closes. On the Android 16 emulator started with
 * -gpu guest, saving that picture brings Android's system process down
 * (TaskSnapshotPersister, GoldfishMapper::readFromHost) and the phone
 * comes back locked. Measured 2026-12-28, each left with Back: this
 * screen without the mark, and Android's own Settings, crashed it (1 of 1
 * each); this screen with the mark did not (1 of 1).
 */
public final class PositiveActivity extends Activity {
  @Override
  protected void onCreate(Bundle state) {
    super.onCreate(state);
    getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
    EditText box = new EditText(this);
    box.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_YES);
    box.setAutofillHints(View.AUTOFILL_HINT_NAME);
    setContentView(box);
    box.requestFocus();
  }
}
