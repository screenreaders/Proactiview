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
import com.meta.wearable.dat.camera.types.StreamError
import com.meta.wearable.dat.camera.types.StreamState
import com.meta.wearable.dat.core.Wearables
import com.meta.wearable.dat.core.selectors.AutoDeviceSelector
import com.meta.wearable.dat.core.session.DeviceSession
import com.meta.wearable.dat.core.session.DeviceSessionState
import com.meta.wearable.dat.core.types.DeviceSessionError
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
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.joinAll
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.withTimeoutOrNull

/** Reusable Android boundary over Meta Wearables DAT; contains no Proactiview dependencies. */
internal class SessionStartFailure(private val deferred: CompletableDeferred<DeviceSessionState>) {
    private var sdkErrorCode: String? = null
    private val sdkErrorCodeDeferred = CompletableDeferred<String>()

    @Synchronized
    fun onError(error: DeviceSessionError): Boolean {
        if (sdkErrorCode == null) {
            sdkErrorCode = MetaConnectionDiagnosticPolicy.sessionErrorCode(error)
            sdkErrorCodeDeferred.complete(sdkErrorCode!!)
        }
        return deferred.complete(DeviceSessionState.STOPPED)
    }

    @Synchronized
    fun failureCode(): String? = sdkErrorCode

    suspend fun awaitErrorCode(): String = sdkErrorCodeDeferred.await()

