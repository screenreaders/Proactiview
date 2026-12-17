package pl.screenreaders.metawearables

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class MetaConnectionDiagnosticPolicyTest {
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
    fun allowsPermissionLookupAfterRegistrationAndConnectionAreKnown() {
        assertNull(
            MetaConnectionDiagnosticPolicy.preflight(
                registered = true,
                connectionKnown = true,
                glassesConnected = true,
                cameraPermissionGranted = null,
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
