package pl.screenreaders.metawearables

internal enum class CameraDiagnosticStage(val code: String) {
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
