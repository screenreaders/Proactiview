package pl.screenreaders.metawearables

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.ImageFormat
import android.graphics.Rect
import android.graphics.YuvImage
import android.os.Build
import android.os.SystemClock
import com.meta.wearable.dat.camera.addCamera
import com.meta.wearable.dat.camera.types.StreamConfiguration
import com.meta.wearable.dat.core.Wearables
import com.meta.wearable.dat.core.selectors.AutoDeviceSelector
import com.meta.wearable.dat.core.session.DeviceSession
import com.meta.wearable.dat.core.session.DeviceSessionState
import com.meta.wearable.dat.core.types.LinkState
import com.meta.wearable.dat.core.types.Permission
import com.meta.wearable.dat.core.types.PermissionStatus
import com.meta.wearable.dat.core.voiceinvocations.VoiceInvocationsStream
import com.meta.wearable.dat.core.voiceinvocations.isVoiceInvocationsIntent
import com.meta.wearable.dat.core.voiceinvocations.startVoiceInvocationsStream
import com.meta.wearable.dat.core.voiceinvocations.types.SessionState as VoiceInvocationSessionState
import com.meta.wearable.dat.core.voiceinvocations.types.actions.LaunchApp
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.joinAll
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.withTimeoutOrNull

/** Reusable Android boundary over Meta Wearables DAT; contains no Proactiview dependencies. */
class MetaWearablesController(context: Context) : AutoCloseable {
    enum class State { IDLE, CONNECTING, STREAMING, STOPPING, STOPPED, ERROR }
    enum class RegistrationState { UNKNOWN, UNREGISTERED, REGISTERING, REGISTERED, UNREGISTERING }
    enum class DiagnosticResult {
        UNAVAILABLE,
        CONNECTION_UNKNOWN,
        APP_NOT_REGISTERED,
        GLASSES_NOT_CONNECTED,
        CAMERA_PERMISSION_REQUIRED,
        CAMERA_STREAM_OK,
        CAMERA_STREAM_FAILED,
        CAMERA_STREAM_TIMEOUT,
        CAMERA_STOP_FAILED,
        CAMERA_BUSY,
    }

    fun interface DiagnosticCallback {
        fun onComplete(result: DiagnosticResult)
    }

    interface Listener {
        fun onStateChanged(state: State)
        fun onFrame(jpeg: ByteArray, width: Int, height: Int, presentationTimeUs: Long)
        fun onCameraPermissionRequired()
        fun onError(message: String)
    }

    interface VoiceInvocationListener {
        fun onLaunchRequested(): Boolean
        fun onError()
    }

    companion object {
        private const val FRAME_INTERVAL_MS = 1_000L
        private const val SESSION_START_TIMEOUT_MS = 30_000L
        private const val CAMERA_STOP_TIMEOUT_MS = 5_000L
        private const val DIAGNOSTIC_CONNECTION_TIMEOUT_MS = 5_000L
        private const val DIAGNOSTIC_FRAME_TIMEOUT_MS = 15_000L
        private val initialized = AtomicBoolean(false)
    }

    private val appContext = context.applicationContext
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    @Volatile private var listener: Listener? = null
    @Volatile private var state = State.IDLE
    private var streamJob: Job? = null
    private var deviceMonitorJob: Job? = null
    private var registrationJob: Job? = null
    private var registrationMonitorGeneration = 0L
    @Volatile private var registrationListener: ((RegistrationState) -> Unit)? = null
    private var session: DeviceSession? = null
    private var camera: java.io.Closeable? = null
    private var voiceInvocationStream: VoiceInvocationsStream? = null
    private var voiceInvocationJob: Job? = null
    @Volatile private var voiceInvocationListener: VoiceInvocationListener? = null
    private var voiceInvocationErrorReported = false
    @Volatile private var diagnosticInProgress = false
    private var lastFrameAt = 0L
    private val deviceAvailabilityListeners = DeviceAvailabilityListeners()
    @Volatile private var deviceAvailabilityKnown = false
    @Volatile private var connectedDeviceAvailable = false

