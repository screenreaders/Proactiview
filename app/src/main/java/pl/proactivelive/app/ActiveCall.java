package pl.proactivelive.app;

import android.content.Context;
import android.media.projection.MediaProjection;
import android.Manifest;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;

import java.io.IOException;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Locale;
import java.util.UUID;
import java.util.concurrent.ExecutorService;
import java.util.function.Consumer;

final class ActiveCall implements GeminiLive.Listener {
    private static final String HISTORY_RECORDING_PREFERENCE = "history_recording_enabled";
    enum MediaState { OFF, STARTING, ON, ERROR }

    private static final int MAX_PENDING_LOCAL_TTS_AUDIO_BYTES = 512 * 1024;

    private record MediaBeforePause(boolean microphone, boolean camera, boolean flashlight) {}
    private record PendingScreenshot(String name, boolean userNamed, Consumer<CallPhoto.Result> complete) {}

    enum LightResult {
        APPLIED(0, null),
        UNAVAILABLE(R.string.light_unavailable, "The light is missing, busy, or unavailable on this device");

        final int message;
        final String error;

        LightResult(int message, String error) {
            this.message = message;
            this.error = error;
        }
    }

    public interface Listener {
        void onStateChanged();
        void onMediaNotice(int message);
        void onTranscriptChanged();
        void onCallEnded(int status);
        default void onScreenSharingStopped() { }
        default boolean requestScreenshotConsent() { return false; }
        default boolean requestWearableCameraPermission() { return false; }
        default boolean requestPhoneCameraPermission() { return false; }
        default void onCameraSourceChanged() { }
    }

    final String id;
    final String sessionId = UUID.randomUUID().toString();
    final long startedAt;
    private final Context context;
    private final ExecutorService storage;
    private final Listener listener;
    private final ApiKeyStore apiKeyStore;
    private final android.content.SharedPreferences preferences;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final GeminiLive gemini;
    private final CallSounds sounds;
    private final PhoneFlashlight flashlight;
    private final boolean echoProtection;
    private final CameraFrameQuality phoneCameraQuality;
    private final CameraFrameQuality metaCameraQuality;
    private final boolean localTtsEnabled;
    private final LocalTtsVoiceSelection localTtsVoiceSelection;
    private final VoicePlaybackSettings localTtsPlaybackSettings;
    private final List<HistoryStore.Entry> transcript;
    private final Map<Integer, HistoryStore.Entry> changes = new LinkedHashMap<>();
    private final StringBuilder userText = new StringBuilder();
    private final StringBuilder geminiText = new StringBuilder();
    private int userPosition = -1;
    private int geminiPosition = -1;

    MediaState microphoneState;
    MediaState cameraState;
    boolean frontCamera;
    int status = R.string.call_connecting;
    private boolean connected;
    private boolean wasConnected;
    private boolean closed;
    private boolean playbackReady;
    private boolean microphoneStreaming;
    private boolean connectionCuePlayed;
    private boolean microphoneEnableCue;
    private boolean cameraEnableCue;
    private int microphoneToken;
    private int cameraToken;
    private CallAudio.Microphone microphone;
    private CallAudio.Speaker speaker;
    private volatile LocalTranscriptSpeaker localSpeaker;
    private final Object localTtsAudioLock = new Object();
    private final ArrayDeque<byte[]> pendingLocalTtsAudio = new ArrayDeque<>();
    private int pendingLocalTtsAudioBytes;
    private volatile boolean localTtsResolved;
    private volatile boolean localTtsReady;
    private volatile boolean localTtsFallback;
    private volatile boolean localTtsSuppressUntilUserTurn;
    private CommunicationAudio audioRoute;
    private CameraFeed camera;
    private volatile byte[] latestWearableJpeg;
    private boolean wearableCameraInUse;
    private boolean phoneCameraInUse;
    private boolean wearableAvailabilityKnown;
    private boolean wearableDeviceConnected;
    private ScreenFeed screenFeed;
    private ScreenFeed screenshotFeed;
    private PendingScreenshot pendingScreenshot;
    private volatile int screenGeneration;
    private volatile int screenToken;
    private List<String> apiKeys = List.of();
    private String apiKey;
    private MediaBeforePause paused;
    private boolean composingMessage;
    private boolean restoreFlashlight;
    private boolean startupLightAllowed = true;
    private boolean savingPhoto;

