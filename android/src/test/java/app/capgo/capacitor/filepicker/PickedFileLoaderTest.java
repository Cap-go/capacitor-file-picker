package app.capgo.capacitor.filepicker;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import android.content.Context;
import android.net.Uri;
import java.io.File;
import java.io.FileNotFoundException;
import java.io.FileOutputStream;
import java.io.IOException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;

@RunWith(RobolectricTestRunner.class)
public class PickedFileLoaderTest {

    @Test
    public void classifyReason_mapsCommonErrors() {
        assertEquals("gone", PickedFileLoader.classifyReason(new FileNotFoundException()));
        assertEquals("denied", PickedFileLoader.classifyReason(new SecurityException()));
        assertEquals("transient", PickedFileLoader.classifyReason(new IOException()));
        assertEquals("transient", PickedFileLoader.classifyReason(new RuntimeException()));
    }

    @Test
    public void loadAll_missingSource_reportsGone() throws Exception {
        Context context = RuntimeEnvironment.getApplication();
        Uri uri = Uri.fromFile(new File(context.getCacheDir(), "capgo_picker_missing_source.bin"));

        PickedFileLoader.LoadResult result = PickedFileLoader.loadAll(context, Collections.singletonList(uri), false, 5_000);

        assertTrue(result.files.length() == 0);
        assertEquals(1, result.failures.length());
        assertEquals("gone", result.failures.getJSONObject(0).getString("reason"));
    }

    @Test
    public void loadAll_unwritableCache_reportsTransient() throws Exception {
        Context context = RuntimeEnvironment.getApplication();
        File cacheRoot = context.getCacheDir();
        File pickerCache = new File(cacheRoot, "capgo_file_picker");
        if (pickerCache.exists()) {
            pickerCache.delete();
        }
        assertTrue(pickerCache.createNewFile());

        try {
            File source = File.createTempFile("picker-source", ".txt", cacheRoot);
            source.deleteOnExit();
            Uri uri = Uri.fromFile(source);

            PickedFileLoader.LoadResult result = PickedFileLoader.loadAll(context, Collections.singletonList(uri), false, 5_000);

            assertTrue(result.files.length() == 0);
            assertEquals(1, result.failures.length());
            assertEquals("transient", result.failures.getJSONObject(0).getString("reason"));
        } finally {
            if (pickerCache.isFile()) {
                pickerCache.delete();
            }
        }
    }

    @Test
    public void normalizeCopyTimeoutMs_capsAtTenMinutes() {
        assertEquals(180_000, PickedFileLoader.normalizeCopyTimeoutMs(0));
        assertEquals(600_000, PickedFileLoader.normalizeCopyTimeoutMs(900_000));
        assertEquals(120_000, PickedFileLoader.normalizeCopyTimeoutMs(120_000));
    }

    @Test
    public void loadAll_moreItemsThanActiveSlots_keepsEveryReadableItemInOrder() throws Exception {
        Context context = RuntimeEnvironment.getApplication();
        List<Uri> uris = new ArrayList<>();
        for (int index = 0; index < 9; index++) {
            File source = File.createTempFile("picker-order-" + index + "-", ".txt", context.getCacheDir());
            source.deleteOnExit();
            try (FileOutputStream out = new FileOutputStream(source)) {
                out.write(new byte[(index + 1) * 10]);
            }
            uris.add(Uri.fromFile(source));
        }

        PickedFileLoader.LoadResult result = PickedFileLoader.loadAll(context, uris, false, 30_000);

        assertEquals(0, result.failures.length());
        assertEquals(9, result.files.length());
        for (int index = 0; index < 9; index++) {
            assertEquals((index + 1) * 10L, result.files.getJSONObject(index).getLong("size"));
        }
    }

