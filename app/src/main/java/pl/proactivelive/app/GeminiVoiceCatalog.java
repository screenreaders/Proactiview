package pl.proactivelive.app;

import java.text.Collator;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/** Groups provider-supplied Gemini voices by their reported language. */
final class GeminiVoiceCatalog {
    record Voice(String id, String label, String languageTag) { }

    record LanguageGroup(String languageCode, String label, List<Voice> voices) {
        LanguageGroup {
            voices = List.copyOf(voices);
        }
    }

    private GeminiVoiceCatalog() { }

    static List<LanguageGroup> groupByLanguage(List<Voice> voices, Locale displayLocale) {
        if (voices == null || voices.isEmpty()) return List.of();
        Locale languageForLabels = displayLocale == null ? Locale.getDefault() : displayLocale;
        Collator order = Collator.getInstance(languageForLabels);
        Map<String, Map<String, Voice>> byLanguage = new LinkedHashMap<>();
        for (Voice voice : voices) {
            if (voice == null || voice.id() == null || voice.id().isBlank()
                    || voice.languageTag() == null || voice.languageTag().isBlank()) continue;
            Locale voiceLocale = Locale.forLanguageTag(voice.languageTag().replace('_', '-'));
            String language = voiceLocale.getLanguage();
            if (language.isBlank() || language.equalsIgnoreCase("und")) continue;
            String label = voice.label() == null || voice.label().isBlank() ? voice.id() : voice.label();
            byLanguage.computeIfAbsent(language.toLowerCase(Locale.ROOT), ignored -> new LinkedHashMap<>())
                    .putIfAbsent(voice.id(), new Voice(voice.id(), label, voice.languageTag()));
        }
        List<LanguageGroup> result = new ArrayList<>();
        byLanguage.forEach((language, entries) -> {
            List<Voice> languageVoices = new ArrayList<>(entries.values());
            languageVoices.sort(Comparator.comparing(Voice::label, order).thenComparing(Voice::id));
            String label = Locale.forLanguageTag(language).getDisplayLanguage(languageForLabels);
            if (label.isBlank()) label = language;
            result.add(new LanguageGroup(language, label, languageVoices));
        });
        result.sort(Comparator.comparing(LanguageGroup::label, order)
                .thenComparing(LanguageGroup::languageCode));
        return List.copyOf(result);
    }
}
