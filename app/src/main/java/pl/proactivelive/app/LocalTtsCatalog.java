package pl.proactivelive.app;

import android.content.Context;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.os.Handler;
import android.os.Looper;
import android.speech.tts.TextToSpeech;
import android.speech.tts.Voice;

import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;

/** Reads installed Android TTS engines and their currently available voices. */
final class LocalTtsCatalog {
    interface Callback {
        void onLoaded(List<String> entries);
    }

    private static final long ENGINE_INIT_TIMEOUT_MS = 5_000;

    private LocalTtsCatalog() { }

    static void load(Context context, Callback callback) {
        Context appContext = context.getApplicationContext();
        Handler main = new Handler(Looper.getMainLooper());
        List<String> entries = new ArrayList<>();
        AtomicReference<TextToSpeech> discoveryRef = new AtomicReference<>();
        try {
            TextToSpeech discovery = new TextToSpeech(appContext, status -> main.post(() -> {
                TextToSpeech source = discoveryRef.get();
                if (source == null) return;
                if (status != TextToSpeech.SUCCESS) {
                    source.shutdown();
                    callback.onLoaded(List.of());
                    return;
                }
                List<TextToSpeech.EngineInfo> engines;
                try {
                    engines = source.getEngines();
                } catch (RuntimeException error) {
                    source.shutdown();
                    callback.onLoaded(List.of());
                    return;
                }
                if (engines == null || engines.isEmpty()) {
                    source.shutdown();
                    callback.onLoaded(List.of());
                    return;
                }
                String defaultEngine = source.getDefaultEngine();
                queryEngine(appContext, main, source, engines, defaultEngine, 0, entries, callback);
            }));
            discoveryRef.set(discovery);
        } catch (RuntimeException error) {
            callback.onLoaded(List.of());
        }
    }

    private static void queryEngine(
            Context context,
            Handler main,
            TextToSpeech discovery,
            List<TextToSpeech.EngineInfo> engines,
            String defaultEngine,
            int index,
            List<String> entries,
            Callback callback) {
        if (index >= engines.size()) {
            discovery.shutdown();
            callback.onLoaded(List.copyOf(entries));
            return;
        }
        TextToSpeech.EngineInfo engineInfo = engines.get(index);
        String label = engineLabel(context, engineInfo.name);
        boolean isDefault = engineInfo.name.equals(defaultEngine);
        if (isDefault) {
            appendEngineVoices(context, discovery, label, true, entries);
            queryEngine(context, main, discovery, engines, defaultEngine, index + 1, entries, callback);
            return;
        }

        AtomicBoolean completed = new AtomicBoolean();
        AtomicReference<TextToSpeech> engineRef = new AtomicReference<>();
        Runnable timeout = () -> {
            if (!completed.compareAndSet(false, true)) return;
            TextToSpeech engine = engineRef.get();
            if (engine != null) engine.shutdown();
            entries.add(context.getString(R.string.local_tts_catalog_engine_unavailable, label));
            queryEngine(context, main, discovery, engines, defaultEngine, index + 1, entries, callback);
        };
        main.postDelayed(timeout, ENGINE_INIT_TIMEOUT_MS);
        try {
            TextToSpeech engine = new TextToSpeech(context, status -> main.post(() -> {
                if (!completed.compareAndSet(false, true)) {
                    TextToSpeech lateEngine = engineRef.get();
                    if (lateEngine != null) lateEngine.shutdown();
                    return;
                }
                main.removeCallbacks(timeout);
                TextToSpeech readyEngine = engineRef.get();
                if (readyEngine == null) {
                    entries.add(context.getString(R.string.local_tts_catalog_engine_unavailable, label));
                } else if (status == TextToSpeech.SUCCESS) {
                    appendEngineVoices(context, readyEngine, label, false, entries);
                    readyEngine.shutdown();
                } else {
                    readyEngine.shutdown();
                    entries.add(context.getString(R.string.local_tts_catalog_engine_unavailable, label));
                }
                queryEngine(context, main, discovery, engines, defaultEngine, index + 1, entries, callback);
            }), engineInfo.name);
            engineRef.set(engine);
        } catch (RuntimeException error) {
            if (completed.compareAndSet(false, true)) {
                main.removeCallbacks(timeout);
                entries.add(context.getString(R.string.local_tts_catalog_engine_unavailable, label));
                queryEngine(context, main, discovery, engines, defaultEngine, index + 1, entries, callback);
            }
        }
    }

    private static void appendEngineVoices(
            Context context, TextToSpeech engine, String label, boolean isDefault, List<String> entries) {
        String suffix = isDefault ? context.getString(R.string.local_tts_catalog_default_suffix) : "";
        entries.add(context.getString(R.string.local_tts_catalog_engine, label, suffix));
        try {
            Set<Voice> voices = engine.getVoices();
            if (voices == null || voices.isEmpty()) {
                entries.add(context.getString(R.string.local_tts_catalog_no_voices));
                return;
            }
            voices.stream()
                    .filter(voice -> voice != null && voice.getName() != null && voice.getLocale() != null)
                    .sorted(Comparator.comparing((Voice voice) -> voice.getLocale().getDisplayName(Locale.getDefault()))
                            .thenComparing(Voice::getName))
                    .forEach(voice -> entries.add(context.getString(
                            R.string.local_tts_catalog_voice,
                            voice.getLocale().getDisplayName(Locale.getDefault()),
                            voice.getName(),
                            context.getString(voice.isNetworkConnectionRequired()
                                    ? R.string.local_tts_catalog_online
                                    : R.string.local_tts_catalog_offline))));
        } catch (RuntimeException error) {
            entries.add(context.getString(R.string.local_tts_catalog_no_voices));
        }
    }

    private static String engineLabel(Context context, String packageName) {
        try {
            PackageManager manager = context.getPackageManager();
            ApplicationInfo info = manager.getApplicationInfo(packageName, 0);
            CharSequence label = manager.getApplicationLabel(info);
            if (label != null && !label.toString().isBlank()) return label.toString();
        } catch (PackageManager.NameNotFoundException | RuntimeException ignored) {
            // Some engines do not expose a user-facing package label.
        }
        return packageName;
    }
}
