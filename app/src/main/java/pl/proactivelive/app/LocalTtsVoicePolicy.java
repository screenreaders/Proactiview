package pl.proactivelive.app;

import java.util.Comparator;
import java.util.List;
import java.util.Locale;

/** Selects a matching system voice that does not require network synthesis. */
final class LocalTtsVoicePolicy {
    record VoiceCandidate(String name, Locale locale, boolean requiresNetwork, int quality, int latency) { }

    private LocalTtsVoicePolicy() { }

    static VoiceCandidate selectOfflineVoice(List<VoiceCandidate> voices, Locale requestedLocale) {
        return selectOfflineVoice(voices, requestedLocale, null);
    }

    static VoiceCandidate selectOfflineVoice(List<VoiceCandidate> voices, Locale requestedLocale,
                                             String preferredName) {
        if (voices == null || requestedLocale == null || requestedLocale.getLanguage().isEmpty()) return null;
        String requestedTag = requestedLocale.toLanguageTag();
        return voices.stream()
                .filter(voice -> voice != null && voice.name() != null && voice.locale() != null)
                .filter(voice -> !voice.requiresNetwork())
                .filter(voice -> requestedLocale.getLanguage().equalsIgnoreCase(voice.locale().getLanguage()))
                .max(Comparator
                        .comparing((VoiceCandidate voice) -> preferredName != null
                                && preferredName.equals(voice.name()))
                        .thenComparing((VoiceCandidate voice) ->
                                requestedTag.equalsIgnoreCase(voice.locale().toLanguageTag()))
                        .thenComparingInt(VoiceCandidate::quality)
                        .thenComparingInt(voice -> -voice.latency()))
                .orElse(null);
    }

    static VoiceCandidate selectExactOfflineVoice(List<VoiceCandidate> voices, String languageTag,
                                                  String voiceName) {
        if (voices == null || blank(languageTag) || blank(voiceName)) return null;
        Locale requestedLocale = Locale.forLanguageTag(languageTag);
        if (requestedLocale.getLanguage().isEmpty()) return null;
        return voices.stream()
                .filter(voice -> voice != null && voice.name() != null && voice.locale() != null)
                .filter(voice -> !voice.requiresNetwork())
                .filter(voice -> voiceName.equals(voice.name()))
                .filter(voice -> languageTag.equalsIgnoreCase(voice.locale().toLanguageTag()))
                .findFirst()
                .orElse(null);
    }

    private static boolean blank(String value) {
        return value == null || value.isBlank();
    }
}
