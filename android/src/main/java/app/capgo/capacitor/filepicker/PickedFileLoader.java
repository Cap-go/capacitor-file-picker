package app.capgo.capacitor.filepicker;

import android.content.Context;
import android.database.Cursor;
import android.graphics.BitmapFactory;
import android.media.MediaMetadataRetriever;
import android.net.Uri;
import android.os.SystemClock;
import android.provider.MediaStore;
import android.provider.OpenableColumns;
import android.util.Base64;
import android.webkit.MimeTypeMap;
import androidx.annotation.Nullable;
import com.getcapacitor.JSArray;
import com.getcapacitor.JSObject;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileNotFoundException;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.security.SecureRandom;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;

final class PickedFileLoader {

    static final int DEFAULT_COPY_TIMEOUT_MS = 180_000;
    static final int MAX_COPY_TIMEOUT_MS = 600_000;
    private static final String CACHE_DIR_NAME = "capgo_file_picker";
    private static final int COPY_BUFFER_SIZE = 8192;

    private PickedFileLoader() {}

    static int normalizeCopyTimeoutMs(int copyTimeoutMs) {
        int timeout = copyTimeoutMs > 0 ? copyTimeoutMs : DEFAULT_COPY_TIMEOUT_MS;
        return Math.min(timeout, MAX_COPY_TIMEOUT_MS);
    }

    static final class LoadResult {

        final JSArray files;
        final JSArray failures;

        LoadResult(JSArray files, JSArray failures) {
            this.files = files;
            this.failures = failures;
        }
    }

    static LoadResult loadAll(Context context, List<Uri> uris, boolean readData, int copyTimeoutMs) {
        int timeout = normalizeCopyTimeoutMs(copyTimeoutMs);
        int count = uris.size();
        JSObject[] filesByIndex = new JSObject[count];
        List<JSObject> failures = new ArrayList<>();
        ExecutorService executor = Executors.newFixedThreadPool(Math.min(4, Math.max(1, count)));

        try {
            ensurePickerCacheDir(context);

            List<Future<ItemLoadOutcome>> futures = new ArrayList<>(count);
            for (int index = 0; index < count; index++) {
                final int itemIndex = index;
                final Uri uri = uris.get(index);
                futures.add(
                    executor.submit(
                        new Callable<ItemLoadOutcome>() {
                            @Override
                            public ItemLoadOutcome call() {
                                return loadSingle(context, uri, itemIndex, readData, timeout);
                            }
                        }
                    )
                );
            }

            for (int index = 0; index < futures.size(); index++) {
                Future<ItemLoadOutcome> future = futures.get(index);
                try {
                    ItemLoadOutcome outcome = future.get(timeout, TimeUnit.MILLISECONDS);
                    if (outcome.file != null) {
                        filesByIndex[index] = outcome.file;
                    } else if (outcome.failure != null) {
                        failures.add(outcome.failure);
                    }
                } catch (TimeoutException e) {
                    future.cancel(true);
                    failures.add(buildFailure(index, "", "timeout", "Timed out while loading the selected file"));
                } catch (ExecutionException e) {
                    Throwable cause = e.getCause() != null ? e.getCause() : e;
                    failures.add(buildFailure(index, "", classifyReason(cause), safeMessage(cause)));
                } catch (InterruptedException e) {
                    Thread.currentThread().interrupt();
                    failures.add(buildFailure(index, "", "transient", "Interrupted while loading the selected file"));
                }
            }
        } catch (IOException e) {
            for (int index = 0; index < count; index++) {
                failures.add(buildFailure(index, "", "transient", e.getMessage()));
            }
        } finally {
            executor.shutdownNow();
        }

        JSArray files = new JSArray();
        for (JSObject file : filesByIndex) {
            if (file != null) {
                files.put(file);
            }
        }

        JSArray failureArray = new JSArray();
        for (JSObject failure : failures) {
            failureArray.put(failure);
        }

        return new LoadResult(files, failureArray);
    }

    private static final class ItemLoadOutcome {

        @Nullable
        final JSObject file;

        @Nullable
        final JSObject failure;

        ItemLoadOutcome(@Nullable JSObject file, @Nullable JSObject failure) {
            this.file = file;
            this.failure = failure;
        }
    }