    ActiveCall(Context context, ExecutorService storage, String liveModelId,
               String instruction, String greeting, String voiceName,
               CameraFrameQuality phoneCameraQuality, CameraFrameQuality metaCameraQuality,
               boolean localTtsEnabled, LocalTtsVoiceSelection localTtsVoiceSelection,
               VoicePlaybackSettings localTtsPlaybackSettings, boolean echoProtection,
               boolean microphoneAllowed, boolean cameraAllowed, HistoryStore.Conversation conversation,
               List<HistoryStore.Entry> history, Listener listener) {
        this.context = context;
        this.storage = storage;
        this.listener = listener;
        this.apiKeyStore = new ApiKeyStore(context);
        this.preferences = apiKeyStore.preferences();
        this.echoProtection = echoProtection;
        this.phoneCameraQuality = phoneCameraQuality == null ? CameraFrameQuality.DEFAULT : phoneCameraQuality;
        this.metaCameraQuality = metaCameraQuality == null ? CameraFrameQuality.DEFAULT : metaCameraQuality;
        this.localTtsEnabled = localTtsEnabled;
        this.localTtsVoiceSelection = localTtsVoiceSelection;
        this.localTtsPlaybackSettings = localTtsPlaybackSettings;
        localTtsResolved = !localTtsEnabled;
        id = conversation == null ? UUID.randomUUID().toString() : conversation.id();
        startedAt = conversation == null ? System.currentTimeMillis() : conversation.startedAt();
        transcript = new ArrayList<>(history);
        microphoneState = microphoneAllowed ? MediaState.STARTING : MediaState.OFF;
        cameraState = cameraAllowed ? MediaState.STARTING : MediaState.OFF;
        gemini = new GeminiLive(liveModelId, instruction, greeting, voiceName, history, this);
        sounds = CallSounds.get(context);
        flashlight = new PhoneFlashlight(context, main, listener::onStateChanged);
    }

    void start(List<String> keys) {
        apiKeys = GeminiAPIKeyFileParser.normalize(keys);
        apiKey = apiKeys.get(0);
        MediaDiagnostics.beginLiveCall(preferences);
        if (localTtsEnabled && localSpeaker == null) {
            Locale language = Locale.forLanguageTag(context.getString(R.string.prompt_language));
            localSpeaker = new LocalTranscriptSpeaker(context, language, localTtsVoiceSelection,
                    localTtsPlaybackSettings, new LocalTranscriptSpeaker.Listener() {
                @Override public void onAvailable() { main.post(ActiveCall.this::localTtsAvailable); }
                @Override public void onUnavailable() { main.post(ActiveCall.this::localTtsUnavailable); }
            });
        }
        gemini.start(apiKeys);
    }

    void start(String key) {
        start(List.of(key));
    }

    boolean wantsMicrophone() {
        return microphoneState == MediaState.STARTING || microphoneState == MediaState.ON;
    }

    boolean wantsCamera() {
        return cameraState == MediaState.STARTING || cameraState == MediaState.ON;
    }

    boolean isUsingPhoneCamera() { return phoneCameraInUse; }

    boolean isUsingMetaCamera() { return wearableCameraInUse; }

    void setMicrophone(boolean enabled) {
        if (isMediaPaused()) return;
        stopMicrophone();
        microphoneState = enabled ? MediaState.STARTING : MediaState.OFF;
        microphoneEnableCue = enabled;
        if (enabled && connected) startMicrophone();
        if (!enabled) sounds.play(CallSounds.Cue.DISABLE);
        listener.onStateChanged();
    }

    void setCamera(boolean enabled) {
        if (isMediaPaused()) return;
        if (enabled) stopScreenSharing(false);
        stopCamera();
        cameraState = enabled ? MediaState.STARTING : MediaState.OFF;
        cameraEnableCue = enabled;
        if (enabled && connected) startCamera();
        if (!enabled) restoreLight();
        if (!enabled) sounds.play(CallSounds.Cue.DISABLE);
        listener.onStateChanged();
    }

    boolean isMediaPaused() {
        return paused != null;
    }

    void setComposingMessage(boolean composing) {
        if (closed || composingMessage == composing) return;
        composingMessage = composing;
        if (composing) {
            cancelScreenshot("The user is composing a message");
            if (wantsCamera()) {
                restoreFlashlight |= camera != null && camera.lightOn();
                stopCamera();
                cameraState = MediaState.STARTING;
            }
        } else if (connected && wantsCamera() && camera == null) {
            restoreFlashlight |= flashlightOn();
            startCamera();
        }
        updateScreenPause();
        listener.onStateChanged();
    }

    boolean sendText(String message) {
        if (closed || !connected || !gemini.sendText(message)) return false;
        userText.setLength(0);
        userPosition = -1;
        onTranscript(false, message);
        userText.setLength(0);
        userPosition = -1;
        return true;
    }

