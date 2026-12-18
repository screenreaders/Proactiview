package pl.proactivelive.app;

import android.content.Context;
import android.media.AudioAttributes;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.speech.tts.TextToSpeech;
import android.speech.tts.UtteranceProgressListener;
import android.speech.tts.Voice;

import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicLong;

/** Speaks Gemini's output transcript with a matching installed Android offline voice. */
final class LocalTranscriptSpeaker implements AutoCloseable {
    interface Listener {
        void onAvailable();
        void onUnavailable();
    }

    private static final long ECHO_TAIL_MS = 600;
    private static final long INIT_TIMEOUT_MS = 3_000;

    private final Handler main = new Handler(Looper.getMainLooper());
    private final Locale requestedLocale;
    private final LocalTtsVoiceSelection requestedVoice;
    private final VoicePlaybackSettings playbackSettings;
    private final Listener listener;
    private final TranscriptTextChunker chunker = new TranscriptTextChunker();
    private final ArrayDeque<String> queuedText = new ArrayDeque<>();
    private final Map<String, Long> utteranceEpochs = new ConcurrentHashMap<>();
    private final AtomicInteger pendingSpeech = new AtomicInteger();
    private final AtomicLong echoTailUntil = new AtomicLong();
    private volatile long epoch;
    private volatile boolean closed;
    private TextToSpeech engine;
    private boolean ready;
    private boolean unavailable;
    private boolean noticeSent;
    private int nextUtteranceId;
    private final Runnable initTimeout = () -> {
        if (!ready && !unavailable && !closed) markUnavailable();
    };

    LocalTranscriptSpeaker(Context context, Locale requestedLocale, LocalTtsVoiceSelection requestedVoice,
                           VoicePlaybackSettings playbackSettings, Listener listener) {
        this.requestedLocale = requestedLocale;
        this.requestedVoice = requestedVoice;
        this.playbackSettings = playbackSettings;
        this.listener = listener;
        main.post(() -> {
            if (closed) return;
            main.postDelayed(initTimeout, INIT_TIMEOUT_MS);
            try {
                engine = new TextToSpeech(context.getApplicationContext(), status ->
                        main.post(() -> initialize(status)),
                        requestedVoice == null ? null : requestedVoice.enginePackageName());
            } catch (RuntimeException error) {
                markUnavailable();
            }
        });
    }

    void append(String transcriptDelta) {
        if (transcriptDelta == null || transcriptDelta.isEmpty()) return;
        main.post(() -> {
            if (closed || unavailable) return;
            enqueue(chunker.append(transcriptDelta));
        });
    }

    void finishTurn() {
        main.post(() -> {
            if (closed || unavailable) return;
            enqueue(chunker.finishTurn());
        });
    }

    void interrupt() {
        main.post(this::stopAndClear);
    }

    boolean mayEcho() {
        return pendingSpeech.get() > 0 || SystemClock.elapsedRealtime() < echoTailUntil.get();
    }

    @Override
    public void close() {
        if (closed) return;
        closed = true;
        main.post(() -> {
            epoch++;
            main.removeCallbacks(initTimeout);
            clearPending();
            releaseEngine();
        });
    }

