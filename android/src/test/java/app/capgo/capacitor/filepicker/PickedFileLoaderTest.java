package app.capgo.capacitor.filepicker;

import static org.junit.Assert.assertEquals;

import java.io.FileNotFoundException;
import java.io.IOException;
import org.junit.Test;

public class PickedFileLoaderTest {

    @Test
    public void classifyReason_mapsCommonErrors() {
        assertEquals("gone", PickedFileLoader.classifyReason(new FileNotFoundException()));
        assertEquals("denied", PickedFileLoader.classifyReason(new SecurityException()));
        assertEquals("transient", PickedFileLoader.classifyReason(new IOException()));
        assertEquals("transient", PickedFileLoader.classifyReason(new RuntimeException()));
    }
}
