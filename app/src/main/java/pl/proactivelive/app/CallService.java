package pl.proactivelive.app;

import android.Manifest;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.media.projection.MediaProjection;
import android.media.projection.MediaProjectionManager;
import android.os.Binder;
import android.os.Build;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;

import java.util.List;

public final class CallService extends Service implements ActiveCall.Listener {
    private static final String CHANNEL = "live_conversation";
    private static final String END_ACTION = "pl.proactivelive.app.END_CONVERSATION";
    private static final String HISTORY_RECORDING_PREFERENCE = "history_recording_enabled";
    private static final String PHONE_CAMERA_QUALITY_PREFERENCE = "phone_camera_frame_quality";
    private static final String META_CAMERA_QUALITY_PREFERENCE = "meta_camera_frame_quality";
    private static final int NOTIFICATION = 1;

    final class Connection extends Binder {
        CallService service() { return CallService.this; }
    }

    private final Handler main = new Handler(Looper.getMainLooper());
    private final Object historyWriteLock = new Object();
    private long historyRecordingGeneration;
    private ActiveCall call;
    private final Runnable saveTranscript = () -> {
        synchronized (historyWriteLock) {
            saveScheduled = false;
            persist(this.call);
        }
    };
    private ActiveCall.Listener observer;
    private ShakeGesture shake;
    private boolean saveScheduled;
    private boolean projecting;
    private android.content.SharedPreferences preferences;

    @Override
    public void onCreate() {
        super.onCreate();
        preferences = new ApiKeyStore(this).preferences();
        shake = new ShakeGesture(this, () -> {
            if (call != null) call.toggleMediaPause();
        });
    }

    @Override
    public IBinder onBind(Intent intent) {
        return new Connection();
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        if (intent != null && END_ACTION.equals(intent.getAction())) {
            if (call == null) stopSelf(startId);
            else endCall(R.string.call_ended);
        }
        return START_NOT_STICKY;
    }

    ActiveCall attach(ActiveCall.Listener listener) {
        observer = listener;
        return call;
    }

    void detach(ActiveCall.Listener listener) {
        if (observer == listener) observer = null;
    }

    ActiveCall begin(List<String> keys, String liveModelId, String instruction, String greeting, String voice, CameraFrameQuality phoneCameraQuality,
                     CameraFrameQuality metaCameraQuality, boolean localTts,
                     LocalTtsVoiceSelection localTtsVoiceSelection, VoicePlaybackSettings playbackSettings,
                     boolean echoProtection,
                     HistoryStore.Conversation conversation, List<HistoryStore.Entry> entries) {
        if (call != null) return call;
        boolean microphone = hasPermission(Manifest.permission.RECORD_AUDIO);
        boolean camera = hasPermission(Manifest.permission.CAMERA);
        try {
            // The bound activity calls this while visible, before opening the microphone or camera.
            startForegroundService(new Intent(this, CallService.class));
            promote(microphone, false, false);
        } catch (IllegalStateException | SecurityException unavailable) {
            stopSelf();
            return null;
        }
        call = new ActiveCall(this, ((ProactiviewApp) getApplication()).captures, liveModelId, instruction, greeting, voice,
                phoneCameraQuality, metaCameraQuality, localTts, localTtsVoiceSelection, playbackSettings,
                echoProtection, microphone, camera, conversation, entries, this);
        call.start(keys);
        return call;
    }

    boolean startProjection(int code, Intent consent, int width, int height, int density, boolean screenshot) {
        if (call == null || call.ownsProjection()
                || !(screenshot ? call.canCaptureScreenshot() : call.canShareScreen())) return false;
        MediaProjection projection = null;
        try {
            projecting = true;
            if (!refreshMediaTypes()) return false;
            projection = getSystemService(MediaProjectionManager.class).getMediaProjection(code, consent);
            if (projection == null) return false;
            return screenshot ? call.startScreenshot(projection, width, height, density)
                    : call.startScreenSharing(projection, width, height, density);
        } catch (RuntimeException unavailable) {
            if (projection != null) projection.stop();
            return false;
        } finally {
            if (!call.ownsProjection()) onScreenSharingStopped();
        }
    }

    @Override
    public boolean requestScreenshotConsent() {
        return observer != null && observer.requestScreenshotConsent();
    }

    @Override
    public boolean requestPhoneCameraPermission() {
        return observer != null && observer.requestPhoneCameraPermission();
    }

    @Override
    public void onCameraSourceChanged() {
        if (call != null) refreshMediaTypes();
        onStateChanged();
    }

    @Override
    public void onScreenSharingStopped() {
        if (!projecting) return;
        projecting = false;
        if (call != null) refreshMediaTypes();
    }

    private boolean hasPermission(String permission) {
        return checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED;
    }

    private boolean usesMetaConnectedDevice() {
        boolean available = ((ProactiviewApp) getApplication()).wearables().isAvailable();
        boolean bluetoothPermission = Build.VERSION.SDK_INT < Build.VERSION_CODES.S
                || hasPermission(Manifest.permission.BLUETOOTH_CONNECT);
        boolean selected = call != null && call.isUsingMetaCamera();
        return CallForegroundServiceTypes.shouldUseMetaConnectedDevice(
                Build.VERSION.SDK_INT, available, bluetoothPermission, selected);
    }

