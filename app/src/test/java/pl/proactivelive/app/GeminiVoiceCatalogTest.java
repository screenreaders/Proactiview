package pl.proactivelive.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import org.junit.Test;

public final class GeminiVoiceCatalogTest {
    @Test
    public void groupsTheRuntimeCatalogByLanguageAndSortsVoiceNames() {
        List<GeminiVoiceCatalog.Voice> voices = new ArrayList<>();
        for (int i = 62; i >= 0; i--) {
            voices.add(new GeminiVoiceCatalog.Voice("pl-" + i, String.format(Locale.ROOT, "Polski %02d", i), "pl-PL"));
        }
        voices.add(new GeminiVoiceCatalog.Voice("en-b", "English B", "en-US"));
        voices.add(new GeminiVoiceCatalog.Voice("en-a", "English A", "en-US"));

        List<GeminiVoiceCatalog.LanguageGroup> groups =
                GeminiVoiceCatalog.groupByLanguage(voices, Locale.forLanguageTag("pl-PL"));

        assertEquals(2, groups.size());
        assertEquals("en", groups.get(0).languageCode());
        assertEquals("pl", groups.get(1).languageCode());
        assertEquals(63, groups.get(1).voices().size());
        assertEquals("Polski 00", groups.get(1).voices().get(0).label());
        assertEquals("Polski 09", groups.get(1).voices().get(9).label());
        assertTrue(groups.get(1).label().toLowerCase(Locale.ROOT).contains("pol"));
    }

    @Test
    public void ignoresEntriesWithoutUsableLanguageOrIdAndReturnsImmutableGroups() {
        List<GeminiVoiceCatalog.LanguageGroup> groups = GeminiVoiceCatalog.groupByLanguage(List.of(
                new GeminiVoiceCatalog.Voice("ok", "Voice", "pl-PL"),
                new GeminiVoiceCatalog.Voice("", "No id", "pl-PL"),
                new GeminiVoiceCatalog.Voice("unknown", "Unknown", "und"),
                new GeminiVoiceCatalog.Voice("blank", "Blank", "")), Locale.ENGLISH);

        assertEquals(1, groups.size());
        assertEquals("pl", groups.get(0).languageCode());
        assertEquals(1, groups.get(0).voices().size());
    }

    @Test
    public void filtersOnlineVoicesToTheSelectedConversationLanguage() {
        List<GeminiVoices.Voice> voices = List.of(
                new GeminiVoices.Voice("en-voice", "English", "en-US"),
                new GeminiVoices.Voice("pl-voice", "Polski", "pl-PL"),
                new GeminiVoices.Voice("pl-alt", "Polski inny region", "pl-PL"),
                new GeminiVoices.Voice("ja-voice", "日本語", "ja-JP"));

        List<GeminiVoices.Voice> filtered = GeminiVoices.filterToLanguage(
                voices, Locale.forLanguageTag("pl-PL"));

        assertEquals(List.of("pl-voice", "pl-alt"), filtered.stream().map(GeminiVoices.Voice::id).toList());
    }
}
