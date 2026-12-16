package pl.proactivelive.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import java.time.Instant;

import org.junit.Test;

public final class ReleaseUpdaterTest {
    @Test
    public void disabledUpdateCheckReturnsWithoutAccessingContextOrCallback() {
        ReleaseUpdater.check(null, update -> {
            throw new AssertionError("An update callback must not run while updates are disabled.");
        });
    }

    @Test
    public void buildMetadataOnInstalledVersionDoesNotBlockNewerRelease() {
        assertTrue(ReleaseUpdater.isNewerRelease(
                "0.1.1", null, "0.1.0+build.4", 25, null, null));
    }

    @Test
    public void metaTestSuffixOnInstalledVersionDoesNotBlockNewerRelease() {
        assertTrue(ReleaseUpdater.isNewerRelease(
                "0.1.1", null, "0.1.0+build.4-meta-test", 25, null, null));
    }

    @Test
    public void increasingAndroidVersionCodeAllowsMigrationFromLegacyVersion() {
        assertTrue(ReleaseUpdater.isNewerRelease(
                "0.1.0", 25, "4.1", 24, null, null));
    }

    @Test
    public void nonIncreasingAndroidVersionCodeBlocksSemanticVersionUpgrade() {
        assertFalse(ReleaseUpdater.isNewerRelease(
                "4.2", 24, "4.1", 24, null, null));
    }

    @Test
    public void sameSemanticVersionCanAdvanceByAndroidVersionCode() {
        assertTrue(ReleaseUpdater.isNewerRelease(
                "0.1.0", 26, "0.1.0+build.4", 25, null, null));
    }

    @Test
    public void lowerSemanticVersionWithoutVersionCodeDoesNotMigrate() {
        assertFalse(ReleaseUpdater.isNewerRelease(
                "0.1.0", null, "4.1", 24, null, null));
    }

    @Test
    public void semanticVersionFallbackStillAcceptsHigherLegacyRelease() {
        assertTrue(ReleaseUpdater.isNewerRelease(
                "4.2", null, "4.1", 24, null, null));
    }

    @Test
    public void releaseVersionCodeParsesExactlyOnePositiveMarker() {
        assertEquals(Integer.valueOf(25), ReleaseUpdater.releaseVersionCode("Notes\nAndroid-Version-Code: 25\n"));
        assertNull(ReleaseUpdater.releaseVersionCode("Notes without Android metadata"));
    }

    @Test
    public void malformedOrDuplicateReleaseVersionCodeMarkerFailsClosed() {
        assertEquals(Integer.valueOf(-1), ReleaseUpdater.releaseVersionCode("Android-Version-Code: 0"));
        assertEquals(Integer.valueOf(-1), ReleaseUpdater.releaseVersionCode(
                "Android-Version-Code: 25\nAndroid-Version-Code: 26"));
    }

    @Test
    public void sameSemanticVersionNeedsNewerReleaseDateWithoutVersionCode() {
        assertTrue(ReleaseUpdater.isNewerRelease(
                "0.1.0", null, "0.1.0+build.4", 25,
                Instant.parse("2026-12-15T12:00:00Z"), Instant.parse("2026-12-14T12:00:00Z")));
    }
}