    boolean refreshMediaTypes() {
        if (call == null) return false;
        try {
            promote(hasPermission(Manifest.permission.RECORD_AUDIO),
                    call.isUsingPhoneCamera(), usesMetaConnectedDevice());
            return true;
        } catch (IllegalStateException | SecurityException unavailable) {
            return false;
        }
    }

    // Shared with standard (min API 26); older Android versions use the two-argument overload.
    @android.annotation.SuppressLint("ObsoleteSdkInt")
    private void promote(boolean microphone, boolean camera, boolean connectedDevice) {
        NotificationManager notifications = getSystemService(NotificationManager.class);
        notifications.createNotificationChannel(new NotificationChannel(CHANNEL,
                getText(R.string.call_heading), NotificationManager.IMPORTANCE_LOW));
        int flags = PendingIntent.FLAG_IMMUTABLE;
        PendingIntent open = PendingIntent.getActivity(this, 0, new Intent(this, MainActivity.class)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP), flags);
        PendingIntent end = PendingIntent.getService(this, 0,
                new Intent(this, CallService.class).setAction(END_ACTION), flags);
        Notification notification = new Notification.Builder(this, CHANNEL)
                .setSmallIcon(R.drawable.ic_call_notification)
                .setContentTitle(getText(R.string.app_name))
                .setContentText(getText(R.string.call_background_notification))
                .setContentIntent(open)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setCategory(Notification.CATEGORY_SERVICE)
                .setVisibility(Notification.VISIBILITY_PRIVATE)
                .addAction(new Notification.Action.Builder(null, getText(R.string.call_end), end).build())
                .build();
        if (Build.VERSION.SDK_INT >= 29) {
            int types = CallForegroundServiceTypes.forApi(
                    Build.VERSION.SDK_INT, microphone, camera, projecting, connectedDevice);
            startForeground(NOTIFICATION, notification, types);
        } else {
            startForeground(NOTIFICATION, notification);
        }
    }

    boolean enableShake(ShakeGesture.Sensitivity sensitivity) {
        return shake.start(sensitivity);
    }

    @Override
    public void onStateChanged() {
        if (observer != null) observer.onStateChanged();
    }

    @Override
    public void onMediaNotice(int message) {
        if (observer != null) observer.onMediaNotice(message);
    }

    @Override
    public void onTranscriptChanged() {
        if (!saveScheduled) {
            saveScheduled = true;
            main.postDelayed(saveTranscript, 650);
        }
        if (observer != null) observer.onTranscriptChanged();
    }

    void setHistoryRecordingEnabled(boolean enabled) {
        synchronized (historyWriteLock) {
            if (!HistoryRecordingPolicy.discardPendingChanges(enabled)) return;
            historyRecordingGeneration++;
            main.removeCallbacks(saveTranscript);
            saveScheduled = false;
            if (call != null) call.discardPendingHistoryChanges();
        }
    }

    private void persist(ActiveCall source) {
        if (source == null) return;
        long scheduledGeneration;
        synchronized (historyWriteLock) {
            scheduledGeneration = historyRecordingGeneration;
        }
        boolean enabled = preferences.getBoolean(
                HISTORY_RECORDING_PREFERENCE, HistoryRecordingPolicy.enabledByDefault());
        if (!HistoryRecordingPolicy.persistConversation(enabled)) {
            source.discardPendingHistoryChanges();
            return;
        }
        List<HistoryStore.Entry> changes = source.takeChanges();
        if (changes.isEmpty()) return;
        ProactiviewApp app = (ProactiviewApp) getApplication();
        app.storage.execute(() -> {
            synchronized (historyWriteLock) {
                boolean recordingEnabled = preferences.getBoolean(
                        HISTORY_RECORDING_PREFERENCE, HistoryRecordingPolicy.enabledByDefault());
                if (!HistoryRecordingPolicy.canPersistQueuedChanges(
                        recordingEnabled, scheduledGeneration, historyRecordingGeneration)) return;
                try {
                    app.history.save(source.id, source.startedAt, changes);
                } catch (RuntimeException error) {
                    main.post(() -> {
                        if (observer != null && (call == null || call == source)) {
                            observer.onMediaNotice(R.string.history_error);
                        }
                    });
                }
            }
        });
    }

    @Override
    public void onCallEnded(int status) {
        endCall(status);
    }

    void endCall(int status) {
        if (closeCall()) {
            stopForeground(STOP_FOREGROUND_REMOVE);
            stopSelf();
            if (observer != null) observer.onCallEnded(status);
        }
    }

    private boolean closeCall() {
        if (call == null) return false;
        shake.stop();
        main.removeCallbacks(saveTranscript);
        saveScheduled = false;
        ActiveCall finished = call;
        call = null;
        finished.close();
        persist(finished);
        return true;
    }

    @Override
    public void onDestroy() {
        observer = null;
        closeCall();
        super.onDestroy();
    }
}