    private static ItemLoadOutcome loadSingle(Context context, Uri uri, int index, boolean readData, int copyTimeoutMs) {
        String displayName = queryDisplayName(context, uri);
        if (displayName == null || displayName.isEmpty()) {
            displayName = "file";
        }
        long deadline = SystemClock.elapsedRealtime() + copyTimeoutMs;
        File localFile = null;

        try {
            localFile = copyUriToCache(context, uri, displayName, deadline);
            JSObject file = buildFileInfo(context, localFile, displayName, readData, deadline, uri);
            checkDeadline(deadline);
            return new ItemLoadOutcome(file, null);
        } catch (TimeoutException e) {
            deleteQuietly(localFile);
            return new ItemLoadOutcome(null, buildFailure(index, displayName, "timeout", e.getMessage()));
        } catch (Exception e) {
            deleteQuietly(localFile);
            return new ItemLoadOutcome(null, buildFailure(index, displayName, classifyReason(e), safeMessage(e)));
        }
    }

    static String classifyReason(Throwable error) {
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

    static JSObject buildFailure(int index, String name, String reason, @Nullable String message) {
        JSObject failure = new JSObject();
        failure.put("index", index);
        failure.put("name", name != null ? name : "");
        failure.put("reason", reason);
        failure.put("message", message != null ? message : "");
        return failure;
    }

    private static String safeMessage(Throwable error) {
        String message = error.getMessage();
        if (message != null && !message.isEmpty()) {
            return message;
        }
        return error.getClass().getSimpleName();
    }

    private static void ensurePickerCacheDir(Context context) throws IOException {
        File cacheDir = new File(context.getCacheDir(), CACHE_DIR_NAME);
        if (!cacheDir.exists() && !cacheDir.mkdirs() && !cacheDir.isDirectory()) {
            throw new IOException("Failed to create picker cache directory");
        }
    }

    @Nullable
    private static String queryDisplayName(Context context, Uri uri) {
        try (Cursor cursor = context.getContentResolver().query(uri, null, null, null, null)) {
            if (cursor != null && cursor.moveToFirst()) {
                int nameIndex = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME);
                if (nameIndex >= 0) {
                    return cursor.getString(nameIndex);
                }
            }
        } catch (Exception ignored) {
            // fall through
        }
        return null;
    }

    @Nullable
    private static Long queryModifiedAt(Context context, Uri uri) {
        try {
            String[] projection = { MediaStore.MediaColumns.DATE_MODIFIED };
            try (Cursor cursor = context.getContentResolver().query(uri, projection, null, null, null)) {
                if (cursor != null && cursor.moveToFirst()) {
                    int columnIndex = cursor.getColumnIndex(MediaStore.MediaColumns.DATE_MODIFIED);
                    if (columnIndex >= 0) {
                        return cursor.getLong(columnIndex) * 1000L;
                    }
                }
            }
        } catch (Exception ignored) {
            // fall through
        }
        return null;
    }

    private static File copyUriToCache(Context context, Uri uri, String displayName, long deadline) throws IOException, TimeoutException {
        File cacheDir = new File(context.getCacheDir(), CACHE_DIR_NAME);
        if (!cacheDir.exists() && !cacheDir.mkdirs() && !cacheDir.isDirectory()) {
            throw new IOException("Failed to create picker cache directory");
        }

        File dest = uniqueCacheFile(cacheDir, displayName);
        boolean success = false;
        try {
            InputStream in;
            try {
                in = context.getContentResolver().openInputStream(uri);
            } catch (FileNotFoundException e) {
                throw e;
            }
            if (in == null) {
                throw new FileNotFoundException("Content provider returned no stream");
            }

            try (InputStream input = in; OutputStream out = openCacheOutputStream(dest)) {
                byte[] buffer = new byte[COPY_BUFFER_SIZE];
                int read;
                while ((read = input.read(buffer)) != -1) {
                    checkDeadline(deadline);
                    out.write(buffer, 0, read);
                }
            }
            success = true;
            return dest;
        } finally {
            if (!success) {
                deleteQuietly(dest);
            }
        }
    }