    void toggleMediaPause() {
        if (closed) return;
        if (isMediaPaused()) {
            resumeInputs();
            return;
        }
        paused = new MediaBeforePause(wantsMicrophone(), wantsCamera(), flashlightOn() || restoreFlashlight);
        cancelScreenshot("The call inputs were paused");
        restoreFlashlight = false;
        GeminiLive.MediaTokens tokens = gemini.pauseInputs();
        microphoneToken = tokens.microphone();
        cameraToken = tokens.camera();
        updateScreenPause();
        microphoneState = MediaState.OFF;
        cameraState = MediaState.OFF;
        microphoneEnableCue = false;
        cameraEnableCue = false;
        releaseMicrophone();
        releaseCamera();
        boolean lightsOff = flashlight.turnOff();
        sounds.play(CallSounds.Cue.SHAKE_OFF);
        listener.onStateChanged();
        listener.onMediaNotice(lightsOff ? R.string.call_media_paused : R.string.call_pause_light_error);
    }

    private void resumeInputs() {
        MediaBeforePause previous = paused;
        paused = null;
        microphoneState = previous.microphone() ? MediaState.STARTING : MediaState.OFF;
        cameraState = previous.camera() ? MediaState.STARTING : MediaState.OFF;
        restoreFlashlight = previous.flashlight();
        sounds.play(CallSounds.Cue.SHAKE_ON);
        listener.onMediaNotice(R.string.call_media_resumed);
        if (connected && wantsMicrophone()) startMicrophone();
        if (connected && wantsCamera()) startCamera();
        updateScreenPause();
        if (!wantsCamera()) restoreLight();
        listener.onStateChanged();
    }

    private void restoreLight() {
        if (restoreFlashlight && setFlashlight(true, false) != LightResult.APPLIED) {
            listener.onMediaNotice(R.string.light_unavailable);
        }
    }

    boolean flashlightOn() {
        return (camera != null && camera.lightOn()) || (!flashlightUsesCamera() && flashlight.isOn());
    }

    private boolean flashlightUsesCamera() {
        return camera != null && camera.usesCamera(flashlight.cameraId);
    }

    LightResult setFlashlight(boolean enabled) {
        startupLightAllowed = false;
        return setFlashlight(enabled, true);
    }

    private LightResult setFlashlight(boolean enabled, boolean cue) {
        if (closed || isMediaPaused()) return LightResult.UNAVAILABLE;
        boolean previous = flashlightOn();
        restoreFlashlight = false;
        boolean applied;
        if (!enabled) {
            boolean cameraOff = camera == null || !camera.lightOn() || camera.setLight(false);
            boolean flashlightOff = flashlightUsesCamera() || flashlight.turnOff();
            applied = cameraOff && flashlightOff;
        } else if (previous) {
            return LightResult.APPLIED;
        } else if (cameraState == MediaState.ON && camera != null && camera.canSetLight()) {
            applied = camera.setLight(true);
        } else {
            applied = !flashlightUsesCamera() && flashlight.setEnabled(true);
        }
        if (cue && previous != flashlightOn()) {
            sounds.play(flashlightOn() ? CallSounds.Cue.ENABLE : CallSounds.Cue.DISABLE);
        }
        listener.onStateChanged();
        return applied ? LightResult.APPLIED : LightResult.UNAVAILABLE;
    }

    @Override
    public String onLightRequested(boolean enabled) {
        if (!connected || !microphoneStreaming) return "Live voice input is paused or unavailable";
        return setFlashlight(enabled).error;
    }

    @Override
    public void onCaptureRequested(boolean screenshot, String name, boolean userNamed, Consumer<CallPhoto.Result> complete) {
        if (!canEndByVoice() || composingMessage) {
            complete.accept(CallPhoto.Result.failed("Live capture is paused or unavailable"));
            return;
        }
        if (screenshot && screenFeed == null) {
            if (pendingScreenshot != null || savingPhoto) {
                complete.accept(CallPhoto.Result.failed("An image is already being captured"));
                return;
            }
            pendingScreenshot = new PendingScreenshot(name, userNamed, complete);
            if (!listener.requestScreenshotConsent()) cancelScreenshot("Open Proactiview to allow screen capture");
            return;
        }
        captureImage(screenshot, name, userNamed, complete);
    }

    @Override
    public void onCaptureCancelled() {
        cancelScreenshot("The capture request was cancelled");
    }

    boolean canTakePhoto() {
        return !closed && connected && !composingMessage && cameraState == MediaState.ON && !savingPhoto;
    }

    void takePhoto() {
        captureImage(false, null, false, result -> {
            if (result.error() != null) listener.onMediaNotice(R.string.call_photo_failed);
        });
    }

