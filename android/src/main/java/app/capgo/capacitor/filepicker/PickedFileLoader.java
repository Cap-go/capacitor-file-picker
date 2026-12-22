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
import java.util.HashMap;
import java.util.Iterator;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.Callable;
import java.util.concurrent.CancellationException;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorCompletionService;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.ThreadFactory;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.concurrent.atomic.AtomicIntegerArray;
import java.util.concurrent.atomic.AtomicLongArray;
import java.util.concurrent.atomic.AtomicReferenceArray;

final class PickedFileLoader {

    static final int DEFAULT_COPY_TIMEOUT_MS = 180_000;
    static final int MAX_COPY_TIMEOUT_MS = 600_000;
    private static final String CACHE_DIR_NAME = "capgo_file_picker";
    private static final int COPY_BUFFER_SIZE = 8192;
    private static final int MAX_ACTIVE_LOADS = 4;
    private static final long START_POLL_INTERVAL_MS = 50;
    private static final int MAX_CACHE_EXTENSION_LENGTH = 10;
    private static final SecureRandom CACHE_NAME_RANDOM = new SecureRandom();
    private static final ThreadFactory LOADER_THREAD_FACTORY = (runnable) -> {
        Thread thread = new Thread(runnable, "CapgoFilePickerLoader");
        thread.setDaemon(true);
        return thread;
    };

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

    /**
     * Hands each item's cache file from its worker to the collector exactly once.
     * A worker publishes a successful copy; the collector abandons an item it gave up on.
     * Whichever side loses the race owns the file and deletes it, so a copy whose
     * result is never delivered cannot be left behind in the cache.
     */
    static final class CacheFileOwnership {

        private static final int RUNNING = 0;
        private static final int PUBLISHED = 1;
        private static final int ABANDONED = 2;

        private final AtomicIntegerArray states;
        private final AtomicReferenceArray<File> files;

        CacheFileOwnership(int count) {
            states = new AtomicIntegerArray(count);
            files = new AtomicReferenceArray<>(count);
        }

        /** Worker side. Returns false, after deleting the file, when the collector already gave up on the item. */
        boolean publish(int index, File file) {
            files.set(index, file);
            if (states.compareAndSet(index, RUNNING, PUBLISHED)) {
                return true;
            }
            files.set(index, null);
            deleteQuietly(file);
            return false;
        }

        /** Collector side. Returns false when the worker already published, so its result must be collected. */
        boolean abandon(int index) {
            return states.compareAndSet(index, RUNNING, ABANDONED);
        }

        /** Collector side, for an item whose result will not be delivered. Deletes a published copy. */
        void discard(int index) {
            if (abandon(index)) {
                return;
            }
            File file = files.getAndSet(index, null);
            deleteQuietly(file);
        }
    }

    static LoadResult loadAll(Context context, List<Uri> uris, boolean readData, int copyTimeoutMs) {
        return loadAll(context, uris, readData, copyTimeoutMs, Executors.newCachedThreadPool(LOADER_THREAD_FACTORY));
    }

