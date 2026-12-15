package pl.screenreaders.metawearables

import android.Manifest
import android.app.Activity
import android.content.Context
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
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.CancellationException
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
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout

/** Reusable Android boundary over Meta Wearables DAT; contains no Proactiview dependencies. */
class MetaWearablesController(context: Context) : AutoCloseable {
    enum class State { IDLE, CONNECTING, STREAMING, STOPPING, STOPPED, ERROR }

    interface Listener {
        fun onStateChanged(state: State)
        fun onFrame(jpeg: ByteArray, width: Int, height: Int, presentationTimeUs: Long)
        fun onCameraPermissionRequired()
        fun onError(message: String)
    }

    companion object {
        private const val FRAME_INTERVAL_MS = 1_000L
        private const val SESSION_START_TIMEOUT_MS = 30_000L
        private val initialized = AtomicBoolean(false)
    }

    private val appContext = context.applicationContext
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    @Volatile private var listener: Listener? = null
    @Volatile private var state = State.IDLE
    private var streamJob: Job? = null
    private var deviceMonitorJob: Job? = null
    private var session: DeviceSession? = null
    private var camera: java.io.Closeable? = null
    private var lastFrameAt = 0L
    @Volatile private var availabilityListener: ((Boolean) -> Unit)? = null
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

    /** Reports whether at least one wearable currently has a connected DAT link. */
    fun startDeviceMonitoring(onAvailabilityChanged: (Boolean) -> Unit): Boolean {
        availabilityListener = onAvailabilityChanged
        if (!initialize()) return false
        if (deviceMonitorJob?.isActive == true) {
            if (deviceAvailabilityKnown) onAvailabilityChanged(connectedDeviceAvailable)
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
        availabilityListener = null
        deviceAvailabilityKnown = false
        connectedDeviceAvailable = false
    }

    /** Starts with the default quality profile for existing consumers. */
    fun startCamera(listener: Listener) = startCamera(listener, CameraQuality.DEFAULT)

    /** Starts a decoded YUV camera stream at the requested quality tier. */
    fun startCamera(listener: Listener, quality: CameraQuality) {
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
        stopCamera()
        scope.cancel()
        listener = null
    }

    private fun publishDeviceAvailability(connected: Boolean) {
        val changed = !deviceAvailabilityKnown || connectedDeviceAvailable != connected
        deviceAvailabilityKnown = true
        connectedDeviceAvailable = connected
        if (changed) availabilityListener?.invoke(connected)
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
