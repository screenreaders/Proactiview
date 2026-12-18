package pl.proactivelive.app;

import android.content.Context;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.os.Handler;
import android.os.Looper;
import android.speech.tts.TextToSpeech;
import android.speech.tts.Voice;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;

/** Reads installed Android TTS engines and only their installed voices. */
final class LocalTtsCatalog {
    interface Callback {
        void onLoaded(List<InstalledTtsCatalog.EngineEntry> engines);
    }

    private static final long ENGINE_INIT_TIMEOUT_MS = 5_000;

    private LocalTtsCatalog() { }

    static void load(Context context, Callback callback) {
        Context appContext = context.getApplicationContext();
        Handler main = new Handler(Looper.getMainLooper());
        List<InstalledTtsCatalog.EngineCandidate> candidates = new ArrayList<>();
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
                queryEngine(appContext, main, source, engines, defaultEngine, 0, candidates, callback);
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
            List<InstalledTtsCatalog.EngineCandidate> candidates,
            Callback callback) {
        if (index >= engines.size()) {
            discovery.shutdown();
            callback.onLoaded(InstalledTtsCatalog.groupInstalled(candidates));
            return;
        }
        TextToSpeech.EngineInfo engineInfo = engines.get(index);
        String label = engineLabel(context, engineInfo.name);
        boolean isDefault = engineInfo.name.equals(defaultEngine);
        if (isDefault) {
            appendEngineVoices(discovery, engineInfo.name, label, true, candidates);
            queryEngine(context, main, discovery, engines, defaultEngine, index + 1, candidates, callback);
            return;
        }

        AtomicBoolean completed = new AtomicBoolean();
        AtomicReference<TextToSpeech> engineRef = new AtomicReference<>();
        Runnable timeout = () -> {
            if (!completed.compareAndSet(false, true)) return;
            TextToSpeech engine = engineRef.get();
            if (engine != null) engine.shutdown();
            queryEngine(context, main, discovery, engines, defaultEngine, index + 1, candidates, callback);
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
                if (readyEngine != null) {
                    if (status == TextToSpeech.SUCCESS) {
                        appendEngineVoices(readyEngine, engineInfo.name, label, false, candidates);
                    }
                    readyEngine.shutdown();
                }
                queryEngine(context, main, discovery, engines, defaultEngine, index + 1, candidates, callback);
            }), engineInfo.name);
            engineRef.set(engine);
        } catch (RuntimeException error) {
            if (completed.compareAndSet(false, true)) {
                main.removeCallbacks(timeout);
                queryEngine(context, main, discovery, engines, defaultEngine, index + 1, candidates, callback);
            }
        }
    }

    private static void appendEngineVoices(TextToSpeech engine, String packageName, String label,
                                           boolean isDefault, List<InstalledTtsCatalog.EngineCandidate> candidates) {
        try {
            Set<Voice> voices = engine.getVoices();
            List<InstalledTtsCatalog.VoiceCandidate> installed = new ArrayList<>();
            if (voices != null) {
                for (Voice voice : voices) {
                    if (voice == null || voice.getName() == null || voice.getLocale() == null) continue;
                    Locale locale = voice.getLocale();
                    Set<String> features = voice.getFeatures();
                    boolean networkRequired = voice.isNetworkConnectionRequired();
                    boolean installedLocally = features != null
                            && !features.contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED)
                            && !networkRequired;
                    installed.add(new InstalledTtsCatalog.VoiceCandidate(voice.getName(), locale.toLanguageTag(),
                            locale.getDisplayName(Locale.getDefault()), installedLocally, networkRequired));
                }
            }
            candidates.add(new InstalledTtsCatalog.EngineCandidate(packageName, label, isDefault, installed));
        } catch (RuntimeException ignored) {
            // An installed engine that cannot enumerate its installed voices is omitted from this picker.
        }
    }

    private static String engineLabel(Context context, String packageName) {
        try {
            PackageManager manager = context.getPackageManager();
            ApplicationInfo info = manager.getApplicationInfo(packageName, 0);
            CharSequence label = manager.getApplicationLabel(info);
            if (label != null && !label.toString().isBlank()) return label.toString();
        } catch (PackageManager.NameNotFoundException | RuntimeException ignored) {
            // Some installed engines do not expose a user-facing package label.
        }
        return packageName;
    }
}
