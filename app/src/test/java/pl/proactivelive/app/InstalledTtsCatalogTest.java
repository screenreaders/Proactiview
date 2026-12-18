package pl.proactivelive.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import java.util.List;
import org.junit.Test;

public final class InstalledTtsCatalogTest {
    @Test
    public void groupsOnlyInstalledVoicesByLanguageAndOmitsEmptyEngines() {
        List<InstalledTtsCatalog.EngineEntry> result = InstalledTtsCatalog.groupInstalled(List.of(
                new InstalledTtsCatalog.EngineCandidate("engine.z", "Zulu", false, List.of(
                        new InstalledTtsCatalog.VoiceCandidate("English B", "en-US", "English (United States)", true, false),
                        new InstalledTtsCatalog.VoiceCandidate("English cloud", "en-US", "English (United States)", false, true),
                        new InstalledTtsCatalog.VoiceCandidate("English online", "en-US", "English (United States)", true, true),
                        new InstalledTtsCatalog.VoiceCandidate("Polish A", "pl-PL", "Polski", true, false))),
                new InstalledTtsCatalog.EngineCandidate("engine.a", "Alpha", true, List.of(
                        new InstalledTtsCatalog.VoiceCandidate("not installed", "fr-FR", "French", false, true))),
                new InstalledTtsCatalog.EngineCandidate("engine.empty", "Empty", false, List.of())));

        assertEquals(1, result.size());
        assertEquals("engine.z", result.get(0).packageName());
        assertEquals(2, result.get(0).languages().size());
        assertEquals("English (United States)", result.get(0).languages().get(0).label());
        assertEquals(List.of("English B"), result.get(0).languages().get(0).voices().stream()
                .map(InstalledTtsCatalog.VoiceEntry::name).toList());
    }

    @Test
    public void placesDefaultEngineFirstAndSortsVoiceNames() {
        List<InstalledTtsCatalog.EngineEntry> result = InstalledTtsCatalog.groupInstalled(List.of(
                new InstalledTtsCatalog.EngineCandidate("engine.z", "Zulu", false, List.of(
                        new InstalledTtsCatalog.VoiceCandidate("Voice Z", "en", "English", true, false))),
                new InstalledTtsCatalog.EngineCandidate("engine.a", "Alpha", true, List.of(
                        new InstalledTtsCatalog.VoiceCandidate("Voice Z", "en", "English", true, false),
                        new InstalledTtsCatalog.VoiceCandidate("Voice A", "en", "English", true, false)))));

        assertEquals("engine.a", result.get(0).packageName());
        assertTrue(result.get(0).defaultEngine());
        assertEquals(List.of("Voice A", "Voice Z"), result.get(0).languages().get(0).voices().stream()
                .map(InstalledTtsCatalog.VoiceEntry::name).toList());
        assertFalse(result.get(1).defaultEngine());
    }

    @Test
    public void diagnosticCountsOnlyQueuedMediaAndKeepsTestsSeparate() {
        MediaDiagnostics.Snapshot data = MediaDiagnostics.empty();
        data = MediaDiagnostics.recordQueued(data, "image/jpeg", 1200);
        data = MediaDiagnostics.recordQueued(data, "audio/pcm;rate=16000", 640);
        data = MediaDiagnostics.recordQueued(data, "text/plain", 400);
        data = MediaDiagnostics.recordLocalTest(data, true, true, 1200);

        assertEquals(1, data.cameraFrames());
        assertEquals(1200, data.cameraBytes());
        assertEquals(1, data.audioChunks());
        assertEquals(640, data.audioBytes());
        assertTrue(data.cameraTestRan());
        assertTrue(data.cameraTestOk());
        assertFalse(data.audioTestRan());
    }
}
