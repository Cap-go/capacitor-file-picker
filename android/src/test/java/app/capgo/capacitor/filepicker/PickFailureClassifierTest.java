package app.capgo.capacitor.filepicker;

import static org.junit.Assert.assertEquals;

import java.io.FileNotFoundException;
import java.io.IOException;
import java.util.concurrent.TimeoutException;
import org.junit.Test;

public class PickFailureClassifierTest {

    @Test
    public void classifyFileNotFoundAsGone() {
        assertEquals("gone", PickFailureClassifier.classifyReason(new FileNotFoundException("missing")));
    }

    @Test
    public void classifySecurityAsDenied() {
        assertEquals("denied", PickFailureClassifier.classifyReason(new SecurityException("blocked")));
    }

    @Test
    public void classifyTimeout() {
        assertEquals("timeout", PickFailureClassifier.classifyReason(new TimeoutException("slow")));
    }

    @Test
    public void classifyIoAsTransient() {
        assertEquals("transient", PickFailureClassifier.classifyReason(new IOException("network")));
    }

    @Test
    public void classifyUnknownAsTransient() {
        assertEquals("transient", PickFailureClassifier.classifyReason(new RuntimeException("other")));
    }
}
