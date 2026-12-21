package pl.screenreaders.metawearables

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import com.meta.wearable.dat.core.session.DeviceSessionState
import org.junit.Test

class MetaConnectionDiagnosticPolicyTest {
    @Test
    fun preservesFirstSdkErrorBeforeStartedExactlyOnce() {
        val pending = kotlinx.coroutines.CompletableDeferred<DeviceSessionState>()
        val failure = SessionStartFailure(pending)

        failure.onError("SDK session rejected start")
        val activeState = kotlinx.coroutines.runBlocking { pending.await() }
        val emittedError = failure.failureMessage()
        val acceptedDuplicate = failure.onError("later SDK error")

        assertEquals(DeviceSessionState.STOPPED, activeState)
        assertEquals("SDK session rejected start", emittedError)
        assertFalse(acceptedDuplicate)
    }

    @Test
    fun recordsAutomaticDiagnosticStepsInOrderWithoutSensitivePayloads() {
        val trace = CameraDiagnosticTrace()
        trace.record(CameraDiagnosticStage.SDK_INITIALIZATION)
        trace.record(CameraDiagnosticStage.APP_REGISTRATION)
        trace.record(CameraDiagnosticStage.DEVICE_MONITORING)
        trace.record(CameraDiagnosticStage.DEVICE_CONNECTION)
        trace.record(CameraDiagnosticStage.SESSION_START)

        assertEquals(
            listOf("sdk_initialization", "app_registration", "device_monitoring", "device_connection", "session_start"),
            trace.codes(),
        )
        assertFalse(trace.codes().any { it.contains("token", ignoreCase = true) || it.contains("exception", ignoreCase = true) })
    }
    @Test
    fun exposesStablePrivacySafeCameraDiagnosticStageCodes() {
        assertEquals(
            listOf(
                "not_run",
                "sdk_initialization",
                "app_registration",
                "device_monitoring",
                "device_connection",
                "camera_permission_check",
                "camera_permission_denied",
                "session_create",
                "session_start",
                "session_paused",
                "camera_capability",
                "stream_start",
                "stream_paused",
                "stream_failure",
                "first_frame",
                "frame_decode",
                "session_stop",
                "complete",
                "busy",
                "unavailable",
            ),
            CameraDiagnosticStage.entries.map(CameraDiagnosticStage::code),
        )
    }

    @Test
    fun requiresAppRegistrationBeforeCheckingTheGlassesLink() {
        assertEquals(
            MetaWearablesController.DiagnosticResult.APP_NOT_REGISTERED,
            MetaConnectionDiagnosticPolicy.preflight(
                registered = false,
                connectionKnown = true,
                glassesConnected = true,
                cameraPermissionGranted = true,
            ),
        )
    }

    @Test
    fun doesNotCallUnknownConnectionStateDisconnected() {
        assertEquals(
            MetaWearablesController.DiagnosticResult.CONNECTION_UNKNOWN,
            MetaConnectionDiagnosticPolicy.preflight(
                registered = true,
                connectionKnown = false,
                glassesConnected = false,
                cameraPermissionGranted = true,
            ),
        )
    }

    @Test
    fun reportsUnavailableWhenCameraPermissionStatusIsUnknown() {
        assertEquals(
            MetaWearablesController.DiagnosticResult.UNAVAILABLE,
            MetaConnectionDiagnosticPolicy.preflight(
                registered = true,
                connectionKnown = true,
                glassesConnected = true,
                cameraPermissionGranted = null,
            ),
        )
    }

    @Test
    fun reportsUnpairedGlassesBeforeCameraPermission() {
        assertEquals(
            MetaWearablesController.DiagnosticResult.GLASSES_NOT_CONNECTED,
            MetaConnectionDiagnosticPolicy.preflight(
                registered = true,
                connectionKnown = true,
                glassesConnected = false,
                cameraPermissionGranted = false,
            ),
        )
    }

    @Test
    fun requiresCameraPermissionBeforeOpeningTheCameraStream() {
        assertEquals(
            MetaWearablesController.DiagnosticResult.CAMERA_PERMISSION_REQUIRED,
            MetaConnectionDiagnosticPolicy.preflight(
                registered = true,
                connectionKnown = true,
                glassesConnected = true,
                cameraPermissionGranted = false,
            ),
        )
    }

    @Test
    fun permitsTheFirstFrameProbeOnlyWhenAllPreconditionsPass() {
        assertNull(
            MetaConnectionDiagnosticPolicy.preflight(
                registered = true,
                connectionKnown = true,
                glassesConnected = true,
                cameraPermissionGranted = true,
            ),
        )
    }

    @Test
    fun blocksOrdinaryCameraStartWhileDiagnosticOwnsTheCamera() {
        assertFalse(
            MetaConnectionDiagnosticPolicy.canStartCamera(
                diagnosticInProgress = true,
                isDiagnosticProbe = false,
            ),
        )
    }

    @Test
    fun permitsTheDiagnosticProbeButNotOrdinaryCallsDuringTheDiagnostic() {
        assertTrue(
            MetaConnectionDiagnosticPolicy.canStartCamera(
                diagnosticInProgress = true,
                isDiagnosticProbe = true,
            ),
        )
        assertTrue(
            MetaConnectionDiagnosticPolicy.canStartCamera(
                diagnosticInProgress = false,
                isDiagnosticProbe = false,
            ),
        )
    }
}
