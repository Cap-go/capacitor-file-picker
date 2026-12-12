package app.capgo.capacitor.filepicker;

import android.Manifest;
import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.ClipData;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.provider.MediaStore;
import android.webkit.MimeTypeMap;
import androidx.activity.result.ActivityResult;
import androidx.annotation.Nullable;
import com.getcapacitor.JSArray;
import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.ActivityCallback;
import com.getcapacitor.annotation.CapacitorPlugin;
import com.getcapacitor.annotation.Permission;
import com.getcapacitor.annotation.PermissionCallback;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import org.json.JSONException;

@CapacitorPlugin(
    name = "CapgoFilePicker",
    permissions = {
        @Permission(
            alias = "readExternalStorage",
            strings = {
                Manifest.permission.READ_EXTERNAL_STORAGE, Manifest.permission.READ_MEDIA_IMAGES, Manifest.permission.READ_MEDIA_VIDEO
            }
        ),
        @Permission(alias = "accessMediaLocation", strings = { Manifest.permission.ACCESS_MEDIA_LOCATION })
    }
)
public class CapgoFilePickerPlugin extends Plugin {

    private final String pluginVersion = "9.0.1";

    private PickerLaunchQueue pickerLaunchQueue;

    @Override
    public void load() {
        super.load();
        pickerLaunchQueue = new PickerLaunchQueue((runnable) -> bridge.executeOnMainThread(runnable), this::launchPickerActivity);
    }

    private boolean launchPickerActivity(PickerLaunchQueue.PendingPickerLaunch launch) {
        try {
            startActivityForResult(launch.call, launch.getIntent(), launch.callbackName);
            return true;
        } catch (ActivityNotFoundException e) {
            launch.call.reject("Unable to open file picker", e);
            return false;
        }
    }

    // MARK: - Pick Files

    @PluginMethod
    public void pickFiles(PluginCall call) {
        int limit = call.getInt("limit", 0);

        Intent intent = new Intent(Intent.ACTION_GET_CONTENT);
        intent.setType("*/*");

        JSArray types = call.getArray("types");
        if (types != null && types.length() > 0) {
            try {
                String[] mimeTypes = new String[types.length()];
                for (int i = 0; i < types.length(); i++) {
                    String type = types.getString(i);
                    if (type.startsWith(".")) {
                        String ext = type.substring(1);
                        String mimeType = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext);
                        mimeTypes[i] = mimeType != null ? mimeType : "*/*";
                    } else {
                        mimeTypes[i] = type;
                    }
                }
                intent.putExtra(Intent.EXTRA_MIME_TYPES, mimeTypes);
            } catch (JSONException e) {
                // Use default type
            }
        }