    /** Initializes DAT once per process. Call after Android Bluetooth permissions are granted. */
    fun initialize(): Boolean {
        if (initialized.get()) return true
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            appContext.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED
        ) {
            notifyError("Android Bluetooth permission is required before initializing Meta DAT.")
            return false
        }
        var failure: String? = null
        Wearables.initialize(appContext)
            .onSuccess { initialized.set(true) }
            .onFailure { error, _ -> failure = error.description }
        if (failure != null) {
            notifyError(failure!!)
            return false
        }
        return initialized.get()
    }

    fun startRegistration(activity: Activity): Boolean {
        if (!initialize()) return false
        Wearables.startRegistration(activity)
        return true
    }

    /** Publishes DAT registration state while the host screen is active. */
    fun startRegistrationMonitoring(onRegistrationStateChanged: (RegistrationState) -> Unit): Boolean {
        if (!initialize()) {
            onRegistrationStateChanged(RegistrationState.UNKNOWN)
            return false
        }
        registrationListener = onRegistrationStateChanged
        if (registrationJob?.isActive == true) {
            onRegistrationStateChanged(mapRegistrationState(Wearables.registrationState.value))
            return true
        }

        val generation = ++registrationMonitorGeneration
        registrationJob = scope.launch {
            try {
                Wearables.registrationState.collect { state ->
                    if (generation == registrationMonitorGeneration) {
                        registrationListener?.invoke(mapRegistrationState(state))
                    }
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                if (generation == registrationMonitorGeneration) {
                    registrationListener?.invoke(RegistrationState.UNKNOWN)
                }
            }
        }
        return true
    }

    fun stopRegistrationMonitoring() {
        registrationMonitorGeneration++
        registrationJob?.cancel()
        registrationJob = null
        registrationListener = null
    }

    /** Stops any camera session before handing unregistration to Meta AI. */
    fun startUnregistration(activity: Activity, onComplete: (Boolean) -> Unit) {
        if (currentRegistrationState() != RegistrationState.REGISTERED) {
            onComplete(false)
            return
        }
        scope.launch {
            val started = try {
                val cameraJob = streamJob
                runAfterCameraStop(
                    stopCamera = {
                        stopCamera()
                        if (cameraJob != null) {
                            val stopped = withTimeoutOrNull(CAMERA_STOP_TIMEOUT_MS) {
                                cameraJob.join()
                                true
                            } ?: false
                            if (!stopped) error("Meta camera session did not stop in time.")
                        }
                    },
                    startUnregistration = { Wearables.startUnregistration(activity) },
                )
                true
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (failure: Exception) {
                notifyError(failure.message ?: "Meta unregistration failed.")
                false
            }
            onComplete(started)
        }
    }

    private fun currentRegistrationState(): RegistrationState {
        if (!initialize()) return RegistrationState.UNKNOWN
        return mapRegistrationState(Wearables.registrationState.value)
    }

    fun isVoiceInvocationIntent(intent: Intent): Boolean = isVoiceInvocationsIntent(intent)

    /** Starts and retains one Wearables-level voice-invocation stream. */
    fun startVoiceInvocations(listener: VoiceInvocationListener): Boolean {
        voiceInvocationListener = listener
        if (voiceInvocationStream != null) return true
        if (!initialize()) {
            reportVoiceInvocationError()
            return false
        }
        val stream = try {
            Wearables.startVoiceInvocationsStream(AutoDeviceSelector())
        } catch (_: Exception) {
            reportVoiceInvocationError()
            return false
        }
        voiceInvocationStream = stream
        voiceInvocationErrorReported = false
        voiceInvocationJob = scope.launch {
            try {
                val invocationCollector = launch {
                    stream.invocations.collect { invocation ->
                        when (invocation) {
                            is LaunchApp -> {
                                val handler = VoiceInvocationActionHandler {
                                    voiceInvocationListener?.onLaunchRequested() == true
                                }
                                if (!handler.handle(invocation)) reportVoiceInvocationError()
                            }
                        }
                    }
                }
                val errorCollector = launch {
                    stream.errors.collect { reportVoiceInvocationError() }
                }
                val stateCollector = launch {
                    var wasStarted = false
                    stream.state.collect { state ->
                        when (state) {
                            VoiceInvocationSessionState.STARTED -> wasStarted = true
                            VoiceInvocationSessionState.STOPPED -> if (wasStarted) reportVoiceInvocationError()
                            VoiceInvocationSessionState.STARTING -> Unit
                        }
                    }
                }
                joinAll(invocationCollector, errorCollector, stateCollector)
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                reportVoiceInvocationError()
            } finally {
                if (voiceInvocationStream === stream) {
                    voiceInvocationStream = null
                    voiceInvocationJob = null
                    stream.close()
                }
            }
        }
        return true
    }

    fun stopVoiceInvocations(listener: VoiceInvocationListener? = null) {
        if (listener != null && voiceInvocationListener !== listener) return
        voiceInvocationListener = null
        voiceInvocationErrorReported = false
        val job = voiceInvocationJob
        voiceInvocationJob = null
        val stream = voiceInvocationStream
        voiceInvocationStream = null
        job?.cancel()
        stream?.close()
    }

    private fun reportVoiceInvocationError() {
        if (voiceInvocationErrorReported) return
        voiceInvocationErrorReported = true
        voiceInvocationListener?.onError()
    }

    /** Reports whether at least one wearable currently has a connected DAT link. */
    fun startDeviceMonitoring(onAvailabilityChanged: (Boolean) -> Unit): Boolean {
        deviceAvailabilityListeners.setPrimary(onAvailabilityChanged)
        return ensureDeviceMonitoring()
    }

    private fun ensureDeviceMonitoring(): Boolean {
        if (!initialize()) return false
        if (deviceMonitorJob?.isActive == true) {
            if (deviceAvailabilityKnown) deviceAvailabilityListeners.publish(connectedDeviceAvailable)
            return true
        }

        deviceAvailabilityKnown = false
        deviceMonitorJob = scope.launch {
            try {
                Wearables.devices.collectLatest { identifiers ->
                    val linkStates = identifiers.mapNotNull { identifier ->
                        Wearables.devicesMetadata[identifier]?.map {
                            it.linkState == LinkState.CONNECTED
                        }
                    }
                    if (linkStates.isEmpty()) {
                        publishDeviceAvailability(false)
                    } else {
                        combine(linkStates) { states -> states.any { it } }
                            .distinctUntilChanged()
                            .collect(::publishDeviceAvailability)
                    }
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                publishDeviceAvailability(false)
            }
        }
        return true
    }

    fun stopDeviceMonitoring() {
        deviceMonitorJob?.cancel()
        deviceMonitorJob = null
        deviceAvailabilityListeners.clearPrimary()
        deviceAvailabilityKnown = false
        connectedDeviceAvailable = false
    }

    /** Verifies registration, DAT link, camera permission, and receipt of one local frame. */
    fun isConnectionDiagnosticRunning(): Boolean = diagnosticInProgress

    fun runConnectionDiagnostic(quality: CameraQuality, callback: DiagnosticCallback) {
        if (diagnosticInProgress) {
            callback.onComplete(DiagnosticResult.CAMERA_BUSY)
            return
        }
        diagnosticInProgress = true
        scope.launch {
            val result = try {
                if (!initialize()) {
                    DiagnosticResult.UNAVAILABLE
                } else if (streamJob?.isActive == true || session != null || camera != null) {
                    DiagnosticResult.CAMERA_BUSY
                } else {
                    val registered = currentRegistrationState() == RegistrationState.REGISTERED
                    val registrationGate = MetaConnectionDiagnosticPolicy.preflight(
                        registered = registered,
                        connectionKnown = false,
                        glassesConnected = false,
                        cameraPermissionGranted = false,
                    )
                    if (registrationGate == DiagnosticResult.APP_NOT_REGISTERED) {
                        registrationGate
                    } else {
                        val availability = CompletableDeferred<Boolean>()
                        deviceAvailabilityListeners.setDiagnostic { connected ->
                            if (!availability.isCompleted) availability.complete(connected)
                        }
                        val monitoringStarted = ensureDeviceMonitoring()
                        if (!monitoringStarted) {
                            DiagnosticResult.UNAVAILABLE
                        } else {
                            val connected = withTimeoutOrNull(DIAGNOSTIC_CONNECTION_TIMEOUT_MS) {
                                availability.await()
                            }
                            if (connected == null) {
                                DiagnosticResult.CONNECTION_UNKNOWN
                            } else {
                                var permissionStatus: PermissionStatus? = null
                                var permissionCheckFailed = false
                                Wearables.checkPermissionStatus(Permission.CAMERA)
                                    .onSuccess { permissionStatus = it }
                                    .onFailure { _, _ -> permissionCheckFailed = true }
                                if (permissionCheckFailed || permissionStatus == null) {
                                    DiagnosticResult.UNAVAILABLE
                                } else {
                                    val gate = MetaConnectionDiagnosticPolicy.preflight(
                                        registered = registered,
                                        connectionKnown = true,
                                        glassesConnected = connected,
                                        cameraPermissionGranted = permissionStatus == PermissionStatus.Granted,
                                    )
                                    gate ?: verifyCameraFirstFrame(quality)
                                }
                            }
                        }
                    }
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                DiagnosticResult.UNAVAILABLE
            } finally {
                deviceAvailabilityListeners.clearDiagnostic()
                diagnosticInProgress = false
            }
            callback.onComplete(result)
        }
    }

    private suspend fun verifyCameraFirstFrame(quality: CameraQuality): DiagnosticResult {
        if (streamJob?.isActive == true || session != null || camera != null) {
            return DiagnosticResult.CAMERA_BUSY
        }
        val firstFrame = CompletableDeferred<DiagnosticResult>()
        val diagnosticListener = object : Listener {
            override fun onStateChanged(state: State) = Unit

            override fun onFrame(jpeg: ByteArray, width: Int, height: Int, presentationTimeUs: Long) {
                firstFrame.complete(DiagnosticResult.CAMERA_STREAM_OK)
            }

            override fun onCameraPermissionRequired() {
                firstFrame.complete(DiagnosticResult.CAMERA_PERMISSION_REQUIRED)
            }

            override fun onError(message: String) {
                firstFrame.complete(DiagnosticResult.CAMERA_STREAM_FAILED)
            }
        }
        var result = DiagnosticResult.CAMERA_STREAM_FAILED
        startCamera(diagnosticListener, quality, isDiagnosticProbe = true)
        val cameraJob = streamJob
        if (cameraJob == null) {
            if (listener === diagnosticListener) listener = null
            return result
        }
        try {
            result = withTimeoutOrNull(DIAGNOSTIC_FRAME_TIMEOUT_MS) {
                firstFrame.await()
            } ?: DiagnosticResult.CAMERA_STREAM_TIMEOUT
        } finally {
            stopCamera()
            val stopped = withTimeoutOrNull(CAMERA_STOP_TIMEOUT_MS) {
                cameraJob.join()
                true
            } ?: false
            if (!stopped) result = DiagnosticResult.CAMERA_STOP_FAILED
            if (listener === diagnosticListener) listener = null
        }
        return result
    }

    /** Starts with the default quality profile for existing consumers. */
    fun startCamera(listener: Listener) = startCamera(listener, CameraQuality.DEFAULT)

    /** Starts a decoded YUV camera stream at the requested quality tier. */
    fun startCamera(listener: Listener, quality: CameraQuality) {
        startCamera(listener, quality, isDiagnosticProbe = false)
    }

    private fun startCamera(listener: Listener, quality: CameraQuality, isDiagnosticProbe: Boolean) {
        if (!MetaConnectionDiagnosticPolicy.canStartCamera(diagnosticInProgress, isDiagnosticProbe)) {
            listener.onError("The Meta camera is in use by a connection diagnostic.")
            return
        }
        this.listener = listener
        if (!initialize()) {
            setState(State.ERROR)
            return
        }
        if (streamJob?.isActive == true) return
        setState(State.CONNECTING)
        streamJob = scope.launch {
            try {
                val permission = Wearables.checkPermissionStatus(Permission.CAMERA)
                var permissionStatus: PermissionStatus? = null
                var permissionError: String? = null
                permission.onSuccess { permissionStatus = it }
                    .onFailure { error, _ -> permissionError = error.description }
                if (permissionError != null) error(permissionError!!)
                if (permissionStatus != PermissionStatus.Granted) {
                    setState(State.ERROR)
                    this@MetaWearablesController.listener?.onCameraPermissionRequired()
                    return@launch
                }

                val creation = Wearables.createSession(AutoDeviceSelector())
                var createdSession: DeviceSession? = null
                var creationError: String? = null
                creation.onSuccess { createdSession = it }
                    .onFailure { error, _ -> creationError = error.description }
                if (creationError != null) error(creationError!!)
                val activeSession = createdSession ?: error("Meta DAT did not create a device session.")
                session = activeSession

                activeSession.start()
                val activeState = withTimeout(SESSION_START_TIMEOUT_MS) {
                    activeSession.state.first {
                        it == DeviceSessionState.STARTED || it == DeviceSessionState.STOPPED
                    }
                }
                if (activeState != DeviceSessionState.STARTED) error("The Meta device session stopped before camera startup.")

                val cameraResult = activeSession.addCamera(
                    StreamConfiguration(videoQuality = quality.toDatQuality(), frameRate = 15, compressVideo = false),
                )
                var addedCamera: java.io.Closeable? = null
                var cameraError: String? = null
                cameraResult.onSuccess { addedCamera = it }
                    .onFailure { error, _ -> cameraError = error.description }
                if (cameraError != null) error(cameraError!!)
                val activeCamera = addedCamera ?: error("Meta DAT did not attach the camera capability.")
                camera = activeCamera
                val stream = (activeCamera as com.meta.wearable.dat.camera.Camera).stream
                val streamResult = stream.start()
                var streamError: String? = null
                streamResult.onFailure { error, _ -> streamError = error.description }
                if (streamError != null) error(streamError!!)
                setState(State.STREAMING)

                stream.videoStream.collect { frame ->
                    val now = SystemClock.elapsedRealtime()
                    if (now - lastFrameAt < FRAME_INTERVAL_MS) return@collect
                    val jpeg = withContext(Dispatchers.Default) { toJpeg(frame.buffer, frame.width, frame.height) }
                    if (jpeg != null) {
                        lastFrameAt = now
                        this@MetaWearablesController.listener?.onFrame(
                            jpeg, frame.width, frame.height, frame.presentationTimeUs,
                        )
                    }
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (failure: Exception) {
                notifyError(failure.message ?: "Meta camera stream failed.")
                setState(State.ERROR)
            } finally {
                camera?.close()
                camera = null
                session?.stop()
                session = null
                if (state == State.STOPPING) setState(State.STOPPED)
            }
        }
    }

    fun stopCamera() {
        val job = streamJob
        if (job == null || !job.isActive) {
            camera?.close()
            camera = null
            session?.stop()
            session = null
            setState(State.STOPPED)
            return
        }
        setState(State.STOPPING)
        job.cancel()
        streamJob = null
    }

    override fun close() {
        stopDeviceMonitoring()
        stopRegistrationMonitoring()
        stopVoiceInvocations()
        stopCamera()
        scope.cancel()
        listener = null
    }

    private fun publishDeviceAvailability(connected: Boolean) {
        val changed = !deviceAvailabilityKnown || connectedDeviceAvailable != connected
        deviceAvailabilityKnown = true
        connectedDeviceAvailable = connected
        if (changed) deviceAvailabilityListeners.publish(connected)
    }

    private fun toJpeg(buffer: ByteBuffer, width: Int, height: Int): ByteArray? {
        if (width <= 0 || height <= 0 || width % 2 != 0 || height % 2 != 0) return null
        val source = ByteArray(buffer.remaining())
        buffer.duplicate().get(source)
        val nv21 = try {
            I420FrameEncoder.toNv21(source, width, height)
        } catch (_: IllegalArgumentException) {
            return null
        }
        val output = ByteArrayOutputStream()
        val image = YuvImage(nv21, ImageFormat.NV21, width, height, null)
        if (!image.compressToJpeg(Rect(0, 0, width, height), 82, output)) return null
        return output.toByteArray()
    }

    private fun setState(value: State) {
        state = value
        listener?.onStateChanged(value)
    }

    private fun notifyError(message: String) {
        listener?.onError(message)
    }
}