    private void initialize(int status) {
        main.removeCallbacks(initTimeout);
        if (closed) {
            releaseEngine();
            return;
        }
        if (status != TextToSpeech.SUCCESS || engine == null) {
            markUnavailable();
            return;
        }
        try {
            AudioAttributes attributes = new AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build();
            if (engine.setAudioAttributes(attributes) != TextToSpeech.SUCCESS) {
                markUnavailable();
                return;
            }

            Set<Voice> availableVoices = engine.getVoices();
            if (availableVoices == null || requestedLocale == null) {
                markUnavailable();
                return;
            }
            List<LocalTtsVoicePolicy.VoiceCandidate> candidates = new ArrayList<>();
            Map<String, Voice> voicesByIdentity = new HashMap<>();
            for (Voice voice : availableVoices) {
                if (voice == null || voice.getName() == null || voice.getLocale() == null) continue;
                boolean installedLocally = voice.getFeatures() != null
                        && !voice.getFeatures().contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED)
                        && !voice.isNetworkConnectionRequired();
                if (!installedLocally) continue;
                candidates.add(new LocalTtsVoicePolicy.VoiceCandidate(
                        voice.getName(), voice.getLocale(), voice.isNetworkConnectionRequired(),
                        voice.getQuality(), voice.getLatency()));
                voicesByIdentity.put(voiceKey(voice.getLocale().toLanguageTag(), voice.getName()), voice);
            }
            LocalTtsVoicePolicy.VoiceCandidate selected;
            if (requestedVoice == null) {
                Voice systemDefault = engine.getDefaultVoice();
                String preferredName = systemDefault == null ? null : systemDefault.getName();
                selected = LocalTtsVoicePolicy.selectOfflineVoice(candidates, requestedLocale, preferredName);
            } else {
                selected = LocalTtsVoicePolicy.selectExactOfflineVoice(
                        candidates, requestedVoice.languageTag(), requestedVoice.voiceName());
            }
            Voice selectedEngineVoice = selected == null ? null
                    : voicesByIdentity.get(voiceKey(selected.locale().toLanguageTag(), selected.name()));
            if (selectedEngineVoice == null || engine.setVoice(selectedEngineVoice) != TextToSpeech.SUCCESS) {
                markUnavailable();
                return;
            }
            if (engine.setSpeechRate(playbackSettings.speedRatio()) != TextToSpeech.SUCCESS) {
                markUnavailable();
                return;
            }
            if (engine.setOnUtteranceProgressListener(new ProgressListener()) != TextToSpeech.SUCCESS) {
                markUnavailable();
                return;
            }
            ready = true;
            listener.onAvailable();
            drainQueue();
        } catch (RuntimeException error) {
            markUnavailable();
        }
    }

    private static String voiceKey(String languageTag, String name) {
        return languageTag + "|" + name;
    }

    private void enqueue(List<String> chunks) {
        for (String chunk : chunks) {
            if (chunk.isEmpty()) continue;
            queuedText.addLast(chunk);
            pendingSpeech.incrementAndGet();
        }
        drainQueue();
    }

    private void drainQueue() {
        if (!ready || unavailable || closed || engine == null) return;
        while (!queuedText.isEmpty()) {
            String text = queuedText.removeFirst();
            String utteranceId = "proactiview-local-" + epoch + "-" + (++nextUtteranceId);
            utteranceEpochs.put(utteranceId, epoch);
            int result;
            try {
                Bundle parameters = new Bundle();
                parameters.putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, playbackSettings.volumeRatio());
                result = engine.speak(text, TextToSpeech.QUEUE_ADD, parameters, utteranceId);
            } catch (RuntimeException error) {
                markUnavailable();
                return;
            }
            if (result != TextToSpeech.SUCCESS) {
                utteranceEpochs.remove(utteranceId);
                markUnavailable();
                return;
            }
        }
    }

    private void stopAndClear() {
        if (closed) return;
        epoch++;
        chunker.clear();
        clearPending();
        if (engine != null && ready) {
            try {
                engine.stop();
            } catch (RuntimeException error) {
                markUnavailable();
            }
        }
        echoTailUntil.set(SystemClock.elapsedRealtime() + ECHO_TAIL_MS);
    }

    private void clearPending() {
        queuedText.clear();
        utteranceEpochs.clear();
        pendingSpeech.set(0);
    }

    private void onUtteranceFinished(String utteranceId) {
        Long utteranceEpoch = utteranceEpochs.remove(utteranceId);
        if (utteranceEpoch == null || utteranceEpoch != epoch || closed) return;
        int remaining = pendingSpeech.decrementAndGet();
        if (remaining <= 0) {
            pendingSpeech.set(0);
            echoTailUntil.set(SystemClock.elapsedRealtime() + ECHO_TAIL_MS);
        }
    }

    private void onUtteranceFailed(String utteranceId) {
        Long utteranceEpoch = utteranceEpochs.get(utteranceId);
        if (utteranceEpoch != null && utteranceEpoch == epoch && !closed) markUnavailable();
    }

    private void releaseEngine() {
        TextToSpeech current = engine;
        engine = null;
        ready = false;
        if (current == null) return;
        try {
            current.stop();
        } catch (RuntimeException ignored) {
            // Continue releasing the system TTS engine even if stop fails.
        }
        try {
            current.shutdown();
        } catch (RuntimeException ignored) {
            // The engine is already detached from this call.
        }
    }

    private void markUnavailable() {
        if (closed || unavailable) return;
        main.removeCallbacks(initTimeout);
        unavailable = true;
        ready = false;
        epoch++;
        chunker.clear();
        clearPending();
        releaseEngine();
        if (!noticeSent) {
            noticeSent = true;
            listener.onUnavailable();
        }
    }

    private final class ProgressListener extends UtteranceProgressListener {
        @Override public void onStart(String utteranceId) { }

        @Override public void onDone(String utteranceId) {
            main.post(() -> onUtteranceFinished(utteranceId));
        }

        @Override public void onError(String utteranceId) {
            main.post(() -> onUtteranceFailed(utteranceId));
        }

        @Override public void onError(String utteranceId, int errorCode) {
            main.post(() -> onUtteranceFailed(utteranceId));
        }

        @Override public void onStop(String utteranceId, boolean interrupted) {
            main.post(() -> onUtteranceFinished(utteranceId));
        }
    }
}
