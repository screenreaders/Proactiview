package pl.screenreaders.metawearables

import java.util.concurrent.atomic.AtomicLong
import java.util.concurrent.atomic.AtomicReference
import kotlinx.coroutines.Job

internal enum class CameraDiagnosticStage(val code: String) {
    GLASSES_APP_UPDATE_REQUIRED("glasses_app_update_required"),
    NOT_RUN("not_run"),
    SDK_INITIALIZATION("sdk_initialization"),
    APP_REGISTRATION("app_registration"),
    DEVICE_MONITORING("device_monitoring"),
    DEVICE_CONNECTION("device_connection"),
    CAMERA_PERMISSION_CHECK("camera_permission_check"),
    CAMERA_PERMISSION_DENIED("camera_permission_denied"),
    SESSION_CREATE("session_create"),
    SESSION_START("session_start"),
    SESSION_PAUSED("session_paused"),
    CAMERA_CAPABILITY("camera_capability"),
    STREAM_START("stream_start"),
    STREAM_PAUSED("stream_paused"),
    STREAM_FAILURE("stream_failure"),
    FIRST_FRAME("first_frame"),
    FRAME_DECODE("frame_decode"),
    SESSION_STOP("session_stop"),
    COMPLETE("complete"),
    BUSY("busy"),
    UNAVAILABLE("unavailable"),
}

/** Ordered allowlisted stage codes only; never stores SDK messages or device data. */
internal class CameraDiagnosticTrace {
    private val stages = mutableListOf<String>()

    @Synchronized
    fun reset() = stages.clear()

    @Synchronized
    fun record(stage: CameraDiagnosticStage) {
        if (stages.lastOrNull() != stage.code) stages.add(stage.code)
    }

    @Synchronized
    fun codes(): List<String> = stages.toList()
}

internal object MetaConnectionDiagnosticPolicy {
    fun sessionErrorCode(error: com.meta.wearable.dat.core.types.DeviceSessionError): String =
        if (error == com.meta.wearable.dat.core.types.DeviceSessionError.DAT_APP_ON_THE_GLASSES_UPDATE_REQUIRED) {
            "session_glasses_app_update_required"
        } else {
            "session_other"
        }

    const val SESSION_STOPPED_WITHOUT_TYPED_ERROR = "session_stopped_without_typed_error"

    fun sessionStartFailureCode(typedErrorCode: String?): String =
        typedErrorCode ?: SESSION_STOPPED_WITHOUT_TYPED_ERROR

    fun canStartCamera(diagnosticInProgress: Boolean, isDiagnosticProbe: Boolean): Boolean =
        !diagnosticInProgress || isDiagnosticProbe

    fun preflight(
        registered: Boolean,
        connectionKnown: Boolean,
        glassesConnected: Boolean,
        cameraPermissionGranted: Boolean?,
    ): MetaWearablesController.DiagnosticResult? = when {
        !registered -> MetaWearablesController.DiagnosticResult.APP_NOT_REGISTERED
        !connectionKnown -> MetaWearablesController.DiagnosticResult.CONNECTION_UNKNOWN
        !glassesConnected -> MetaWearablesController.DiagnosticResult.GLASSES_NOT_CONNECTED
        cameraPermissionGranted == false -> MetaWearablesController.DiagnosticResult.CAMERA_PERMISSION_REQUIRED
        cameraPermissionGranted == null -> MetaWearablesController.DiagnosticResult.UNAVAILABLE
        else -> null
    }
}

internal class DiagnosticRunState {
    @Volatile
    var stateCode: String = "running"
        private set
    @Volatile
    var stage: CameraDiagnosticStage = CameraDiagnosticStage.NOT_RUN
        private set
    @Volatile
    var sessionErrorCode: String? = null
        private set

    private val trace = CameraDiagnosticTrace()
    private var terminal = false

    @Synchronized
    fun record(stage: CameraDiagnosticStage) {
        if (terminal || this.stage == CameraDiagnosticStage.GLASSES_APP_UPDATE_REQUIRED) return
        this.stage = stage
        trace.record(stage)
    }

    @Synchronized
    fun setSessionErrorCode(code: String) {
        if (!terminal && stage != CameraDiagnosticStage.COMPLETE) sessionErrorCode = code
    }

    @Synchronized
    fun recordSessionFailure(code: String): Boolean {
        if (terminal || stage == CameraDiagnosticStage.COMPLETE) return false
        sessionErrorCode = code
        return stage != CameraDiagnosticStage.SESSION_STOP
    }

    @Synchronized
    fun finish(code: String) {
        if (terminal) return
        stateCode = code
        terminal = true
    }

    fun finish(result: MetaWearablesController.DiagnosticResult) {
        finish(if (result == MetaWearablesController.DiagnosticResult.CAMERA_STREAM_OK) "complete" else "error")
    }

    fun traceCodes(): List<String> = trace.codes()
}

internal object CameraStreamLifecyclePolicy {
    fun isCurrentOwner(owner: Job?, currentOwner: Job?): Boolean = owner != null && owner === currentOwner

    fun canCompleteUnstartedStream(
        bodyEntered: Boolean,
        stopRequested: Boolean,
        owner: Job?,
        currentOwner: Job?,
    ): Boolean = !bodyEntered && stopRequested && isCurrentOwner(owner, currentOwner)
}

internal class CameraCallbackEpoch {
    private val current = AtomicLong(0)

    @Synchronized
    fun begin(): Long = current.incrementAndGet()

    @Synchronized
    fun invalidate(): Long = current.incrementAndGet()

    fun isCurrent(epoch: Long): Boolean = current.get() == epoch

    @Synchronized
    fun publishIfCurrent(epoch: Long, publish: () -> Unit): Boolean {
        if (!isCurrent(epoch)) return false
        publish()
        return true
    }
}

internal class DiagnosticRunGate {
    class Claim internal constructor()

    private val activeClaim = AtomicReference<Claim?>(null)

    val isInProgress: Boolean
        get() = activeClaim.get() != null

    fun tryStart(): Claim? {
        val claim = Claim()
        return if (activeClaim.compareAndSet(null, claim)) claim else null
    }

    fun finish(claim: Claim) {
        activeClaim.compareAndSet(claim, null)
    }
}
