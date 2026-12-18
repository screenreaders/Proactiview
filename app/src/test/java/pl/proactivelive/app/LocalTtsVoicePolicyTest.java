package pl.proactivelive.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;

import java.util.List;
import java.util.Locale;
import org.junit.Test;

public final class LocalTtsVoicePolicyTest {
    @Test
    public void selectsAnOfflineVoiceForTheConversationLanguage() {
        List<LocalTtsVoicePolicy.VoiceCandidate> voices = List.of(
                candidate("pl-online", "pl-PL", true, 500, 20),
                candidate("en-offline", "en-US", false, 500, 20),
                candidate("pl-offline", "pl-PL", false, 300, 40));

        LocalTtsVoicePolicy.VoiceCandidate selected = LocalTtsVoicePolicy.selectOfflineVoice(
                voices, Locale.forLanguageTag("pl-PL"));

        assertEquals("pl-offline", selected.name());
    }

    @Test
    public void doesNotSelectNetworkVoicesOrVoicesInAnotherLanguage() {
        List<LocalTtsVoicePolicy.VoiceCandidate> voices = List.of(
                candidate("pl-online", "pl-PL", true, 500, 20),
                candidate("en-offline", "en-US", false, 500, 20));

        assertNull(LocalTtsVoicePolicy.selectOfflineVoice(voices, Locale.forLanguageTag("pl-PL")));
    }

    @Test
    public void prefersHigherQualityOfflineVoiceAfterLocaleMatch() {
        List<LocalTtsVoicePolicy.VoiceCandidate> voices = List.of(
                candidate("pl-fast", "pl-PL", false, 200, 20),
                candidate("pl-quality", "pl-PL", false, 400, 80));

        assertEquals("pl-quality", LocalTtsVoicePolicy.selectOfflineVoice(
                voices, Locale.forLanguageTag("pl-PL")).name());
    }

    @Test
    public void preservesAnOfflineVoiceAlreadySelectedInAndroidSettings() {
        List<LocalTtsVoicePolicy.VoiceCandidate> voices = List.of(
                candidate("pl-system", "pl-PL", false, 200, 80),
                candidate("pl-best", "pl-PL", false, 500, 10));

        assertEquals("pl-system", LocalTtsVoicePolicy.selectOfflineVoice(
                voices, Locale.forLanguageTag("pl-PL"), "pl-system").name());
    }

    @Test
    public void selectsTheExactVoiceChosenInTheLocalCatalog() {
        List<LocalTtsVoicePolicy.VoiceCandidate> voices = List.of(
                candidate("pl-best", "pl-PL", false, 500, 10),
                candidate("pl-selected", "pl-PL", false, 200, 80));

        assertEquals("pl-selected", LocalTtsVoicePolicy.selectExactOfflineVoice(
                voices, "pl-PL", "pl-selected").name());
    }

    @Test
    public void doesNotSilentlySubstituteWhenTheChosenVoiceIsMissing() {
        List<LocalTtsVoicePolicy.VoiceCandidate> voices = List.of(
                candidate("pl-best", "pl-PL", false, 500, 10));

        assertNull(LocalTtsVoicePolicy.selectExactOfflineVoice(voices, "pl-PL", "pl-selected"));
    }

    @Test
    public void doesNotMatchTheSameVoiceIdentifierInAnotherLocale() {
        List<LocalTtsVoicePolicy.VoiceCandidate> voices = List.of(
                candidate("same-id", "en-GB", false, 500, 10));

        assertNull(LocalTtsVoicePolicy.selectExactOfflineVoice(voices, "en-US", "same-id"));
    }

    private static LocalTtsVoicePolicy.VoiceCandidate candidate(
            String name, String languageTag, boolean requiresNetwork, int quality, int latency) {
        return new LocalTtsVoicePolicy.VoiceCandidate(name, Locale.forLanguageTag(languageTag),
                requiresNetwork, quality, latency);
    }
}