    static LoadResult loadAll(Context context, List<Uri> uris, boolean readData, int copyTimeoutMs, ExecutorService executor) {
        int timeout = normalizeCopyTimeoutMs(copyTimeoutMs);
        int count = uris.size();
        JSObject[] filesByIndex = new JSObject[count];
        List<JSObject> failures = new ArrayList<>();
        CacheFileOwnership ownership = new CacheFileOwnership(count);
        // A cached pool lets a stalled provider call keep its own thread without blocking queued items.
        // At most MAX_ACTIVE_LOADS items are in flight at once; a timed out item frees its slot.

        try {
            ensurePickerCacheDir(context);

            ExecutorCompletionService<ItemLoadOutcome> completion = new ExecutorCompletionService<>(executor);
            Map<Future<ItemLoadOutcome>, Integer> activeIndexes = new HashMap<>();
            // 0 until the worker starts; the item's budget starts when its worker starts running.
            AtomicLongArray deadlines = new AtomicLongArray(count);
            int nextIndex = 0;

            while (nextIndex < count || !activeIndexes.isEmpty()) {
                while (nextIndex < count && activeIndexes.size() < MAX_ACTIVE_LOADS) {
                    final int itemIndex = nextIndex++;
                    final Uri uri = uris.get(itemIndex);
                    Future<ItemLoadOutcome> future = completion.submit(
                        new Callable<ItemLoadOutcome>() {
                            @Override
                            public ItemLoadOutcome call() {
                                long deadline = SystemClock.elapsedRealtime() + timeout;
                                deadlines.set(itemIndex, deadline);
                                ItemLoadOutcome outcome = loadSingle(context, uri, itemIndex, readData, deadline);
                                if (outcome.localFile != null && !ownership.publish(itemIndex, outcome.localFile)) {
                                    // The collector already reported a timeout; the copy was deleted.
                                    return new ItemLoadOutcome(
                                        null,
                                        buildFailure(itemIndex, "", "timeout", "Timed out while loading the selected file"),
                                        null
                                    );
                                }
                                return outcome;
                            }
                        }
                    );
                    activeIndexes.put(future, itemIndex);
                }

                long earliestDeadline = Long.MAX_VALUE;
                boolean waitingForStart = false;
                for (int index : activeIndexes.values()) {
                    long deadline = deadlines.get(index);
                    if (deadline == 0) {
                        waitingForStart = true;
                    } else {
                        earliestDeadline = Math.min(earliestDeadline, deadline);
                    }
                }
                long now = SystemClock.elapsedRealtime();
                long waitMs = earliestDeadline == Long.MAX_VALUE ? timeout : Math.max(0, earliestDeadline - now);
                if (waitingForStart) {
                    // Re-check soon so a worker that starts late gets its deadline tracked.
                    waitMs = Math.min(waitMs, START_POLL_INTERVAL_MS);
                }
                Future<ItemLoadOutcome> done = completion.poll(waitMs, TimeUnit.MILLISECONDS);

                if (done != null) {
                    Integer index = activeIndexes.remove(done);
                    if (index == null) {
                        // A future cancelled after its timeout was already reported.
                        continue;
                    }
                    collectOutcome(done, index, filesByIndex, failures);
                    continue;
                }

                now = SystemClock.elapsedRealtime();
                Iterator<Map.Entry<Future<ItemLoadOutcome>, Integer>> iterator = activeIndexes.entrySet().iterator();
                while (iterator.hasNext()) {
                    Map.Entry<Future<ItemLoadOutcome>, Integer> entry = iterator.next();
                    int index = entry.getValue();
                    long deadline = deadlines.get(index);
                    if (deadline != 0 && now >= deadline) {
                        Future<ItemLoadOutcome> future = entry.getKey();
                        iterator.remove();
                        if (ownership.abandon(index) && future.cancel(true)) {
                            // The worker has not published a copy; if it finishes one later it deletes it.
                            failures.add(buildFailure(index, "", "timeout", "Timed out while loading the selected file"));
                        } else {
                            // The worker published its copy, or finished before the cancel; deliver its outcome.
                            collectOutcome(future, index, filesByIndex, failures);
                        }
                    }
                }
            }
        } catch (IOException e) {
            failures.clear();
            for (int index = 0; index < count; index++) {
                filesByIndex[index] = null;
                failures.add(buildFailure(index, "", "transient", e.getMessage()));
            }
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            for (int index = 0; index < count; index++) {
                if (filesByIndex[index] == null && !hasFailure(failures, index)) {
                    failures.add(buildFailure(index, "", "transient", "Interrupted while loading the selected file"));
                }
            }
        } finally {
            executor.shutdownNow();
            // Any copy that is not returned to the caller is deleted, whether its worker finished or not.
            for (int index = 0; index < count; index++) {
                if (filesByIndex[index] == null) {
                    ownership.discard(index);
                }
            }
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

    private static void collectOutcome(Future<ItemLoadOutcome> future, int index, JSObject[] filesByIndex, List<JSObject> failures)
        throws InterruptedException {
        try {
            ItemLoadOutcome outcome = future.get();
            if (outcome.file != null) {
                filesByIndex[index] = outcome.file;
            } else if (outcome.failure != null) {
                failures.add(outcome.failure);
            }
        } catch (CancellationException e) {
            failures.add(buildFailure(index, "", "timeout", "Timed out while loading the selected file"));
        } catch (ExecutionException e) {
            Throwable cause = e.getCause() != null ? e.getCause() : e;
            failures.add(buildFailure(index, "", classifyReason(cause), safeMessage(cause)));
        }
    }

    private static boolean hasFailure(List<JSObject> failures, int index) {
        for (JSObject failure : failures) {
            if (failure.optInt("index", -1) == index) {
                return true;
            }
        }
        return false;
    }

    private static final class ItemLoadOutcome {

        @Nullable
        final JSObject file;

        @Nullable
        final JSObject failure;

        @Nullable
        final File localFile;

        ItemLoadOutcome(@Nullable JSObject file, @Nullable JSObject failure, @Nullable File localFile) {
            this.file = file;
            this.failure = failure;
            this.localFile = localFile;
        }
    }

    private static ItemLoadOutcome loadSingle(Context context, Uri uri, int index, boolean readData, long deadline) {
        String displayName = queryDisplayName(context, uri);
        if (displayName == null || displayName.isEmpty()) {
            displayName = "file";
        }
        File localFile = null;

        try {
            checkDeadline(deadline);
            localFile = copyUriToCache(context, uri, displayName, deadline);
            JSObject file = buildFileInfo(context, localFile, displayName, readData, deadline, uri);
            checkDeadline(deadline);
            return new ItemLoadOutcome(file, null, localFile);
        } catch (TimeoutException e) {
            deleteQuietly(localFile);
            return new ItemLoadOutcome(null, buildFailure(index, displayName, "timeout", e.getMessage()), null);
        } catch (Exception e) {
            deleteQuietly(localFile);
            return new ItemLoadOutcome(null, buildFailure(index, displayName, classifyReason(e), safeMessage(e)), null);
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
            InputStream in = context.getContentResolver().openInputStream(uri);
            if (in == null) {
                // A null stream can mean the provider crashed, not that the file is gone.
                throw new IOException("Content provider returned no stream");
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

    static File uniqueCacheFile(File cacheDir, String displayName) {
        // The storage name is independent of the display name so long or unusual names never break the copy.
        // The display name is still returned in the result.
        String storageName = Long.toHexString(CACHE_NAME_RANDOM.nextLong()) + Long.toHexString(System.nanoTime());
        return new File(cacheDir, storageName + boundedExtension(displayName));
    }

    static String boundedExtension(@Nullable String displayName) {
        if (displayName == null) {
            return "";
        }
        int dot = displayName.lastIndexOf('.');
        if (dot < 0 || dot == displayName.length() - 1) {
            return "";
        }
        String extension = displayName.substring(dot + 1);
        if (extension.length() > MAX_CACHE_EXTENSION_LENGTH || !extension.matches("[A-Za-z0-9]+")) {
            return "";
        }
        return "." + extension.toLowerCase(Locale.ROOT);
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
            MediaMetadataRetriever retriever = new MediaMetadataRetriever();
            try {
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
            } catch (Exception ignored) {
                // metadata optional
            } finally {
                try {
                    retriever.release();
                } catch (Exception ignored) {
                    // release failures are not actionable
                }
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