    private void captureImage(boolean screenshot, String name, boolean userNamed, Consumer<CallPhoto.Result> complete) {
        if (savingPhoto) {
            complete.accept(CallPhoto.Result.failed("A photo is already being saved"));
            return;
        }
        byte[] screen = screenshot && connected && !isMediaPaused() && screenFeed != null ? screenFeed.latest() : null;
        byte[] frame = screenshot ? screen : canTakePhoto()
                ? wearableCameraInUse ? latestWearableJpeg : camera != null ? camera.photoFrame() : null
                : null;
        if (frame == null) {
            complete.accept(CallPhoto.Result.failed(screenshot ? "Start screen sharing before taking a screenshot"
                    : "The active camera has no fresh frame"));
            return;
        }
        saveCapture(frame, screenshot, name, userNamed, complete);
    }

    // Shared with standard (min API 26); this legacy permission path is needed there.
    @android.annotation.SuppressLint("ObsoleteSdkInt")
    private void saveCapture(byte[] frame, boolean screenshot, String name, boolean userNamed, Consumer<CallPhoto.Result> complete) {
        var preferences = new ApiKeyStore(context).preferences();
        String folder = preferences.getString(CallPhoto.FOLDER_PREFERENCE, "");
        boolean friendly = preferences.getBoolean(CallPhoto.FRIENDLY_PREFERENCE, true);
        boolean dateInName = preferences.getBoolean(CallPhoto.DATE_PREFERENCE, true);
        if (folder.isEmpty() && Build.VERSION.SDK_INT <= 28 && context.checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE)
                != PackageManager.PERMISSION_GRANTED) {
            complete.accept(CallPhoto.Result.failed("Storage permission is required to save photos on this device"));
            return;
        }
        savingPhoto = true;
        Instant capturedAt = Instant.now();
        String fallback = context.getString(screenshot ? R.string.capture_screen_kind : R.string.capture_photo_kind);
        String language = context.getResources().getConfiguration().getLocales().get(0).toLanguageTag();
        String key = apiKey;
        listener.onStateChanged();
        storage.execute(() -> {
            String title = friendly || userNamed ? name : null;
            if (friendly && CallPhoto.cleanName(title, "").isEmpty()) {
                title = CallPhoto.suggestName(key, language, frame);
                if (CallPhoto.cleanName(title, "").isEmpty()) title = fallback;
            }
            CallPhoto.Result result = CallPhoto.save(context, folder, frame, screenshot, title, dateInName, capturedAt);
            main.post(() -> {
                savingPhoto = false;
                if (result.error() == null) sounds.play(CallSounds.Cue.PHOTO);
                if (closed) return;
                listener.onStateChanged();
                if (result.error() == null) listener.onMediaNotice(R.string.capture_saved);
                complete.accept(result);
            });
        });
    }

    boolean canShareScreen() { return !closed && connected && !isMediaPaused() && !composingMessage && pendingScreenshot == null; }

    boolean canCaptureScreenshot() { return canEndByVoice() && pendingScreenshot != null && !isMediaPaused() && !composingMessage; }

    boolean isSharingScreen() { return screenFeed != null; }

    boolean ownsProjection() { return screenFeed != null || screenshotFeed != null; }

    boolean startScreenshot(MediaProjection projection, int width, int height, int density) {
        PendingScreenshot request = pendingScreenshot;
        if (request == null) return false;
        ScreenFeed source = new ScreenFeed(context, projection, density,
                jpeg -> main.post(() -> completeScreenshot(request, jpeg)),
                () -> cancelScreenshot("Android stopped the screen capture"));
        screenshotFeed = source;
        try {
            source.start(width, height);
            main.postDelayed(() -> {
                if (pendingScreenshot == request) cancelScreenshot("The screen did not return an image");
            }, 6000);
            return true;
        } catch (RuntimeException unavailable) {
            cancelScreenshot("The screen capture could not start");
            return false;
        }
    }

    private void completeScreenshot(PendingScreenshot request, byte[] jpeg) {
        if (pendingScreenshot != request || closed) return;
        pendingScreenshot = null;
        releaseScreenshotFeed();
        if (savingPhoto) request.complete().accept(CallPhoto.Result.failed("An image is already being saved"));
        else saveCapture(jpeg, true, request.name(), request.userNamed(), request.complete());
    }

    void cancelScreenshot(String message) {
        PendingScreenshot request = pendingScreenshot;
        pendingScreenshot = null;
        releaseScreenshotFeed();
        if (request != null && !closed) request.complete().accept(CallPhoto.Result.failed(message));
    }

    private void releaseScreenshotFeed() {
        if (screenshotFeed == null) return;
        screenshotFeed.close();
        screenshotFeed = null;
        listener.onScreenSharingStopped();
    }

    boolean startScreenSharing(MediaProjection projection, int width, int height, int density) {
        int generation = ++screenGeneration;
        ScreenFeed source = new ScreenFeed(context, projection, density, jpeg -> {
            if (screenGeneration == generation) gemini.video(screenToken, jpeg);
        }, () -> stopScreenSharing(true));
        try {
            source.start(width, height);
        } catch (RuntimeException unavailable) {
            source.close();
            return false;
        }
        stopCamera();
        cameraState = MediaState.OFF;
        restoreLight();
        screenToken = gemini.replaceCamera();
        screenFeed = source;
        sounds.play(CallSounds.Cue.ENABLE);
        listener.onStateChanged();
        return true;
    }

    private void updateScreenPause() {
        if (screenFeed == null) return;
        boolean suspend = isMediaPaused() || composingMessage;
        if (!suspend) screenToken = gemini.replaceCamera();
        try { screenFeed.setPaused(suspend); }
        catch (RuntimeException error) { stopScreenSharing(false); }
    }

    void stopScreenSharing(boolean cue) {
        if (screenFeed == null) return;
        ++screenGeneration;
        gemini.replaceCamera();
        ScreenFeed source = screenFeed;
        screenFeed = null;
        source.close();
        if (cue) sounds.play(CallSounds.Cue.DISABLE);
        listener.onScreenSharingStopped();
        if (!closed) listener.onStateChanged();
    }

    void setFrontCamera(boolean front) {
        if (frontCamera == front || isMediaPaused()) return;
        frontCamera = front;
        if (wantsCamera() || cameraState == MediaState.ERROR) {
            stopCamera();
            cameraState = MediaState.STARTING;
            cameraEnableCue = true;
            if (connected) startCamera();
        } else {
            sounds.play(CallSounds.Cue.ENABLE);
        }
        listener.onStateChanged();
    }

    private void startMicrophone() {
        int token = microphoneToken = gemini.replaceMicrophone();
        CallAudio.Speaker playback = speaker;
        microphone = new CallAudio.Microphone(context, (pcm, length) ->
                (!echoProtection || (!playback.mayEcho() && (localSpeaker == null || !localSpeaker.mayEcho())))
                        && gemini.audio(token, pcm, length),
                () -> main.post(() -> {
                    if (closed || token != microphoneToken) return;
                    microphoneState = MediaState.ON;
                    if (microphoneEnableCue) sounds.play(CallSounds.Cue.ENABLE);
                    microphoneEnableCue = false;
                    listener.onStateChanged();
                }),
                () -> main.post(() -> {
                    if (closed || token != microphoneToken) return;
                    microphoneStreaming = true;
                    playConnectionCueWhenReady();
                }),
                () -> main.post(() -> {
                    if (closed || token != microphoneToken) return;
                    stopMicrophone();
                    microphoneState = MediaState.ERROR;
                    microphoneEnableCue = false;
                    listener.onStateChanged();
                }));
        microphone.start();
    }

    private void stopMicrophone() {
        microphoneToken = gemini.replaceMicrophone();
        releaseMicrophone();
    }

    private void releaseMicrophone() {
        microphoneStreaming = false;
        if (microphone != null) {
            microphone.close();
            microphone = null;
        }
    }

    private void startCamera() {
        if (composingMessage) return;
        flashlight.releaseForCamera();
        ProactiviewApp app = (ProactiviewApp) context.getApplicationContext();
        boolean automaticSelection = app.wearables().isAvailable()
                && new ApiKeyStore(context).preferences().getBoolean(
                        WearablesIntegration.AUTO_CAMERA_SOURCE_PREFERENCE, true);
        CameraSourcePolicy.Source source = CameraSourcePolicy.preferredSource(
                automaticSelection, wearableAvailabilityKnown, wearableDeviceConnected);
        if (source == CameraSourcePolicy.Source.WAITING) {
            int token = cameraToken = gemini.replaceCamera();
            boolean monitoring = app.wearables().startDeviceMonitoring(
                    available -> main.post(() -> onWearableAvailabilityChanged(available)));
            if (!monitoring) {
                wearableAvailabilityKnown = true;
                wearableDeviceConnected = false;
                startPhoneCamera(token);
            }
            return;
        }
        if (!automaticSelection) {
            app.wearables().stopDeviceMonitoring();
            wearableAvailabilityKnown = false;
            wearableDeviceConnected = false;
        }
        int token = cameraToken = gemini.replaceCamera();
        if (source == CameraSourcePolicy.Source.META) {
            startMetaCamera(app, token);
        } else {
            startPhoneCamera(token);
        }
    }

    private void onWearableAvailabilityChanged(boolean connectedDevice) {
        if (closed) return;
        boolean changed = !wearableAvailabilityKnown || wearableDeviceConnected != connectedDevice;
        wearableAvailabilityKnown = true;
        wearableDeviceConnected = connectedDevice;
        if (changed) applyPreferredCameraSource();
    }

    private void applyPreferredCameraSource() {
        if (closed || !connected || cameraState == MediaState.OFF || isMediaPaused() || composingMessage) return;
        ProactiviewApp app = (ProactiviewApp) context.getApplicationContext();
        boolean automaticSelection = app.wearables().isAvailable()
                && new ApiKeyStore(context).preferences().getBoolean(
                        WearablesIntegration.AUTO_CAMERA_SOURCE_PREFERENCE, true);
        CameraSourcePolicy.Source source = CameraSourcePolicy.preferredSource(
                automaticSelection, wearableAvailabilityKnown, wearableDeviceConnected);
        if (source == CameraSourcePolicy.Source.WAITING
                || (source == CameraSourcePolicy.Source.META && wearableCameraInUse)
                || (source == CameraSourcePolicy.Source.PHONE && phoneCameraInUse)) return;
        stopCamera();
        cameraState = MediaState.STARTING;
        startCamera();
        listener.onStateChanged();
    }

    private void startMetaCamera(ProactiviewApp app, int token) {
        setCameraSource(false, true);
        latestWearableJpeg = null;
        Runnable unavailable = () -> {
            if (closed || token != cameraToken) return;
            stopCamera();
            cameraState = MediaState.ERROR;
            cameraEnableCue = false;
            restoreLight();
            listener.onStateChanged();
        };
        app.wearables().startCamera(new WearablesIntegration.Listener() {
            @Override public void onStreamingStarted() {
                main.post(() -> {
                    if (closed || token != cameraToken) return;
                    cameraState = MediaState.ON;
                    if (cameraEnableCue) sounds.play(CallSounds.Cue.ENABLE);
                    cameraEnableCue = false;
                    listener.onStateChanged();
                });
            }
            @Override public void onFrame(byte[] jpeg, int width, int height, long presentationTimeUs) {
                if (closed || token != cameraToken) return;
                latestWearableJpeg = jpeg;
                gemini.video(token, jpeg);
            }
            @Override public void onCameraPermissionRequired() {
                main.post(() -> {
                    if (closed || token != cameraToken) return;
                    if (!listener.requestWearableCameraPermission()) unavailable.run();
                });
            }
            @Override public void onError(String message) {
                main.post(() -> {
                    if (closed || token != cameraToken) return;
                    stopCamera();
                    cameraState = MediaState.ERROR;
                    cameraEnableCue = false;
                    listener.onMediaNotice(R.string.camera_error);
                    listener.onStateChanged();
                });
            }
        }, metaCameraQuality);
    }

    private void startPhoneCamera(int token) {
        if (context.checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            if (!listener.requestPhoneCameraPermission()) {
                cameraState = MediaState.ERROR;
                cameraEnableCue = false;
                listener.onMediaNotice(R.string.permission_camera);
            }
            listener.onStateChanged();
            return;
        }
        setCameraSource(true, false);
        Runnable unavailable = () -> {
            if (closed || token != cameraToken) return;
            stopCamera();
            cameraState = MediaState.ERROR;
            cameraEnableCue = false;
            restoreLight();
            listener.onStateChanged();
        };
        Runnable initiallyDark = startupLightAllowed && !frontCamera ? () -> {
            if (startupLightAllowed && connected && !closed && token == cameraToken && cameraState == MediaState.ON) {
                setFlashlight(true);
            }
        } : null;
        camera = new CameraFeed(context, frontCamera, phoneCameraQuality, jpeg -> gemini.video(token, jpeg), () -> {
            if (closed || token != cameraToken) return;
            cameraState = MediaState.ON;
            if (cameraEnableCue) sounds.play(CallSounds.Cue.ENABLE);
            cameraEnableCue = false;
            restoreLight();
            listener.onStateChanged();
        }, unavailable, initiallyDark);
        camera.start();
        main.postDelayed(() -> {
            if (cameraState == MediaState.STARTING) unavailable.run();
        }, 8000);
    }

    private void setCameraSource(boolean phone, boolean meta) {
        if (phoneCameraInUse == phone && wearableCameraInUse == meta) return;
        phoneCameraInUse = phone;
        wearableCameraInUse = meta;
        if (!meta) latestWearableJpeg = null;
        listener.onCameraSourceChanged();
    }

    void retryCameraAfterWearablePermission() {
        if (closed || !connected || !wantsCamera() || !wearableCameraInUse) return;
        releaseCamera();
        cameraState = MediaState.STARTING;
        startCamera();
        listener.onStateChanged();
    }

    private void stopCamera() {
        cameraToken = gemini.replaceCamera();
        releaseCamera();
    }

    private void releaseCamera() {
        startupLightAllowed = false;
        boolean sourceChanged = phoneCameraInUse || wearableCameraInUse;
        if (wearableCameraInUse) {
            ((ProactiviewApp) context.getApplicationContext()).wearables().stopCamera();
        }
        phoneCameraInUse = false;
        wearableCameraInUse = false;
        latestWearableJpeg = null;
        if (camera != null) {
            camera.close();
            camera = null;
        }
        if (sourceChanged) listener.onCameraSourceChanged();
    }

    private void localTtsAvailable() {
        synchronized (localTtsAudioLock) {
            if (closed || localTtsFallback) return;
            localTtsResolved = true;
            localTtsReady = true;
            clearLocalTtsAudioLocked();
        }
    }

    private void localTtsUnavailable() {
        List<byte[]> buffered = new ArrayList<>();
        synchronized (localTtsAudioLock) {
            if (closed || localTtsFallback) return;
            localTtsFallback = true;
            localTtsResolved = true;
            localTtsReady = false;
            buffered.addAll(pendingLocalTtsAudio);
            clearLocalTtsAudioLocked();
            localSpeaker = null;
        }
        listener.onMediaNotice(R.string.local_tts_unavailable);
        buffered.forEach(this::playRemoteAudio);
    }

    private void playRemoteAudio(byte[] pcm) {
        if (speaker != null) speaker.play(pcm);
    }

    private void discardPendingLocalTtsAudio() {
        synchronized (localTtsAudioLock) {
            clearLocalTtsAudioLocked();
        }
    }

    private void clearLocalTtsAudioLocked() {
        pendingLocalTtsAudio.clear();
        pendingLocalTtsAudioBytes = 0;
    }

    private void fallbackToGeminiAudio(List<byte[]> buffered, LocalTranscriptSpeaker tts) {
        if (tts != null) tts.close();
        main.post(() -> {
            if (!closed) listener.onMediaNotice(R.string.local_tts_unavailable);
        });
        buffered.forEach(this::playRemoteAudio);
    }

    @Override
    public void onApiKeyAccepted(int index) {
        if (closed || index < 0 || index >= apiKeys.size()) return;
        String acceptedKey = apiKeys.get(index);
        List<String> callAPIKeys = apiKeys;
        apiKey = acceptedKey;
        if (index == 0) return;
        storage.execute(() -> {
            try {
                apiKeyStore.promoteIfUnchanged(callAPIKeys, acceptedKey);
            } catch (java.security.GeneralSecurityException | IOException | RuntimeException error) {
                main.post(() -> {
                    if (!closed) listener.onMediaNotice(R.string.settings_save_error);
                });
            }
        });
    }

    @Override
    public void onConnected() {
        connected = true;
        localTtsSuppressUntilUserTurn = false;
        status = R.string.call_connected;
        if (speaker == null) {
            audioRoute = new CommunicationAudio(context);
            speaker = new CallAudio.Speaker(() -> main.post(() -> {
                if (closed) return;
                playbackReady = true;
                playConnectionCueWhenReady();
            }), () -> main.post(() -> {
                if (!closed) listener.onCallEnded(R.string.call_audio_error);
            }));
        }
        wasConnected = true;
        if (microphone == null && wantsMicrophone()) startMicrophone();
        if (camera == null && wantsCamera()) startCamera();
        playConnectionCueWhenReady();
        listener.onStateChanged();
    }

    private void playConnectionCueWhenReady() {
        if (connected && playbackReady && microphoneStreaming && !connectionCuePlayed) {
            connectionCuePlayed = true;
            sounds.play(CallSounds.Cue.CONNECT);
        }
    }

    @Override
    public void onReconnecting() {
        connected = false;
        startupLightAllowed = false;
        cancelScreenshot("The live connection was interrupted");
        status = R.string.call_reconnecting;
        localTtsSuppressUntilUserTurn = true;
        discardPendingLocalTtsAudio();
        if (speaker != null) speaker.interrupt();
        if (localSpeaker != null) localSpeaker.interrupt();
        onTurnComplete();
        listener.onStateChanged();
    }

    @Override
    public void onAudio(byte[] pcm) {
        if (LocalTtsPlaybackPolicy.shouldPlayGeminiAudio(localTtsEnabled)) {
            playRemoteAudio(pcm);
            return;
        }
        boolean play = false;
        List<byte[]> overflowBuffer = null;
        LocalTranscriptSpeaker ttsToClose = null;
        synchronized (localTtsAudioLock) {
            if (closed) return;
            if (localTtsFallback || (localTtsResolved && !localTtsReady)) {
                play = true;
            } else if (localTtsReady) {
                return;
            } else {
                pendingLocalTtsAudio.addLast(pcm);
                pendingLocalTtsAudioBytes += pcm.length;
                if (pendingLocalTtsAudioBytes <= MAX_PENDING_LOCAL_TTS_AUDIO_BYTES) return;
                localTtsFallback = true;
                localTtsResolved = true;
                localTtsReady = false;
                overflowBuffer = new ArrayList<>(pendingLocalTtsAudio);
                clearLocalTtsAudioLocked();
                ttsToClose = localSpeaker;
                localSpeaker = null;
            }
        }
        if (play) playRemoteAudio(pcm);
        else if (overflowBuffer != null) fallbackToGeminiAudio(overflowBuffer, ttsToClose);
    }

    @Override
    public boolean canEndByVoice() {
        return connected && microphoneStreaming && !closed;
    }

    @Override
    public void onInterrupted() {
        localTtsSuppressUntilUserTurn = true;
        discardPendingLocalTtsAudio();
        if (speaker != null) speaker.interrupt();
        if (localSpeaker != null) localSpeaker.interrupt();
        onTurnComplete();
    }

    @Override
    public void onTranscript(boolean fromGemini, String text) {
        onTranscript(fromGemini, text, false);
    }

    @Override
    public void onTranscript(boolean fromGemini, String text, boolean interruptedTranscript) {
        if (!fromGemini && !interruptedTranscript) localTtsSuppressUntilUserTurn = false;
        StringBuilder builder = fromGemini ? geminiText : userText;
        builder.append(text);
        if (LocalTtsPlaybackPolicy.shouldSpeakTranscript(
                fromGemini, localTtsEnabled, interruptedTranscript || localTtsSuppressUntilUserTurn)
                && !text.trim().isEmpty()) {
            LocalTranscriptSpeaker tts = localSpeaker;
            if (tts != null && !localTtsFallback) tts.append(text);
        }
        String body = builder.toString().trim();
        if (body.isEmpty()) return;
        if (!HistoryRecordingPolicy.shouldRecord(preferences.getBoolean(HISTORY_RECORDING_PREFERENCE,
                HistoryRecordingPolicy.enabledByDefault()))) return;
        int position = fromGemini ? geminiPosition : userPosition;
        boolean newEntry = position == -1;
        if (newEntry) {
            position = transcript.size();
            if (fromGemini) geminiPosition = position;
            else userPosition = position;
        }
        int persistedPosition;
        if (newEntry) {
            persistedPosition = transcript.isEmpty() ? 0 : transcript.get(position - 1).position() + 1;
        } else {
            persistedPosition = transcript.get(position).position();
        }
        HistoryStore.Entry entry = new HistoryStore.Entry(persistedPosition, fromGemini, body);
        if (newEntry) transcript.add(entry);
        else transcript.set(position, entry);
        changes.put(persistedPosition, entry);
        listener.onTranscriptChanged();
    }

    @Override
    public void onTurnComplete() {
        if (localSpeaker != null) localSpeaker.finishTurn();
        userText.setLength(0);
        geminiText.setLength(0);
        userPosition = -1;
        geminiPosition = -1;
    }

    @Override
    public void onMediaQueued(String mimeType, int byteCount) {
        MediaDiagnostics.recordQueued(preferences, mimeType, byteCount);
    }

    @Override
    public void onEnded(int status) {
        MediaDiagnostics.flush(preferences);
        listener.onCallEnded(status);
    }

    List<HistoryStore.Entry> transcript() {
        return transcript;
    }

    List<HistoryStore.Entry> takeChanges() {
        List<HistoryStore.Entry> result = new ArrayList<>(changes.values());
        changes.clear();
        return result;
    }

    void discardPendingHistoryChanges() {
        changes.clear();
    }

    void close() {
        if (closed) return;
        closed = true;
        apiKey = null;
        apiKeys = List.of();
        MediaDiagnostics.flush(preferences);
        discardPendingLocalTtsAudio();
        main.removeCallbacksAndMessages(null);
        gemini.close();
        cancelScreenshot("The call ended");
        stopScreenSharing(false);
        stopMicrophone();
        stopCamera();
        ((ProactiviewApp) context.getApplicationContext()).wearables().stopDeviceMonitoring();
        flashlight.close();
        if (speaker != null) speaker.close();
        if (localSpeaker != null) localSpeaker.close();
        if (audioRoute != null) audioRoute.close();
        sounds.cancelPendingConnect();
        if (wasConnected) sounds.play(CallSounds.Cue.DISCONNECT);
    }
}
