package pl.screenreaders.metawearables

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import com.meta.wearable.dat.core.session.DeviceSessionState
import kotlinx.coroutines.async
import org.junit.Test
import java.util.concurrent.CountDownLatch
import java.util.concurrent.CyclicBarrier
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference

class MetaConnectionDiagnosticPolicyTest {
    @Test
    fun staleStreamJobCannotFinalizeSharedLifecycle() {
        val staleOwner = kotlinx.coroutines.Job()
        val currentOwner = kotlinx.coroutines.Job()

        assertTrue(CameraStreamLifecyclePolicy.isCurrentOwner(staleOwner, staleOwner))
        assertFalse(CameraStreamLifecyclePolicy.isCurrentOwner(staleOwner, currentOwner))
        assertFalse(CameraStreamLifecyclePolicy.isCurrentOwner(null, currentOwner))
    }

    @Test
    fun unstartedStreamCanCompleteOnlyAfterExplicitCameraStopRequest() {
        val currentOwner = kotlinx.coroutines.Job()
        val staleOwner = kotlinx.coroutines.Job()

        assertFalse(CameraStreamLifecyclePolicy.canCompleteUnstartedStream(false, false, currentOwner, currentOwner))
        assertTrue(CameraStreamLifecyclePolicy.canCompleteUnstartedStream(false, true, currentOwner, currentOwner))
        assertFalse(CameraStreamLifecyclePolicy.canCompleteUnstartedStream(true, true, currentOwner, currentOwner))
        assertFalse(CameraStreamLifecyclePolicy.canCompleteUnstartedStream(false, true, staleOwner, currentOwner))
    }

    @Test
    fun mapsTypedUpdateRequiredErrorToStableDiagnosticCode() {
        assertEquals(
            "session_glasses_app_update_required",
            MetaConnectionDiagnosticPolicy.sessionErrorCode(
                com.meta.wearable.dat.core.types.DeviceSessionError.DAT_APP_ON_THE_GLASSES_UPDATE_REQUIRED,
            ),
        )
        assertEquals(
            "session_other",
            MetaConnectionDiagnosticPolicy.sessionErrorCode(
                com.meta.wearable.dat.core.types.DeviceSessionError.UNEXPECTED_ERROR,
            ),
        )
    }

    @Test
    fun stoppedSessionWithoutTypedErrorGetsAnExplicitUnknownCode() {
        assertEquals(
            "session_stopped_without_typed_error",
            MetaConnectionDiagnosticPolicy.sessionStartFailureCode(null),
        )
        assertEquals(
            "session_glasses_app_update_required",
            MetaConnectionDiagnosticPolicy.sessionStartFailureCode("session_glasses_app_update_required"),
        )
        assertEquals(
            "session_other",
            MetaConnectionDiagnosticPolicy.sessionStartFailureCode("session_other"),
        )
    }

    @Test
    fun stoppedSessionWithoutTypedErrorUsesExplicitCodeAfterSettle() = kotlinx.coroutines.runBlocking {
        val pending = kotlinx.coroutines.CompletableDeferred<DeviceSessionState>()
        pending.complete(DeviceSessionState.STOPPED)
        val failure = SessionStartFailure(pending)

        assertEquals("session_stopped_without_typed_error", failure.settledFailureCode(1L))
    }

    @Test
    fun typedErrorArrivingDuringStoppedSettleIsPreserved() = kotlinx.coroutines.runBlocking {
        val pending = kotlinx.coroutines.CompletableDeferred<DeviceSessionState>()
        pending.complete(DeviceSessionState.STARTED)
        val failure = SessionStartFailure(pending)
        val code = async { failure.settledFailureCode(1_000L) }

        kotlinx.coroutines.delay(10L)
        failure.onError(com.meta.wearable.dat.core.types.DeviceSessionError.UNEXPECTED_ERROR)

        assertEquals("session_other", code.await())
    }