    @Test
    public void loadAll_lateWorkerStart_doesNotTimeOutBeforeCopyStarts() throws Exception {
        Context context = RuntimeEnvironment.getApplication();
        File source = File.createTempFile("picker-late-start", ".txt", context.getCacheDir());
        source.deleteOnExit();
        try (FileOutputStream out = new FileOutputStream(source)) {
            out.write(new byte[42]);
        }
        // Each worker waits well past the copy timeout before it starts running the item.
        ExecutorService lateStartExecutor = Executors.newCachedThreadPool((runnable) -> {
            Thread thread = new Thread(() -> {
                try {
                    Thread.sleep(600);
                } catch (InterruptedException e) {
                    Thread.currentThread().interrupt();
                    return;
                }
                runnable.run();
            });
            thread.setDaemon(true);
            return thread;
        });

        PickedFileLoader.LoadResult result = PickedFileLoader.loadAll(
            context,
            Collections.singletonList(Uri.fromFile(source)),
            false,
            200,
            lateStartExecutor
        );

        assertEquals(0, result.failures.length());
        assertEquals(1, result.files.length());
        assertEquals(42L, result.files.getJSONObject(0).getLong("size"));
    }

    @Test
    public void uniqueCacheFile_ignoresLongDisplayNames() {
        File cacheDir = new File("/tmp");
        StringBuilder longName = new StringBuilder();
        for (int index = 0; index < 400; index++) {
            longName.append('a');
        }
        longName.append(".pdf");

        File file = PickedFileLoader.uniqueCacheFile(cacheDir, longName.toString());

        assertTrue(file.getName().length() < 64);
        assertTrue(file.getName().endsWith(".pdf"));
    }

    @Test
    public void boundedExtension_dropsUnsafeOrLongExtensions() {
        assertEquals(".jpg", PickedFileLoader.boundedExtension("Photo.JPG"));
        assertEquals("", PickedFileLoader.boundedExtension("noextension"));
        assertEquals("", PickedFileLoader.boundedExtension("trailing."));
        assertEquals("", PickedFileLoader.boundedExtension("archive.verylongextension"));
        assertEquals("", PickedFileLoader.boundedExtension("weird.p/df"));
        assertEquals("", PickedFileLoader.boundedExtension(null));
    }

    @Test
    public void cacheFileOwnership_abandonBeforePublish_workerDeletesCopy() throws Exception {
        File copy = File.createTempFile("picker-owned", ".bin");
        copy.deleteOnExit();
        PickedFileLoader.CacheFileOwnership ownership = new PickedFileLoader.CacheFileOwnership(1);

        assertTrue(ownership.abandon(0));
        assertFalse(ownership.publish(0, copy));
        assertFalse(copy.exists());
    }

    @Test
    public void cacheFileOwnership_publishBeforeAbandon_collectorMustCollect() throws Exception {
        File copy = File.createTempFile("picker-owned", ".bin");
        copy.deleteOnExit();
        PickedFileLoader.CacheFileOwnership ownership = new PickedFileLoader.CacheFileOwnership(1);

        assertTrue(ownership.publish(0, copy));
        assertFalse(ownership.abandon(0));
        assertTrue(copy.exists());
    }

    @Test
    public void cacheFileOwnership_discardUndeliveredPublishedCopy_deletesIt() throws Exception {
        File copy = File.createTempFile("picker-owned", ".bin");
        copy.deleteOnExit();
        PickedFileLoader.CacheFileOwnership ownership = new PickedFileLoader.CacheFileOwnership(2);

        assertTrue(ownership.publish(0, copy));
        ownership.discard(0);
        ownership.discard(1);

        assertFalse(copy.exists());
        assertFalse(ownership.publish(1, copy));
    }

    @Test
    public void loadAll_successfulItems_leaveOnlyReturnedCopiesInCache() throws Exception {
        Context context = RuntimeEnvironment.getApplication();
        File pickerCache = new File(context.getCacheDir(), "capgo_file_picker");
        File[] before = pickerCache.listFiles();
        int beforeCount = before == null ? 0 : before.length;
        File source = File.createTempFile("picker-owned-source", ".txt", context.getCacheDir());
        source.deleteOnExit();
        try (FileOutputStream out = new FileOutputStream(source)) {
            out.write(new byte[16]);
        }

        PickedFileLoader.LoadResult result = PickedFileLoader.loadAll(
            context,
            Collections.singletonList(Uri.fromFile(source)),
            false,
            30_000
        );

        assertEquals(1, result.files.length());
        File[] after = pickerCache.listFiles();
        assertEquals(beforeCount + 1, after == null ? 0 : after.length);
        for (File file : after) {
            file.deleteOnExit();
        }
    }
}
