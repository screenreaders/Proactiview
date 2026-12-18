package pl.proactivelive.app;

import java.util.ArrayList;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** Pure grouping and installed-voice filtering for the Android TTS picker. */
final class InstalledTtsCatalog {
    record VoiceCandidate(String name, String languageTag, String languageName,
                          boolean installed, boolean networkRequired) { }

    record EngineCandidate(String packageName, String label, boolean defaultEngine,
                           List<VoiceCandidate> voices) {
        EngineCandidate {
            voices = voices == null ? List.of() : List.copyOf(voices);
        }
    }

    record VoiceEntry(String name, boolean networkRequired) { }

    record LanguageEntry(String languageTag, String label, List<VoiceEntry> voices) {
        LanguageEntry {
            voices = List.copyOf(voices);
        }
    }

    record EngineEntry(String packageName, String label, boolean defaultEngine,
                       List<LanguageEntry> languages) {
        EngineEntry {
            languages = List.copyOf(languages);
        }
    }

    private InstalledTtsCatalog() { }

    static List<EngineEntry> groupInstalled(List<EngineCandidate> candidates) {
        if (candidates == null || candidates.isEmpty()) return List.of();
        List<EngineEntry> engines = new ArrayList<>();
        for (EngineCandidate candidate : candidates) {
            if (candidate == null || candidate.packageName() == null || candidate.packageName().isBlank()) continue;
            Map<String, List<VoiceEntry>> voicesByLanguage = new LinkedHashMap<>();
            Map<String, String> labelsByLanguage = new LinkedHashMap<>();
            for (VoiceCandidate voice : candidate.voices()) {
                if (voice == null || !voice.installed() || voice.networkRequired()
                        || blank(voice.name()) || blank(voice.languageTag())) continue;
                String language = blank(voice.languageName()) ? voice.languageTag() : voice.languageName();
                labelsByLanguage.putIfAbsent(voice.languageTag(), language);
                voicesByLanguage.computeIfAbsent(voice.languageTag(), ignored -> new ArrayList<>())
                        .add(new VoiceEntry(voice.name(), voice.networkRequired()));
            }
            if (voicesByLanguage.isEmpty()) continue;
            List<LanguageEntry> languages = new ArrayList<>();
            voicesByLanguage.forEach((tag, voices) -> {
                voices.sort(Comparator.comparing(VoiceEntry::name, String.CASE_INSENSITIVE_ORDER));
                languages.add(new LanguageEntry(tag, labelsByLanguage.get(tag), voices));
            });
            languages.sort(Comparator.comparing(LanguageEntry::label, String.CASE_INSENSITIVE_ORDER)
                    .thenComparing(LanguageEntry::languageTag));
            String label = blank(candidate.label()) ? candidate.packageName() : candidate.label();
            engines.add(new EngineEntry(candidate.packageName(), label, candidate.defaultEngine(), languages));
        }
        engines.sort(Comparator.comparing(EngineEntry::defaultEngine).reversed()
                .thenComparing(EngineEntry::label, String.CASE_INSENSITIVE_ORDER)
                .thenComparing(EngineEntry::packageName));
        return List.copyOf(engines);
    }

    private static boolean blank(String value) {
        return value == null || value.isBlank();
    }
}