        intent.addCategory(Intent.CATEGORY_OPENABLE);
        intent.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, limit != 1);

        // ACTION_GET_CONTENT has no maximum-count extra, so the result is always trimmed to `limit`.
        enqueuePickerLaunch(call, intent, "pickFilesResult", true);
    }

    // MARK: - Pick Images

    @PluginMethod
    public void pickImages(PluginCall call) {
        int limit = call.getInt("limit", 0);
        boolean photoPickerAvailable = MediaPickerIntents.isPhotoPickerAvailable();
        boolean truncateResults = MediaPickerIntents.shouldTruncateResultsToLimit(photoPickerAvailable);

        Intent intent = MediaPickerIntents.buildPickImagesIntent(limit, photoPickerAvailable);
        enqueuePickerLaunch(call, intent, "pickMediaResult", truncateResults);
    }

    // MARK: - Pick Videos

    @PluginMethod
    public void pickVideos(PluginCall call) {
        int limit = call.getInt("limit", 0);
        boolean photoPickerAvailable = MediaPickerIntents.isPhotoPickerAvailable();
        boolean truncateResults = MediaPickerIntents.shouldTruncateResultsToLimit(photoPickerAvailable);

        Intent intent = MediaPickerIntents.buildPickVideosIntent(limit, photoPickerAvailable);
        enqueuePickerLaunch(call, intent, "pickMediaResult", truncateResults);
    }

    // MARK: - Pick Media

    @PluginMethod
    public void pickMedia(PluginCall call) {
        int limit = call.getInt("limit", 0);

        Intent intent;
        boolean photoPickerAvailable = MediaPickerIntents.isPhotoPickerAvailable();
        boolean truncateResults = false;
        if (photoPickerAvailable) {
            intent = new Intent(MediaStore.ACTION_PICK_IMAGES);
            intent.setType("*/*");
            intent.putExtra(Intent.EXTRA_MIME_TYPES, new String[] { "image/*", "video/*" });
            MediaPickerIntents.applyPhotoPickerMaxLimit(intent, limit, MediaStore.getPickImagesMaxLimit());
        } else {
            truncateResults = true;
            intent = new Intent(Intent.ACTION_GET_CONTENT);
            intent.setType("*/*");
            intent.putExtra(Intent.EXTRA_MIME_TYPES, new String[] { "image/*", "video/*" });
            intent.addCategory(Intent.CATEGORY_OPENABLE);
            intent.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, limit != 1);
        }

        enqueuePickerLaunch(call, intent, "pickMediaResult", truncateResults);
    }

    // MARK: - Pick Directory

    @PluginMethod
    public void pickDirectory(PluginCall call) {
        Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE);
        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_GRANT_WRITE_URI_PERMISSION);

        enqueuePickerLaunch(call, intent, "pickDirectoryResult", false);
    }

    // MARK: - Convert HEIC to JPEG

    @PluginMethod
    public void convertHeicToJpeg(PluginCall call) {
        call.reject("convertHeicToJpeg is not supported on Android");
    }

    // MARK: - Copy File

    @PluginMethod
    public void copyFile(PluginCall call) {
        String from = call.getString("from");
        String to = call.getString("to");
        boolean overwrite = call.getBoolean("overwrite", false);

        if (from == null || to == null) {
            call.reject("from and to are required");
            return;
        }

        try {
            File fromFile = new File(from);
            File toFile = new File(to);

            if (!fromFile.exists()) {
                call.reject("Source file does not exist");
                return;
            }

            if (toFile.exists() && !overwrite) {
                call.reject("Destination file already exists");
                return;
            }

            // Create parent directories if needed
            File parentDir = toFile.getParentFile();
            if (parentDir != null && !parentDir.exists()) {
                parentDir.mkdirs();
            }

            try (InputStream in = new FileInputStream(fromFile); OutputStream out = new FileOutputStream(toFile)) {
                byte[] buffer = new byte[8192];
                int length;
                while ((length = in.read(buffer)) > 0) {
                    out.write(buffer, 0, length);
                }
            }

            call.resolve();
        } catch (Exception e) {
            call.reject("Failed to copy file: " + e.getMessage());
        }
    }

    // MARK: - Permissions

    @PluginMethod
    public void checkPermissions(PluginCall call) {
        JSObject result = new JSObject();
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            result.put("readExternalStorage", "granted");
        } else {
            String state = getPermissionState("readExternalStorage").toString().toLowerCase();
            result.put("readExternalStorage", state);
        }
        call.resolve(result);
    }

    @PluginMethod
    public void requestPermissions(PluginCall call) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            JSObject result = new JSObject();
            result.put("readExternalStorage", "granted");
            call.resolve(result);
        } else {
            requestPermissionForAlias("readExternalStorage", call, "permissionCallback");
        }
    }

    @PermissionCallback
    private void permissionCallback(PluginCall call) {
        JSObject result = new JSObject();
        String state = getPermissionState("readExternalStorage").toString().toLowerCase();
        result.put("readExternalStorage", state);
        call.resolve(result);
    }

    // MARK: - Plugin Version

    @PluginMethod
    public void getPluginVersion(PluginCall call) {
        JSObject ret = new JSObject();
        ret.put("version", this.pluginVersion);
        call.resolve(ret);
    }

    // MARK: - Activity Results

    @ActivityCallback
    private void pickFilesResult(PluginCall call, ActivityResult result) {
        handleFilePickerResult(call, result, true);
    }

    @ActivityCallback
    private void pickMediaResult(PluginCall call, ActivityResult result) {
        handleFilePickerResult(call, result, truncateResultsForCall(call));
    }

    private boolean truncateResultsForCall(PluginCall call) {
        // Every pickMediaResult launch truncates exactly when the system photo picker is unavailable, so the
        // device capability is the fallback for a call restored after activity recreation.
        boolean fallback = MediaPickerIntents.shouldTruncateResultsToLimit(MediaPickerIntents.isPhotoPickerAvailable());
        return pickerLaunchQueue.isTruncateResultsForCall(call, fallback);
    }

    private void handleFilePickerResult(PluginCall call, ActivityResult result, boolean truncateResultsToLimit) {
        if (call == null) {
            completeActivePickerLaunch();
            return;
        }

        if (result.getResultCode() != Activity.RESULT_OK) {
            notifyListeners("pickerDismissed", new JSObject());
            JSObject ret = new JSObject();
            ret.put("files", new JSArray());
            ret.put("failures", new JSArray());
            call.resolve(ret);
            completeActivePickerLaunch();
            return;
        }

        Intent data = result.getData();
        if (data == null) {
            JSObject ret = new JSObject();
            ret.put("files", new JSArray());
            ret.put("failures", new JSArray());
            call.resolve(ret);
            completeActivePickerLaunch();
            return;
        }

        List<Uri> uris = new ArrayList<>();

        ClipData clipData = data.getClipData();
        if (clipData != null) {
            for (int i = 0; i < clipData.getItemCount(); i++) {
                uris.add(clipData.getItemAt(i).getUri());
            }
        } else if (data.getData() != null) {
            uris.add(data.getData());
        }

        if (truncateResultsToLimit) {
            int limit = call.getInt("limit", 0);
            uris = MediaPickerIntents.truncateUris(uris, limit);
        }

        boolean readData = call.getBoolean("readData", false);
        int copyTimeoutMs = PickedFileLoader.normalizeCopyTimeoutMs(call.getInt("copyTimeoutMs", PickedFileLoader.DEFAULT_COPY_TIMEOUT_MS));

        if (uris.isEmpty()) {
            JSObject ret = new JSObject();
            ret.put("files", new JSArray());
            ret.put("failures", new JSArray());
            call.resolve(ret);
            completeActivePickerLaunch();
            return;
        }

        List<Uri> urisToLoad = uris;
        PluginCall resolveCall = call;
        ExecutorService pickerExecutor = Executors.newSingleThreadExecutor();
        pickerExecutor.execute(() -> {
            PickedFileLoader.LoadResult loaded = PickedFileLoader.loadAll(getContext(), urisToLoad, readData, copyTimeoutMs);
            JSObject ret = new JSObject();
            ret.put("files", loaded.files);
            ret.put("failures", loaded.failures);
            bridge.executeOnMainThread(() -> {
                resolveCall.resolve(ret);
                completeActivePickerLaunch();
            });
        });
        pickerExecutor.shutdown();
    }

    @ActivityCallback
    private void pickDirectoryResult(PluginCall call, ActivityResult result) {
        if (call == null) {
            completeActivePickerLaunch();
            return;
        }

        try {
            if (result.getResultCode() != Activity.RESULT_OK) {
                notifyListeners("pickerDismissed", new JSObject());
                call.reject("User cancelled");
                return;
            }

            Intent data = result.getData();
            if (data == null || data.getData() == null) {
                call.reject("No directory selected");
                return;
            }

            Uri uri = data.getData();
            String path = getPathFromUri(uri);

            JSObject ret = new JSObject();
            ret.put("path", path != null ? path : uri.toString());
            call.resolve(ret);
        } finally {
            completeActivePickerLaunch();
        }
    }

    private void enqueuePickerLaunch(PluginCall call, Intent intent, String callbackName, boolean truncateResultsToLimit) {
        PickerLaunchQueue.PendingPickerLaunch launch = new PickerLaunchQueue.PendingPickerLaunch(
            call,
            intent,
            callbackName,
            truncateResultsToLimit
        );
        pickerLaunchQueue.enqueue(launch);
    }

    private void completeActivePickerLaunch() {
        pickerLaunchQueue.completeActive();
    }

    // MARK: - Helpers

    @Nullable
    private String getPathFromUri(Uri uri) {
        if (uri == null) {
            return null;
        }

        // Try to get actual file path
        if ("file".equals(uri.getScheme())) {
            return uri.getPath();
        }

        // For content URIs, return the URI string
        return uri.toString();
    }
}