    @Test
    fun updateRequiredStageHasStableCode() {
        assertEquals("glasses_app_update_required", CameraDiagnosticStage.GLASSES_APP_UPDATE_REQUIRED.code)
    }
    @Test
    fun preservesFirstSdkErrorBeforeStartedExactlyOnce() {
        val pending = kotlinx.coroutines.CompletableDeferred<DeviceSessionState>()
        val failure = SessionStartFailure(pending)

        failure.onError(com.meta.wearable.dat.core.types.DeviceSessionError.DAT_APP_ON_THE_GLASSES_UPDATE_REQUIRED)
        val activeState = kotlinx.coroutines.runBlocking { pending.await() }
        val emittedError = failure.failureCode()
        val acceptedDuplicate = failure.onError(com.meta.wearable.dat.core.types.DeviceSessionError.UNEXPECTED_ERROR)

        assertEquals(DeviceSessionState.STOPPED, activeState)
        assertEquals("session_glasses_app_update_required", emittedError)
        assertFalse(acceptedDuplicate)
    }

    @Test
    fun preservesTypedSdkErrorWhenStoppedStateCompletesFirst() {
        val pending = kotlinx.coroutines.CompletableDeferred<DeviceSessionState>()
        val failure = SessionStartFailure(pending)
        pending.complete(DeviceSessionState.STOPPED)

        val accepted = failure.onError(
            com.meta.wearable.dat.core.types.DeviceSessionError.DAT_APP_ON_THE_GLASSES_UPDATE_REQUIRED,
        )

        assertFalse(accepted)
        assertEquals("session_glasses_app_update_required", failure.failureCode())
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
                "glasses_app_update_required",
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

    @Test
    fun concurrentDiagnosticClaimsHaveExactlyOneWinner() {
        val gate = DiagnosticRunGate()
        val startBarrier = CyclicBarrier(2)
        val executor = Executors.newFixedThreadPool(2)
        try {
            val attempts = (0 until 2).map {
                executor.submit<DiagnosticRunGate.Claim?> {
                    startBarrier.await(5, TimeUnit.SECONDS)
                    gate.tryStart()
                }
            }
            val claims = attempts.map { it.get(10, TimeUnit.SECONDS) }.filterNotNull()
            assertEquals(1, claims.size)
            assertTrue(gate.isInProgress)
            gate.finish(claims.single())
            val nextClaim = checkNotNull(gate.tryStart())
            gate.finish(nextClaim)
        } finally {
            executor.shutdownNow()
            assertTrue(executor.awaitTermination(5, TimeUnit.SECONDS))
        }
    }

    @Test
    fun earlyDiagnosticResultAlwaysLeavesARunTerminal() {
        val run = DiagnosticRunState()
        run.record(CameraDiagnosticStage.APP_REGISTRATION)

        run.finish(MetaWearablesController.DiagnosticResult.APP_NOT_REGISTERED)
        run.record(CameraDiagnosticStage.DEVICE_CONNECTION)

        assertEquals("error", run.stateCode)
        assertEquals(CameraDiagnosticStage.APP_REGISTRATION, run.stage)
        assertEquals(listOf("app_registration"), run.traceCodes())
    }

    @Test
    fun successfulDiagnosticResultUsesCompleteTerminalCode() {
        val run = DiagnosticRunState()

        run.finish(MetaWearablesController.DiagnosticResult.CAMERA_STREAM_OK)

        assertEquals("complete", run.stateCode)
    }

    @Test
    fun updateRequiredStageCannotBeOverwrittenByLaterGenericStages() {
        val run = DiagnosticRunState()

        run.record(CameraDiagnosticStage.SESSION_START)
        run.record(CameraDiagnosticStage.GLASSES_APP_UPDATE_REQUIRED)
        run.record(CameraDiagnosticStage.STREAM_FAILURE)
        run.record(CameraDiagnosticStage.SESSION_STOP)

        assertEquals(CameraDiagnosticStage.GLASSES_APP_UPDATE_REQUIRED, run.stage)
        assertEquals(
            listOf("session_start", "glasses_app_update_required"),
            run.traceCodes(),
        )
    }

    @Test
    fun sessionErrorCodeIsRetainedAfterFirstFrameCompletion() {
        val run = DiagnosticRunState()
        run.record(CameraDiagnosticStage.FRAME_DECODE)
        run.record(CameraDiagnosticStage.COMPLETE)

        assertFalse(run.recordSessionFailure("session_other"))
        assertNull(run.sessionErrorCode)

        run.setSessionErrorCode("session_glasses_app_update_required")
        assertNull(run.sessionErrorCode)
        assertEquals(CameraDiagnosticStage.COMPLETE, run.stage)
    }

    @Test
    fun sessionErrorBeforeFirstFrameIsRetained() {
        val run = DiagnosticRunState()
        run.record(CameraDiagnosticStage.SESSION_START)

        assertTrue(run.recordSessionFailure("session_other"))
        assertEquals("session_other", run.sessionErrorCode)
        assertEquals(CameraDiagnosticStage.SESSION_START, run.stage)
    }

    @Test
    fun terminalDiagnosticRunDoesNotAcceptALateSessionError() {
        val run = DiagnosticRunState()
        run.finish("complete")

        assertFalse(run.recordSessionFailure("session_other"))
        assertNull(run.sessionErrorCode)
    }

    @Test
    fun staleCameraEpochCannotPublishSharedOwnership() {
        val epoch = CameraCallbackEpoch()
        val staleEpoch = epoch.begin()
        epoch.invalidate()
        val sharedOwner = AtomicReference<String?>(null)

        assertFalse(epoch.publishIfCurrent(staleEpoch) { sharedOwner.set("stale") })
        assertNull(sharedOwner.get())
    }

    @Test
    fun cameraEpochInvalidationIsSerializedWithOwnershipPublication() {
        val epoch = CameraCallbackEpoch()
        val currentEpoch = epoch.begin()
        val sharedOwner = AtomicReference<String?>(null)
        val publishing = CountDownLatch(1)
        val releasePublication = CountDownLatch(1)
        val invalidationStarted = CountDownLatch(1)
        val executor = Executors.newFixedThreadPool(2)

        try {
            val publication = executor.submit<Boolean> {
                epoch.publishIfCurrent(currentEpoch) {
                    publishing.countDown()
                    check(releasePublication.await(5, TimeUnit.SECONDS))
                    sharedOwner.set("current")
                }
            }
            assertTrue(publishing.await(5, TimeUnit.SECONDS))
            val invalidation = executor.submit<Long> {
                invalidationStarted.countDown()
                epoch.invalidate()
            }
            assertTrue(invalidationStarted.await(5, TimeUnit.SECONDS))
            releasePublication.countDown()

            assertTrue(publication.get(5, TimeUnit.SECONDS))
            assertTrue(invalidation.get(5, TimeUnit.SECONDS) > currentEpoch)
            assertEquals("current", sharedOwner.get())
            assertFalse(epoch.publishIfCurrent(currentEpoch) { sharedOwner.set("stale") })
            assertEquals("current", sharedOwner.get())
        } finally {
            releasePublication.countDown()
            executor.shutdownNow()
        }
    }

    @Test
    fun invalidatedCameraCallbackCannotMutateANewerGeneration() {
        val epoch = CameraCallbackEpoch()
        val staleEpoch = epoch.begin()

        epoch.invalidate()
        val currentEpoch = epoch.begin()

        assertFalse(epoch.isCurrent(staleEpoch))
        assertTrue(epoch.isCurrent(currentEpoch))
    }

    @Test
    fun staleDiagnosticCallbackCannotMutateANewerRunSnapshot() {
        val gate = DiagnosticRunGate()
        val staleClaim = checkNotNull(gate.tryStart())
        val staleRun = DiagnosticRunState()
        staleRun.record(CameraDiagnosticStage.SESSION_START)
        staleRun.finish("error")
        gate.finish(staleClaim)

        val currentClaim = checkNotNull(gate.tryStart())
        val currentRun = DiagnosticRunState()
        currentRun.record(CameraDiagnosticStage.DEVICE_CONNECTION)
        val currentTrace = currentRun.traceCodes()

        staleRun.record(CameraDiagnosticStage.STREAM_FAILURE)
        staleRun.setSessionErrorCode("session_other")
        staleRun.finish("cancelled")
        gate.finish(staleClaim)

        assertTrue(gate.isInProgress)
        assertEquals(CameraDiagnosticStage.DEVICE_CONNECTION, currentRun.stage)
        assertEquals(currentTrace, currentRun.traceCodes())
        assertNull(currentRun.sessionErrorCode)
        assertEquals("error", staleRun.stateCode)
        assertEquals(CameraDiagnosticStage.SESSION_START, staleRun.stage)
        assertEquals(listOf("session_start"), staleRun.traceCodes())
        assertNull(staleRun.sessionErrorCode)
        gate.finish(currentClaim)
        assertFalse(gate.isInProgress)
    }
}
