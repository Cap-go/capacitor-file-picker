package app.capgo.capacitor.filepicker;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import android.content.Context;
import android.net.Uri;
import java.io.File;
import java.io.FileNotFoundException;
import java.io.IOException;
import java.util.Collections;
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
}
