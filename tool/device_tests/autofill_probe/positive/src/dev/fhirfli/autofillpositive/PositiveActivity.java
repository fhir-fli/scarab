package dev.fhirfli.autofillpositive;

import android.app.Activity;
import android.os.Bundle;
import android.view.View;
import android.widget.EditText;

/** One ordinary text box, marked for autofill and focused on opening. */
public final class PositiveActivity extends Activity {
  @Override
  protected void onCreate(Bundle state) {
    super.onCreate(state);
    EditText box = new EditText(this);
    box.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_YES);
    box.setAutofillHints(View.AUTOFILL_HINT_NAME);
    setContentView(box);
    box.requestFocus();
  }
}