    suspend fun settledFailureCode(timeoutMs: Long): String {
        val observedCode = withTimeoutOrNull(timeoutMs) { awaitErrorCode() }
        return MetaConnectionDiagnosticPolicy.sessionStartFailureCode(observedCode ?: failureCode())
    }
}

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
        private const val SESSION_START_ERROR_SETTLE_TIMEOUT_MS = 500L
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
    private var streamStopRequestForCurrentJob: AtomicBoolean? = null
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
    private val diagnosticRunGate = DiagnosticRunGate()
    private val cameraCallbackEpoch = CameraCallbackEpoch()
    private val diagnosticInProgress: Boolean
        get() = diagnosticRunGate.isInProgress
    @Volatile private var lastDiagnosticRunState: DiagnosticRunState? = null
    private var lastFrameAt = 0L
    private val deviceAvailabilityListeners = DeviceAvailabilityListeners()
    @Volatile private var deviceAvailabilityKnown = false
    @Volatile private var connectedDeviceAvailable = false

    /** Initializes DAT once per process. Call after Android Bluetooth permissions are granted. */
    fun initialize(): Boolean = initialize(listener)

    private fun initialize(errorListener: Listener?): Boolean {
        if (initialized.get()) return true
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            appContext.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED
        ) {
            errorListener?.onError("Android Bluetooth permission is required before initializing Meta DAT.")
            return false
        }
        var failure: String? = null
        Wearables.initialize(appContext)
            .onSuccess { initialized.set(true) }
            .onFailure { error, _ -> failure = error.description }
        if (failure != null) {
            errorListener?.onError(failure!!)
            return false
        }
        return initialized.get()
    }

    fun startRegistration(activity: Activity): Boolean {
        if (!initialize()) return false
        Wearables.startRegistration(activity)
        return true
    }

    fun checkCameraPermissionStatus(completion: (Boolean?) -> Unit) {
        scope.launch {
            if (!initialize()) {
                completion(null)
                return@launch
            }
            var granted: Boolean? = null
            Wearables.checkPermissionStatus(Permission.CAMERA)
                .onSuccess { status -> granted = status == PermissionStatus.Granted }
                .onFailure { _, _ -> granted = null }
            completion(granted)
        }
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
                val sessionToStop = session
                runAfterCameraStop(
                    stopCamera = {
                        stopCamera()
                        if (cameraJob != null) cameraJob.join()
                        if (sessionToStop != null) {
                            val stopped = withTimeoutOrNull(CAMERA_STOP_TIMEOUT_MS + 250L) {
                                sessionToStop.state.first { it == DeviceSessionState.STOPPED }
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

    /** A closed, privacy-safe stage code for the most recent DAT camera diagnostic. */
    fun lastConnectionDiagnosticStageCode(): String =
        lastDiagnosticRunState?.stage?.code ?: CameraDiagnosticStage.NOT_RUN.code

    /** Ordered allowlisted steps from the latest automatic diagnostic run. */
    fun lastConnectionDiagnosticTrace(): String =
        lastDiagnosticRunState?.traceCodes()?.joinToString(" > ") ?: ""

    fun lastSessionDiagnosticCode(): String? = lastDiagnosticRunState?.sessionErrorCode

    fun lastConnectionDiagnosticStateCode(): String = lastDiagnosticRunState?.stateCode ?: "not_run"

    fun runConnectionDiagnostic(quality: CameraQuality, callback: DiagnosticCallback) {
        val diagnosticClaim = diagnosticRunGate.tryStart()
        if (diagnosticClaim == null) {
            callback.onComplete(DiagnosticResult.CAMERA_BUSY)
            return
        }
        val diagnosticRun = DiagnosticRunState()
        val callbackDelivered = AtomicBoolean(false)
        fun deliverCompletion(result: DiagnosticResult) {
            if (callbackDelivered.compareAndSet(false, true)) callback.onComplete(result)
        }
        lastDiagnosticRunState = diagnosticRun
        diagnosticRun.record(CameraDiagnosticStage.SDK_INITIALIZATION)
        val diagnosticJob = scope.launch {
            val result = try {
                if (!initialize()) {
                    DiagnosticResult.UNAVAILABLE
                } else if (streamJob?.isCompleted == false || session != null || camera != null) {
                    diagnosticRun.record(CameraDiagnosticStage.BUSY)
                    DiagnosticResult.CAMERA_BUSY
                } else {
                    diagnosticRun.record(CameraDiagnosticStage.APP_REGISTRATION)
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
                        diagnosticRun.record(CameraDiagnosticStage.DEVICE_MONITORING)
                        val availability = CompletableDeferred<Boolean>()
                        deviceAvailabilityListeners.setDiagnostic { connected ->
                            if (!availability.isCompleted) availability.complete(connected)
                        }
                        val monitoringStarted = ensureDeviceMonitoring()
                        if (!monitoringStarted) {
                            DiagnosticResult.UNAVAILABLE
                        } else {
                            diagnosticRun.record(CameraDiagnosticStage.DEVICE_CONNECTION)
                            val connected = withTimeoutOrNull(DIAGNOSTIC_CONNECTION_TIMEOUT_MS) {
                                availability.await()
                            }
                            if (connected == null) {
                                DiagnosticResult.CONNECTION_UNKNOWN
                            } else {
                                diagnosticRun.record(CameraDiagnosticStage.CAMERA_PERMISSION_CHECK)
                                var permissionStatus: PermissionStatus? = null
                                var permissionCheckFailed = false
                                Wearables.checkPermissionStatus(Permission.CAMERA)
                                    .onSuccess { permissionStatus = it }
                                    .onFailure { _, _ -> permissionCheckFailed = true }
                                if (permissionCheckFailed || permissionStatus == null) {
                                    DiagnosticResult.UNAVAILABLE
                                } else {
                                    if (permissionStatus != PermissionStatus.Granted) {
                                        diagnosticRun.record(CameraDiagnosticStage.CAMERA_PERMISSION_DENIED)
                                    }
                                    val gate = MetaConnectionDiagnosticPolicy.preflight(
                                        registered = registered,
                                        connectionKnown = true,
                                        glassesConnected = connected,
                                        cameraPermissionGranted = permissionStatus == PermissionStatus.Granted,
                                    )
                                    gate ?: verifyCameraFirstFrame(quality, diagnosticRun)
                                }
                            }
                        }
                    }
                }
            } catch (cancelled: CancellationException) {
                diagnosticRun.finish("cancelled")
                throw cancelled
            } catch (_: Exception) {
                if (diagnosticRun.stage == CameraDiagnosticStage.NOT_RUN) {
                    diagnosticRun.record(CameraDiagnosticStage.UNAVAILABLE)
                }
                DiagnosticResult.UNAVAILABLE
            } finally {
                deviceAvailabilityListeners.clearDiagnostic()
            }
            if (diagnosticRun.stateCode == "running") diagnosticRun.finish(result)
            deliverCompletion(result)
        }
        diagnosticJob.invokeOnCompletion { cause ->
            var fallbackResult: DiagnosticResult? = null
            try {
                when {
                    cause is CancellationException -> {
                        diagnosticRun.finish("cancelled")
                        fallbackResult = DiagnosticResult.UNAVAILABLE
                    }
                    cause != null -> {
                        diagnosticRun.finish("error")
                        fallbackResult = DiagnosticResult.UNAVAILABLE
                    }
                    diagnosticRun.stateCode == "running" -> {
                        diagnosticRun.finish("error")
                        fallbackResult = DiagnosticResult.UNAVAILABLE
                    }
                }
                fallbackResult?.let(::deliverCompletion)
            } finally {
                diagnosticRunGate.finish(diagnosticClaim)
            }
        }
    }

    private suspend fun verifyCameraFirstFrame(
        quality: CameraQuality,
        diagnosticRun: DiagnosticRunState,
    ): DiagnosticResult {
        if (streamJob?.isCompleted == false || session != null || camera != null) {
            return DiagnosticResult.CAMERA_BUSY
        }
        val firstFrame = CompletableDeferred<DiagnosticResult>()
        val diagnosticListener = object : Listener {
            override fun onStateChanged(state: State) = Unit

            override fun onFrame(jpeg: ByteArray, width: Int, height: Int, presentationTimeUs: Long) {
                diagnosticRun.record(CameraDiagnosticStage.COMPLETE)
                firstFrame.complete(DiagnosticResult.CAMERA_STREAM_OK)
            }

            override fun onCameraPermissionRequired() {
                diagnosticRun.record(CameraDiagnosticStage.CAMERA_PERMISSION_DENIED)
                firstFrame.complete(DiagnosticResult.CAMERA_PERMISSION_REQUIRED)
            }

            override fun onError(message: String) {
                if (diagnosticRun.stage in setOf(
                        CameraDiagnosticStage.FIRST_FRAME,
                        CameraDiagnosticStage.STREAM_PAUSED,
                    )) {
                    diagnosticRun.record(CameraDiagnosticStage.STREAM_FAILURE)
                }
                firstFrame.complete(DiagnosticResult.CAMERA_STREAM_FAILED)
            }
        }
        var result = DiagnosticResult.CAMERA_STREAM_FAILED
        diagnosticRun.record(CameraDiagnosticStage.SESSION_CREATE)
        startCamera(
            diagnosticListener,
            quality,
            isDiagnosticProbe = true,
            diagnosticRun = diagnosticRun,
        )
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
            val stageBeforeStop = diagnosticRun.stage
            val sessionToVerify = session
            diagnosticRun.record(CameraDiagnosticStage.SESSION_STOP)
            stopCameraForDiagnostic(diagnosticRun)
            val stopped = withTimeoutOrNull(CAMERA_STOP_TIMEOUT_MS + 250L) {
                cameraJob.join()
                sessionToVerify == null || sessionToVerify.state.value == DeviceSessionState.STOPPED
            } ?: false
            if (!stopped) result = DiagnosticResult.CAMERA_STOP_FAILED
            else if (result == DiagnosticResult.CAMERA_STREAM_OK) {
                diagnosticRun.record(CameraDiagnosticStage.COMPLETE)
            } else {
                diagnosticRun.record(stageBeforeStop)
            }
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

    @Synchronized
    private fun startCamera(
        listener: Listener,
        quality: CameraQuality,
        isDiagnosticProbe: Boolean,
        diagnosticRun: DiagnosticRunState? = null,
    ) {
        if (!MetaConnectionDiagnosticPolicy.canStartCamera(diagnosticInProgress, isDiagnosticProbe)) {
            listener.onError("The Meta camera is in use by a connection diagnostic.")
            return
        }
        if (!initialize(listener)) {
            diagnosticRun?.record(CameraDiagnosticStage.UNAVAILABLE)
            setState(State.ERROR)
            return
        }
        if (streamJob?.isCompleted == false || session != null || camera != null) {
            diagnosticRun?.record(CameraDiagnosticStage.BUSY)
            listener.onError("The Meta camera session is still being cleaned up.")
            return
        }
        this.listener = listener
        val callbackEpoch = cameraCallbackEpoch.begin()
        val streamBodyEntered = AtomicBoolean(false)
        val stopRequestedBeforeStart = AtomicBoolean(false)
        val newStreamJob = scope.launch(start = CoroutineStart.LAZY) {
            streamBodyEntered.set(true)
            val streamJobOwner = currentCoroutineContext()[Job]
            var sessionStateJob: Job? = null
            var sessionErrorJob: Job? = null
            var streamStateJob: Job? = null
            var streamErrorJob: Job? = null
            var frameJob: Job? = null
            var sessionToStop: DeviceSession? = null
            var cameraToClose: java.io.Closeable? = null
            val unexpectedSessionStop = AtomicBoolean(false)
            val sessionStopClassification = CompletableDeferred<Unit>()
            val streamStartRequested = AtomicBoolean(false)
            val streamFailureReported = AtomicBoolean(false)
            try {
                diagnosticRun?.record(CameraDiagnosticStage.CAMERA_PERMISSION_CHECK)
                val permission = Wearables.checkPermissionStatus(Permission.CAMERA)
                if (!cameraCallbackEpoch.isCurrent(callbackEpoch)) return@launch
                var permissionStatus: PermissionStatus? = null
                var permissionError: String? = null
                permission.onSuccess { permissionStatus = it }
                    .onFailure { error, _ -> permissionError = error.description }
                if (permissionError != null) error(permissionError!!)
                if (permissionStatus != PermissionStatus.Granted) {
                    diagnosticRun?.record(CameraDiagnosticStage.CAMERA_PERMISSION_DENIED)
                    setState(State.ERROR)
                    this@MetaWearablesController.listener?.onCameraPermissionRequired()
                    return@launch
                }

                diagnosticRun?.record(CameraDiagnosticStage.SESSION_CREATE)
                val creation = Wearables.createSession(AutoDeviceSelector())
                var createdSession: DeviceSession? = null
                var creationError: String? = null
                creation.onSuccess { createdSession = it }
                    .onFailure { error, _ -> creationError = error.description }
                if (creationError != null) error(creationError!!)
                val activeSession = createdSession ?: error("Meta DAT did not create a device session.")
                sessionToStop = activeSession
                val sessionPublished = cameraCallbackEpoch.publishIfCurrent(callbackEpoch) {
                    session = activeSession
                }
                if (!sessionPublished) return@launch

                val sessionStartState = CompletableDeferred<DeviceSessionState>()
                val sessionStartFailure = SessionStartFailure(sessionStartState)
                val sessionHasStarted = AtomicBoolean(false)
                val sessionFailureReported = AtomicBoolean(false)
                fun reportSessionFailure(code: String) {
                    if (!cameraCallbackEpoch.isCurrent(callbackEpoch) || session !== activeSession) return
                    if (diagnosticRun != null && !diagnosticRun.recordSessionFailure(code)) return
                    if (code == "session_glasses_app_update_required") {
                        diagnosticRun?.record(CameraDiagnosticStage.GLASSES_APP_UPDATE_REQUIRED)
                    }
                    if (!sessionFailureReported.compareAndSet(false, true)) return
                    if (diagnosticRun != null && diagnosticRun.stage in setOf(
                            CameraDiagnosticStage.FIRST_FRAME,
                            CameraDiagnosticStage.FRAME_DECODE,
                            CameraDiagnosticStage.SESSION_PAUSED,
                            CameraDiagnosticStage.STREAM_PAUSED,
                        )) {
                        diagnosticRun.record(CameraDiagnosticStage.STREAM_FAILURE)
                    }
                    activeSession.stop()
                    notifyError(code)
                    setState(State.ERROR)
                }
                sessionStateJob = scope.launch(start = CoroutineStart.UNDISPATCHED) {
                    activeSession.state.collect { observedState ->
                        if (!cameraCallbackEpoch.isCurrent(callbackEpoch) || session !== activeSession) return@collect
                        if (observedState == DeviceSessionState.STARTED) {
                            sessionHasStarted.set(true)
                            if (diagnosticRun?.stage == CameraDiagnosticStage.SESSION_PAUSED) {
                                diagnosticRun.record(CameraDiagnosticStage.STREAM_START)
                            }
                        }
                        if (observedState == DeviceSessionState.STARTED
                            || observedState == DeviceSessionState.STOPPED) {
                            sessionStartState.complete(observedState)
                        }
                        when (observedState) {
                            DeviceSessionState.PAUSED -> {
                                if (diagnosticRun != null && diagnosticRun.stage !in setOf(
                                        CameraDiagnosticStage.SESSION_STOP,
                                        CameraDiagnosticStage.COMPLETE,
                                        CameraDiagnosticStage.NOT_RUN,
                                    )) {
                                    diagnosticRun.record(CameraDiagnosticStage.SESSION_PAUSED)
                                }
                                if (state != State.ERROR && state != State.STOPPING) setState(State.CONNECTING)
                            }
                            DeviceSessionState.STOPPED -> {
                                if (state == State.STOPPING) {
                                    setState(State.STOPPED)
                                } else if (sessionHasStarted.get()) {
                                    unexpectedSessionStop.set(true)
                                    try {
                                        reportSessionFailure(
                                            sessionStartFailure.settledFailureCode(
                                                SESSION_START_ERROR_SETTLE_TIMEOUT_MS,
                                            ),
                                        )
                                    } finally {
                                        sessionStopClassification.complete(Unit)
                                    }
                                }
                            }
                            else -> Unit
                        }
                    }
                }
                diagnosticRun?.record(CameraDiagnosticStage.SESSION_START)
                sessionErrorJob = scope.launch(start = CoroutineStart.UNDISPATCHED) {
                    activeSession.errors.collect { sessionError ->
                        if (!cameraCallbackEpoch.isCurrent(callbackEpoch) || session !== activeSession) return@collect
                        val code = MetaConnectionDiagnosticPolicy.sessionErrorCode(sessionError)
                        val connectionWasPending = sessionStartFailure.onError(sessionError)
                        if (connectionWasPending) {
                            if (diagnosticRun != null) {
                                diagnosticRun.setSessionErrorCode(code)
                                if (code == "session_glasses_app_update_required") {
                                    diagnosticRun.record(CameraDiagnosticStage.GLASSES_APP_UPDATE_REQUIRED)
                                }
                            }
                        } else reportSessionFailure(code)
                    }
                }
                activeSession.start()
                if (!cameraCallbackEpoch.isCurrent(callbackEpoch)) return@launch
                val activeState = withTimeout(SESSION_START_TIMEOUT_MS) { sessionStartState.await() }
                if (!cameraCallbackEpoch.isCurrent(callbackEpoch)) return@launch
                if (activeState != DeviceSessionState.STARTED) {
                    val failureCode = sessionStartFailure.settledFailureCode(
                        SESSION_START_ERROR_SETTLE_TIMEOUT_MS,
                    )
                    if (!cameraCallbackEpoch.isCurrent(callbackEpoch)) return@launch
                    if (diagnosticRun != null) {
                        diagnosticRun.setSessionErrorCode(failureCode)
                        if (failureCode == "session_glasses_app_update_required") {
                            diagnosticRun.record(CameraDiagnosticStage.GLASSES_APP_UPDATE_REQUIRED)
                        }
                    }
                    error(failureCode)
                }

                diagnosticRun?.record(CameraDiagnosticStage.CAMERA_CAPABILITY)
                val cameraResult = activeSession.addCamera(
                    StreamConfiguration(videoQuality = quality.toDatQuality(), frameRate = 2, compressVideo = false),
                )
                var addedCamera: java.io.Closeable? = null
                var cameraError: String? = null
                cameraResult.onSuccess { addedCamera = it }
                    .onFailure { error, _ -> cameraError = error.description }
                if (cameraError != null) error(cameraError!!)
                val activeCamera = addedCamera ?: error("Meta DAT did not attach the camera capability.")
                cameraToClose = activeCamera
                val cameraPublished = cameraCallbackEpoch.publishIfCurrent(callbackEpoch) {
                    camera = activeCamera
                }
                if (!cameraPublished) return@launch
                val stream = (activeCamera as com.meta.wearable.dat.camera.Camera).stream
                lastFrameAt = SystemClock.elapsedRealtime() - FRAME_INTERVAL_MS
                fun reportStreamFailure(message: String) {
                    if (!cameraCallbackEpoch.isCurrent(callbackEpoch) || camera !== activeCamera) return
                    if (!streamFailureReported.compareAndSet(false, true)) return
                    if (diagnosticRun != null && diagnosticRun.stage in setOf(
                            CameraDiagnosticStage.SESSION_STOP,
                            CameraDiagnosticStage.COMPLETE,
                        )) return
                    if (diagnosticRun != null && diagnosticRun.stage in setOf(
                            CameraDiagnosticStage.FIRST_FRAME,
                            CameraDiagnosticStage.STREAM_PAUSED,
                        )) {
                        diagnosticRun.record(CameraDiagnosticStage.STREAM_FAILURE)
                    }
                    notifyError(message)
                    setState(State.ERROR)
                }
                streamStateJob = scope.launch(start = CoroutineStart.UNDISPATCHED) {
                    stream.state.collect { observedState ->
                        if (!cameraCallbackEpoch.isCurrent(callbackEpoch) || camera !== activeCamera) return@collect
                        when (observedState) {
                            StreamState.STREAMING -> {
                                if (state != State.ERROR && state != State.STOPPING) setState(State.STREAMING)
                                if (diagnosticRun != null && diagnosticRun.stage in setOf(
                                        CameraDiagnosticStage.STREAM_START,
                                        CameraDiagnosticStage.SESSION_PAUSED,
                                        CameraDiagnosticStage.STREAM_PAUSED,
                                    )) {
                                    diagnosticRun.record(CameraDiagnosticStage.FIRST_FRAME)
                                }
                            }
                            StreamState.STARTING, StreamState.STARTED -> {
                                if (state != State.ERROR && state != State.STOPPING) setState(State.CONNECTING)
                            }
                            StreamState.PAUSED -> {
                                if (diagnosticRun != null && diagnosticRun.stage !in setOf(
                                        CameraDiagnosticStage.SESSION_STOP,
                                        CameraDiagnosticStage.COMPLETE,
                                        CameraDiagnosticStage.NOT_RUN,
                                    )) {
                                    diagnosticRun.record(CameraDiagnosticStage.STREAM_PAUSED)
                                }
                                if (state != State.ERROR && state != State.STOPPING) setState(State.CONNECTING)
                            }
                            StreamState.STOPPING -> {
                                if (state != State.ERROR) setState(State.STOPPING)
                            }
                            StreamState.STOPPED, StreamState.CLOSED -> {
                                if (streamStartRequested.get()
                                    && state != State.STOPPING
                                    && (diagnosticRun == null || diagnosticRun.stage !in setOf(
                                        CameraDiagnosticStage.SESSION_STOP,
                                        CameraDiagnosticStage.COMPLETE,
                                    ))) {
                                    reportStreamFailure("Meta camera stream stopped before a usable frame.")
                                }
                            }
                        }
                    }
                }
                streamErrorJob = scope.launch(start = CoroutineStart.UNDISPATCHED) {
                    stream.errorStream.collect { streamError ->
                        if (!cameraCallbackEpoch.isCurrent(callbackEpoch) || camera !== activeCamera) return@collect
                        if (streamError == StreamError.STREAM_ERROR) return@collect
                        if (state == State.STOPPING || (diagnosticRun != null && diagnosticRun.stage in setOf(
                                CameraDiagnosticStage.SESSION_STOP,
                                CameraDiagnosticStage.COMPLETE,
                            ))) return@collect
                        if (streamError == StreamError.PERMISSIONS_DENIED) {
                            if (streamFailureReported.compareAndSet(false, true)) {
                                diagnosticRun?.record(CameraDiagnosticStage.CAMERA_PERMISSION_DENIED)
                                listener?.onCameraPermissionRequired()
                                setState(State.ERROR)
                            }
                        } else {
                            reportStreamFailure(streamError.description)
                        }
                        stream.stop()
                    }
                }
                frameJob = scope.launch(start = CoroutineStart.UNDISPATCHED) {
                    try {
                        stream.videoStream.collect { frame ->
                            if (!cameraCallbackEpoch.isCurrent(callbackEpoch) || camera !== activeCamera) return@collect
                            if (frame.isCompressed || frame.isCodecConfig) {
                                diagnosticRun?.record(CameraDiagnosticStage.FRAME_DECODE)
                                reportStreamFailure("Meta camera returned a frame format this adapter cannot decode.")
                                stream.stop()
                                return@collect
                            }
                            val now = SystemClock.elapsedRealtime()
                            if (now - lastFrameAt < FRAME_INTERVAL_MS) return@collect
                            diagnosticRun?.record(CameraDiagnosticStage.FRAME_DECODE)
                            val jpeg = withContext(Dispatchers.Default) {
                                toJpeg(frame.buffer, frame.width, frame.height)
                            }
                            if (!cameraCallbackEpoch.isCurrent(callbackEpoch) || camera !== activeCamera) return@collect
                            if (jpeg == null) {
                                diagnosticRun?.record(CameraDiagnosticStage.FRAME_DECODE)
                                reportStreamFailure("Meta camera frame could not be decoded.")
                                stream.stop()
                                return@collect
                            }
                            lastFrameAt = now
                            this@MetaWearablesController.listener?.onFrame(
                                jpeg, frame.width, frame.height, frame.presentationTimeUs,
                            )
                        }
                    } catch (cancelled: CancellationException) {
                        throw cancelled
                    } catch (_: Exception) {
                        diagnosticRun?.record(CameraDiagnosticStage.FRAME_DECODE)
                        reportStreamFailure("Meta camera frame could not be decoded.")
                        stream.stop()
                    }
                }
                diagnosticRun?.record(CameraDiagnosticStage.STREAM_START)
                streamStartRequested.set(true)
                val streamResult = stream.start()
                if (!cameraCallbackEpoch.isCurrent(callbackEpoch) || camera !== activeCamera) return@launch
                var streamStartFailure: StreamError? = null
                streamResult.onFailure { error, _ -> streamStartFailure = error }
                streamStartFailure?.let { error ->
                    if (error == StreamError.PERMISSIONS_DENIED) {
                        if (streamFailureReported.compareAndSet(false, true)) {
                            diagnosticRun?.record(CameraDiagnosticStage.CAMERA_PERMISSION_DENIED)
                            listener?.onCameraPermissionRequired()
                            setState(State.ERROR)
                        }
                    } else {
                        reportStreamFailure(error.description)
                    }
                    stream.stop()
                }
                frameJob?.join()
            } catch (timeout: TimeoutCancellationException) {
                if (cameraCallbackEpoch.isCurrent(callbackEpoch)) {
                    notifyError("Meta device session did not reach STARTED in time.")
                    setState(State.ERROR)
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (failure: Exception) {
                if (cameraCallbackEpoch.isCurrent(callbackEpoch)) {
                    notifyError(failure.message ?: "Meta camera stream failed.")
                    setState(State.ERROR)
                }
            } finally {
                val ownsSharedLifecycle = CameraStreamLifecyclePolicy.isCurrentOwner(streamJobOwner, streamJob)
                if (unexpectedSessionStop.get()) {
                    withContext(NonCancellable) {
                        withTimeoutOrNull(SESSION_START_ERROR_SETTLE_TIMEOUT_MS + 250L) {
                            sessionStopClassification.await()
                        }
                    }
                }
                sessionStateJob?.cancel()
                sessionErrorJob?.cancel()
                streamStateJob?.cancel()
                streamErrorJob?.cancel()
                frameJob?.cancel()
                withContext(NonCancellable) { frameJob?.join() }
                cameraToClose?.close()
                if (camera === cameraToClose) camera = null
                val stoppingSession = sessionToStop
                if (stoppingSession != null) {
                    stoppingSession.stop()
                    val stopped = withContext(NonCancellable) {
                        withTimeoutOrNull(CAMERA_STOP_TIMEOUT_MS) {
                            stoppingSession.state.first { it == DeviceSessionState.STOPPED }
                            true
                        } ?: false
                    }
                    if (stopped) {
                        if (session === stoppingSession) session = null
                        if (ownsSharedLifecycle && state == State.STOPPING) setState(State.STOPPED)
                    } else {
                        if (diagnosticRun != null && diagnosticRun.stage != CameraDiagnosticStage.COMPLETE) {
                            diagnosticRun.record(CameraDiagnosticStage.SESSION_STOP)
                        }
                        if (ownsSharedLifecycle && state == State.STOPPING) setState(State.ERROR)
                        if (ownsSharedLifecycle) notifyError("Meta device session did not confirm stop.")
                    }
                } else if (ownsSharedLifecycle && state == State.STOPPING) {
                    setState(State.STOPPED)
                }
            }
        }
        streamJob = newStreamJob
        streamStopRequestForCurrentJob = stopRequestedBeforeStart
        newStreamJob.invokeOnCompletion {
            if (!streamBodyEntered.get()) {
                scope.launch {
                    finishUnstartedStreamIfCurrent(
                        newStreamJob = newStreamJob,
                        streamBodyEntered = streamBodyEntered,
                        stopRequestedBeforeStart = stopRequestedBeforeStart,
                    )
                }
            }
        }
        setState(State.CONNECTING)
        newStreamJob.start()
    }

    @Synchronized
    private fun finishUnstartedStreamIfCurrent(
        newStreamJob: Job,
        streamBodyEntered: AtomicBoolean,
        stopRequestedBeforeStart: AtomicBoolean,
    ) {
        if (
            CameraStreamLifecyclePolicy.canCompleteUnstartedStream(
                bodyEntered = streamBodyEntered.get(),
                stopRequested = stopRequestedBeforeStart.get(),
                owner = newStreamJob,
                currentOwner = streamJob,
            ) && state == State.STOPPING && session == null && camera == null
        ) {
            setState(State.STOPPED)
        }
    }

    fun stopCamera() = stopCameraInternal(null)

    private fun stopCameraForDiagnostic(diagnosticRun: DiagnosticRunState) {
        stopCameraInternal(diagnosticRun)
    }

    @Synchronized
    private fun stopCameraInternal(diagnosticRun: DiagnosticRunState?) {
        val stopEpoch = cameraCallbackEpoch.invalidate()
        val job = streamJob
        if (job == null || job.isCompleted) {
            camera?.close()
            camera = null
            val activeSession = session
            if (activeSession == null) {
                setState(State.STOPPED)
                return
            }
            setState(State.STOPPING)
            activeSession.stop()
            scope.launch {
                val stopped = withTimeoutOrNull(CAMERA_STOP_TIMEOUT_MS) {
                    activeSession.state.first { it == DeviceSessionState.STOPPED }
                    true
                } ?: false
                if (!cameraCallbackEpoch.isCurrent(stopEpoch) || session !== activeSession) return@launch
                if (stopped) {
                    session = null
                    if (state == State.STOPPING) setState(State.STOPPED)
                } else {
                    if (diagnosticRun != null && diagnosticRun.stage != CameraDiagnosticStage.COMPLETE) {
                        diagnosticRun.record(CameraDiagnosticStage.SESSION_STOP)
                    }
                    setState(State.ERROR)
                    notifyError("Meta device session did not confirm stop.")
                }
            }
            return
        }
        if (streamJob === job) streamStopRequestForCurrentJob?.set(true)
        setState(State.STOPPING)
        job.cancel()
    }

    @Synchronized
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
