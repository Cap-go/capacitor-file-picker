package app.capgo.capacitor.filepicker;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;
import com.getcapacitor.JSObject;
import java.io.FileNotFoundException;
import java.io.IOException;
import java.util.concurrent.TimeoutException;

final class PickFailureClassifier {

    static final long PER_ITEM_TIMEOUT_SECONDS = 120;

    private PickFailureClassifier() {}

    @NonNull
    static String classifyReason(@NonNull Throwable error) {
        if (error instanceof TimeoutException) {
            return "timeout";
        }
        if (error instanceof FileNotFoundException) {
            return "gone";
        }
        if (error instanceof SecurityException) {
            return "denied";
        }
        if (error instanceof IOException) {
            return "transient";
        }
        return "transient";
    }

    @NonNull
    static JSObject buildFailure(int index, @NonNull String name, @NonNull Throwable error) {
        JSObject failure = new JSObject();
        failure.put("index", index);
        failure.put("name", name);
        failure.put("reason", classifyReason(error));
        String message = error.getMessage();
        failure.put("message", message != null && !message.isEmpty() ? message : error.getClass().getSimpleName());
        return failure;
    }

    @NonNull
    static JSObject buildFailure(int index, @NonNull String name, @NonNull String reason, @NonNull String message) {
        JSObject failure = new JSObject();
        failure.put("index", index);
        failure.put("name", name);
        failure.put("reason", reason);
        failure.put("message", message);
        return failure;
    }
}