    private static OutputStream openCacheOutputStream(File dest) throws IOException {
        try {
            return new FileOutputStream(dest);
        } catch (FileNotFoundException e) {
            throw new IOException("Failed to write picker cache file", e);
        }
    }

    private static File uniqueCacheFile(File cacheDir, String displayName) {
        String safeName = displayName.replaceAll("[\\\\/]", "_");
        SecureRandom random = new SecureRandom();
        String suffix = Long.toHexString(random.nextLong());
        return new File(cacheDir, suffix + "_" + safeName);
    }

    private static void checkDeadline(long deadline) throws TimeoutException {
        if (SystemClock.elapsedRealtime() > deadline) {
            throw new TimeoutException("Timed out while loading the selected file");
        }
    }

    private static void deleteQuietly(@Nullable File file) {
        if (file != null && file.exists()) {
            //noinspection ResultOfMethodCallIgnored
            file.delete();
        }
    }

    private static JSObject buildFileInfo(
        Context context,
        File localFile,
        String displayName,
        boolean readData,
        long deadline,
        Uri sourceUri
    ) throws IOException, TimeoutException {
        JSObject result = new JSObject();
        result.put("name", displayName);
        result.put("path", localFile.getAbsolutePath());
        result.put("size", localFile.length());

        String mimeType = resolveMimeType(context, sourceUri, displayName);
        result.put("mimeType", mimeType);

        Long modifiedAt = queryModifiedAt(context, sourceUri);
        if (modifiedAt != null) {
            result.put("modifiedAt", modifiedAt);
        }

        if (mimeType.startsWith("image/")) {
            try (InputStream is = new FileInputStream(localFile)) {
                BitmapFactory.Options options = new BitmapFactory.Options();
                options.inJustDecodeBounds = true;
                BitmapFactory.decodeStream(is, null, options);
                result.put("width", options.outWidth);
                result.put("height", options.outHeight);
            }
        }

        if (mimeType.startsWith("video/")) {
            try {
                MediaMetadataRetriever retriever = new MediaMetadataRetriever();
                retriever.setDataSource(localFile.getAbsolutePath());

                String width = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH);
                String height = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT);
                String duration = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION);
                String rotation = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION);

                int w = width != null ? Integer.parseInt(width) : 0;
                int h = height != null ? Integer.parseInt(height) : 0;
                int rot = rotation != null ? Integer.parseInt(rotation) : 0;

                if (rot == 90 || rot == 270) {
                    result.put("width", h);
                    result.put("height", w);
                } else {
                    result.put("width", w);
                    result.put("height", h);
                }

                if (duration != null) {
                    result.put("duration", Long.parseLong(duration) / 1000.0);
                }

                retriever.release();
            } catch (Exception ignored) {
                // metadata optional
            }
        }

        if (readData) {
            checkDeadline(deadline);
            try (InputStream is = new FileInputStream(localFile)) {
                ByteArrayOutputStream buffer = new ByteArrayOutputStream();
                byte[] data = new byte[COPY_BUFFER_SIZE];
                int length;
                while ((length = is.read(data)) != -1) {
                    checkDeadline(deadline);
                    buffer.write(data, 0, length);
                }
                result.put("data", Base64.encodeToString(buffer.toByteArray(), Base64.NO_WRAP));
            }
        }

        checkDeadline(deadline);
        return result;
    }

    private static String resolveMimeType(Context context, Uri sourceUri, String displayName) {
        try {
            String fromResolver = context.getContentResolver().getType(sourceUri);
            if (fromResolver != null) {
                return fromResolver;
            }
        } catch (Exception ignored) {
            // fall through
        }

        String extension = MimeTypeMap.getFileExtensionFromUrl(displayName);
        if (extension != null) {
            String mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension.toLowerCase(Locale.ROOT));
            if (mime != null) {
                return mime;
            }
        }

        int dot = displayName.lastIndexOf('.');
        if (dot >= 0 && dot < displayName.length() - 1) {
            String ext = displayName.substring(dot + 1).toLowerCase(Locale.ROOT);
            String mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext);
            if (mime != null) {
                return mime;
            }
        }

        return "application/octet-stream";
    }
}
