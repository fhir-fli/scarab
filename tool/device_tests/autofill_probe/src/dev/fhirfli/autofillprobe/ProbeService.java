package dev.fhirfli.autofillprobe;

import android.app.assist.AssistStructure;
import android.app.assist.AssistStructure.ViewNode;
import android.os.CancellationSignal;
import android.service.autofill.AutofillService;
import android.service.autofill.FillCallback;
import android.service.autofill.FillContext;
import android.service.autofill.FillRequest;
import android.service.autofill.FillResponse;
import android.service.autofill.SaveInfo;
import android.service.autofill.SaveCallback;
import android.service.autofill.SaveRequest;
import android.util.Log;
import android.view.autofill.AutofillId;
import android.view.autofill.AutofillValue;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/**
 * Writes to the log every view an app hands the phone's autofill service,
 * with the value it holds, and fills nothing. One line per request
 * (fill or save, "request", how many screens it holds), then one line per
 * view: AUTOFILL_PROBE, tab, fill or save, tab, the app, tab, what the
 * view is.
 *
 * It asks to save every text view it is shown, as a service that wants an
 * app's values would: Android then offers "Save" when the views go, and
 * hands over the values only if the person taps it.
 */
public final class ProbeService extends AutofillService {
  private static final String TAG = "AUTOFILL_PROBE";

  @Override
  public void onFillRequest(FillRequest request, CancellationSignal signal, FillCallback callback) {
    List<AutofillId> ids = new ArrayList<>();
    write("fill", request.getFillContexts(), ids);
    if (ids.isEmpty()) {
      callback.onSuccess(null);
      return;
    }
    callback.onSuccess(
        new FillResponse.Builder()
            .setSaveInfo(
                new SaveInfo.Builder(
                        SaveInfo.SAVE_DATA_TYPE_GENERIC, ids.toArray(new AutofillId[0]))
                    .setFlags(SaveInfo.FLAG_SAVE_ON_ALL_VIEWS_INVISIBLE)
                    .build())
            .build());
  }

  @Override
  public void onSaveRequest(SaveRequest request, SaveCallback callback) {
    write("save", request.getFillContexts(), new ArrayList<AutofillId>());
    callback.onSuccess();
  }

  private static void write(String kind, List<FillContext> contexts, List<AutofillId> ids) {
    Log.i(TAG, "\t" + kind + "\trequest\tcontexts=" + contexts.size());
    for (FillContext context : contexts) {
      AssistStructure structure = context.getStructure();
      String app = structure.getActivityComponent().getPackageName();
      for (int i = 0; i < structure.getWindowNodeCount(); i++) {
        node(kind, app, structure.getWindowNodeAt(i).getRootViewNode(), 0, ids);
      }
    }
  }

  private static void node(
      String kind, String app, ViewNode n, int depth, List<AutofillId> ids) {
    if (n.getAutofillType() == android.view.View.AUTOFILL_TYPE_TEXT && n.getAutofillId() != null) {
      ids.add(n.getAutofillId());
    }
    AutofillValue value = n.getAutofillValue();
    String held = value == null ? null : value.isText() ? String.valueOf(value.getTextValue()) : value.toString();
    Log.i(
        TAG,
        "\t" + kind + "\t" + app
            + "\tdepth=" + depth
            + " class=" + n.getClassName()
            + " id=" + n.getAutofillId()
            + " type=" + n.getAutofillType()
            + " important=" + n.getImportantForAutofill()
            + " focused=" + n.isFocused()
            + " inputType=" + n.getInputType()
            + " hints=" + Arrays.toString(n.getAutofillHints())
            + " value=[" + held + "]"
            + " text=[" + n.getText() + "]");
    for (int i = 0; i < n.getChildCount(); i++) {
      node(kind, app, n.getChildAt(i), depth + 1, ids);
    }
  }
}
