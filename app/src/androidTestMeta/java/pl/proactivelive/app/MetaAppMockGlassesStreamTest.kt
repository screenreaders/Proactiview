package pl.proactivelive.app

import android.Manifest
import android.content.pm.PackageManager
import android.net.Uri
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.rule.GrantPermissionRule
import com.meta.wearable.dat.core.Wearables
import com.meta.wearable.dat.core.selectors.AutoDeviceSelector
import com.meta.wearable.dat.core.types.DeviceSessionError
import com.meta.wearable.dat.mockdevice.MockDeviceKit
import com.meta.wearable.dat.mockdevice.api.GlassesModel
import com.meta.wearable.dat.mockdevice.api.MockDeviceKitInterface
import com.meta.wearable.dat.mockdevice.api.MockGlasses
import pl.screenreaders.metawearables.CameraQuality
import pl.screenreaders.metawearables.MetaWearablesController
import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class MetaAppMockGlassesStreamTest {
    @get:Rule
    val bluetoothPermission: GrantPermissionRule =
        GrantPermissionRule.grant(Manifest.permission.BLUETOOTH_CONNECT)

    private fun pairedMockGlasses(mockDeviceKit: MockDeviceKitInterface): MockGlasses {
        val glasses = mockDeviceKit.pairedDevices.filterIsInstance<MockGlasses>().firstOrNull()
            ?: mockDeviceKit.pairGlasses(GlassesModel.RAYBAN_META).getOrThrow()
        glasses.services.setDATAppUpdateRequirementEnabled(false)
        return glasses
    }

    private suspend fun cleanupAfterFailure(
        primaryFailure: Throwable?,
        vararg actions: suspend () -> Unit,
    ) {
        val cleanupFailures = mutableListOf<Throwable>()
        actions.forEach { action ->
            try {
                action()
            } catch (cancelled: kotlinx.coroutines.CancellationException) {
                throw cancelled
            } catch (failure: Exception) {
                if (failure !== primaryFailure) cleanupFailures += failure
            }
        }
        if (primaryFailure != null) {
            cleanupFailures.forEach(primaryFailure::addSuppressed)
        } else if (cleanupFailures.isNotEmpty()) {
            val firstFailure = cleanupFailures.first()
            cleanupFailures.drop(1).forEach(firstFailure::addSuppressed)
            throw firstFailure
        }
    }

    @Test
    fun cleanupFailureDoesNotReplaceTheOriginalFailure() = runBlocking {
        val primaryFailure = AssertionError("primary")
        val stopFailure = IllegalStateException("stop")
        val collectorFailure = IllegalArgumentException("collector")
        var laterCleanupRan = false
        var thrown: Throwable? = null

        try {
            cleanupAfterFailure(
                primaryFailure,
                { throw stopFailure },
                {
                    laterCleanupRan = true
                    throw collectorFailure
                },
            )
        } catch (failure: Throwable) {
            thrown = failure
        }

        assertEquals(null, thrown)
        assertTrue("All cleanup actions must run", laterCleanupRan)
        assertEquals(listOf(stopFailure, collectorFailure), primaryFailure.suppressed.toList())
    }

    @Test
    fun cleanupPropagatesCancellationInsteadOfSuppressingIt() = runBlocking {
        val primaryFailure = AssertionError("primary")
        val cancellation = kotlinx.coroutines.CancellationException("cancel")
        var laterCleanupRan = false
        var thrown: Throwable? = null

        try {
            cleanupAfterFailure(
                primaryFailure,
                { throw cancellation },
                { laterCleanupRan = true },
            )
        } catch (failure: Throwable) {
            thrown = failure
        }

        assertSame(cancellation, thrown)
        assertFalse("Cleanup must not continue after cancellation", laterCleanupRan)
    }

    @Test
    fun cleanupPropagatesFatalErrorInsteadOfSuppressingIt() = runBlocking {
        val primaryFailure = AssertionError("primary")
        val fatalFailure = AssertionError("fatal")
        var laterCleanupRan = false
        var thrown: Throwable? = null

        try {
            cleanupAfterFailure(
                primaryFailure,
                { throw fatalFailure },
                { laterCleanupRan = true },
            )
        } catch (failure: Throwable) {
            thrown = failure
        }

        assertSame(fatalFailure, thrown)
        assertFalse("Cleanup must not continue after a fatal error", laterCleanupRan)
    }

    @Test
    fun mockDeviceKitUpdateRequirementEmitsTypedSessionError() = runBlocking {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        val testContext = instrumentation.context
        val feedFile = File(context.cacheDir, "meta-app-mock-direct-error-feed.mp4")
        testContext.assets.open("meta-mock-device-feed.mp4").use { input ->
            feedFile.outputStream().use { output -> input.copyTo(output) }
        }
        val wearables = WearablesIntegrationFactory.create(context)
        val mockDeviceKit = MockDeviceKit.getInstance(context)
        var session: com.meta.wearable.dat.core.session.DeviceSession? = null
        var stateJob: Job? = null
        var errorJob: Job? = null
        var primaryFailure: Throwable? = null
        try {
            assertTrue("The app integration must initialize DAT", wearables.initialize())
            mockDeviceKit.enable()
            val glasses = pairedMockGlasses(mockDeviceKit)
            glasses.powerOn()
            glasses.unfold()
            glasses.don()
            glasses.services.setDATAppUpdateRequirementEnabled(true)
            glasses.services.camera.setCameraFeed(Uri.fromFile(feedFile))

            val deviceConnected = CompletableDeferred<Unit>()
            assertTrue("DAT device monitoring must start", wearables.startDeviceMonitoring { connected ->
                if (connected) deviceConnected.complete(Unit)
            })
            withTimeout(15_000L) { deviceConnected.await() }

            val createdSession = Wearables.createSession(AutoDeviceSelector()).getOrThrow()
            session = createdSession
            val events = mutableListOf<String>()
            val error = CompletableDeferred<DeviceSessionError>()
            stateJob = launch(start = CoroutineStart.UNDISPATCHED) {
                createdSession.state.collect { events += "state:${it.name}" }
            }
            errorJob = launch(start = CoroutineStart.UNDISPATCHED) {
                createdSession.errors.collect {
                    events += "error:${it.name}"
                    error.complete(it)
                }
            }
            createdSession.start()
            val observedError = kotlinx.coroutines.withTimeoutOrNull(10_000L) { error.await() }
            assertEquals("SDK events: $events", DeviceSessionError.DAT_APP_ON_THE_GLASSES_UPDATE_REQUIRED, observedError)
        } catch (failure: Throwable) {
            primaryFailure = failure
            throw failure
        } finally {
            cleanupAfterFailure(
                primaryFailure,
                { session?.stop() },
                { stateJob?.cancelAndJoin() },
                { errorJob?.cancelAndJoin() },
                { wearables.stopCamera() },
                { wearables.stopDeviceMonitoring() },
                { if (mockDeviceKit.isEnabled) mockDeviceKit.disable() },
                { feedFile.delete(); Unit },
            )
        }
    }

    @Test
    fun updateRequiredBeforeStartedIsReportedWithoutCameraStages() = runBlocking {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val testContext = InstrumentationRegistry.getInstrumentation().context
        val feedFile = File(context.cacheDir, "meta-app-mock-error-feed.mp4")
        testContext.assets.open("meta-mock-device-feed.mp4").use { input ->
            feedFile.outputStream().use { output -> input.copyTo(output) }
        }
        val wearables = WearablesIntegrationFactory.create(context)
        val mockDeviceKit = MockDeviceKit.getInstance(context)
        try {
            assertTrue("The app integration must initialize DAT", wearables.initialize())
            mockDeviceKit.enable()
            val glasses = pairedMockGlasses(mockDeviceKit)
            glasses.powerOn()
            glasses.unfold()
            glasses.don()
            glasses.services.setDATAppUpdateRequirementEnabled(true)
            glasses.services.camera.setCameraFeed(Uri.fromFile(feedFile))

            val deviceConnected = CompletableDeferred<Unit>()
            assertTrue("DAT device monitoring must start", wearables.startDeviceMonitoring { connected ->
                if (connected) deviceConnected.complete(Unit)
            })
            withTimeout(15_000L) { deviceConnected.await() }

            val result = CompletableDeferred<WearablesIntegration.DiagnosticResult>()
            wearables.runConnectionDiagnostic(CameraFrameQuality.LOW) { result.complete(it) }
            assertEquals(
                WearablesIntegration.DiagnosticResult.CAMERA_STREAM_FAILED,
                withTimeout(45_000L) { result.await() },
            )
            assertEquals("error", wearables.lastConnectionDiagnosticStateCode())
            assertEquals(
                "session code mismatch: state=${wearables.lastConnectionDiagnosticStateCode()}, " +
                    "stage=${wearables.lastConnectionDiagnosticStageCode()}, " +
                    "trace=${wearables.lastConnectionDiagnosticTrace()}",
                "session_glasses_app_update_required",
                wearables.lastSessionDiagnosticCode(),
            )
            assertEquals("glasses_app_update_required", wearables.lastConnectionDiagnosticStageCode())
            val trace = wearables.lastConnectionDiagnosticTrace()
            assertTrue("Expected session-start trace: $trace", trace.contains("session_start"))
            assertTrue("Expected update-required terminal trace: $trace", trace.endsWith("glasses_app_update_required"))
            assertTrue("No camera or stream stage may follow session rejection: $trace",
                listOf("camera_capability", "stream_start", "first_frame", "frame_decode").none(trace::contains))
            val report = StringBuilder()
            MainActivity.appendMetaDiagnosticReport(report, wearables)
            val reportLines = report.toString().lineSequence().toSet()
            assertTrue(reportLines.contains("Meta DAT diagnostic stage code: glasses_app_update_required"))
            assertTrue(reportLines.contains("Meta DAT session error code: session_glasses_app_update_required"))
            assertTrue(reportLines.contains("Meta DAT diagnostic state: error"))
            val safeStageCodes = setOf(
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
            )
            val reportedSteps = reportLines.single { it.startsWith("Meta DAT diagnostic steps: ") }
                .substringAfter(": ").split(" > ")
            val invalidSteps = reportedSteps.filter { step -> safeStageCodes.none { allowed -> allowed == step } }
            assertTrue("Report contains a non-allowlisted diagnostic step: $invalidSteps", invalidSteps.isEmpty())
        } finally {
            wearables.stopCamera()
            wearables.stopDeviceMonitoring()
            if (mockDeviceKit.isEnabled) mockDeviceKit.disable()
            feedFile.delete()
        }
    }

    @Test
    fun diagnosticCancelledBeforeCoroutineStartsDoesNotRemainRunning() = runBlocking {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val controller = MetaWearablesController(context)
        controller.close()

        val callbackCount = java.util.concurrent.atomic.AtomicInteger()
        val callbackResult = java.util.concurrent.atomic.AtomicReference<MetaWearablesController.DiagnosticResult?>()
        controller.runConnectionDiagnostic(CameraQuality.LOW) { result ->
            callbackResult.set(result)
            callbackCount.incrementAndGet()
        }
        val cancelled = kotlinx.coroutines.withTimeoutOrNull(5_000L) {
            while (controller.lastConnectionDiagnosticStateCode() != "cancelled" || callbackCount.get() == 0) {
                kotlinx.coroutines.delay(10L)
            }
            true
        } == true

        assertTrue("A diagnostic cancelled before its coroutine starts must reach a terminal state", cancelled)
        assertEquals("Cancellation must deliver one terminal callback", 1, callbackCount.get())
        assertEquals(MetaWearablesController.DiagnosticResult.UNAVAILABLE, callbackResult.get())
        assertFalse(controller.isConnectionDiagnosticRunning())
    }

    @Test
    fun concurrentControllerDiagnosticRequestsHaveSingleOwner() = runBlocking {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        val testContext = instrumentation.context
        val feedFile = File(context.cacheDir, "meta-app-mock-busy-feed.mp4")
        testContext.assets.open("meta-mock-device-feed.mp4").use { input ->
            feedFile.outputStream().use { output -> input.copyTo(output) }
        }
        val wearables = WearablesIntegrationFactory.create(context)
        val mockDeviceKit = MockDeviceKit.getInstance(context)
        val results = listOf(
            CompletableDeferred<WearablesIntegration.DiagnosticResult>(),
            CompletableDeferred<WearablesIntegration.DiagnosticResult>(),
        )
        val startBarrier = java.util.concurrent.CyclicBarrier(2)
        val executor = java.util.concurrent.Executors.newFixedThreadPool(2)
        val busyCallbackSawActiveClaim = java.util.concurrent.atomic.AtomicReference<Boolean?>()
        val activeCallbackSawClaim = java.util.concurrent.atomic.AtomicReference<Boolean?>()
        val activeCallbackTrace = java.util.concurrent.atomic.AtomicReference<String?>()
        try {
            assertTrue("The app integration must initialize DAT", wearables.initialize())
            mockDeviceKit.enable()
            val glasses = pairedMockGlasses(mockDeviceKit)
            glasses.powerOn()
            glasses.unfold()
            glasses.don()
            glasses.services.camera.setCameraFeed(Uri.fromFile(feedFile))

            val attempts = results.map { result ->
                executor.submit {
                    startBarrier.await(5, java.util.concurrent.TimeUnit.SECONDS)
                    wearables.runConnectionDiagnostic(CameraFrameQuality.LOW) { diagnosticResult ->
                        if (diagnosticResult == WearablesIntegration.DiagnosticResult.CAMERA_BUSY) {
                            busyCallbackSawActiveClaim.set(wearables.isConnectionDiagnosticRunning())
                        } else {
                            activeCallbackSawClaim.set(wearables.isConnectionDiagnosticRunning())
                            activeCallbackTrace.set(wearables.lastConnectionDiagnosticTrace())
                        }
                        result.complete(diagnosticResult)
                    }
                }
            }
            attempts.forEach { it.get(5, java.util.concurrent.TimeUnit.SECONDS) }

            val observedResults = results.map { withTimeout(45_000L) { it.await() } }
            withTimeout(5_000L) {
                while (wearables.isConnectionDiagnosticRunning()) kotlinx.coroutines.delay(10L)
            }
            assertEquals("Exactly one concurrent caller must be rejected as busy", 1,
                observedResults.count { it == WearablesIntegration.DiagnosticResult.CAMERA_BUSY })
            assertEquals("Exactly one caller must own and finish the diagnostic", 1,
                observedResults.count { it != WearablesIntegration.DiagnosticResult.CAMERA_BUSY })
            assertEquals("The rejected caller must observe the active owner", true, busyCallbackSawActiveClaim.get())
            assertEquals("The active callback must run before claim release", true, activeCallbackSawClaim.get())
            assertFalse("The claim must be released after callback completion", wearables.isConnectionDiagnosticRunning())
            val trace = wearables.lastConnectionDiagnosticTrace()
            assertNotNull("The active callback must capture its run trace", activeCallbackTrace.get())
            assertEquals("The active run trace must remain unchanged after its callback", activeCallbackTrace.get(), trace)
            assertTrue("The active run must record its initial stage: $trace", trace.startsWith("sdk_initialization"))
        } finally {
            executor.shutdownNow()
            assertTrue(executor.awaitTermination(5, java.util.concurrent.TimeUnit.SECONDS))
            kotlinx.coroutines.withTimeoutOrNull(5_000L) {
                while (wearables.isConnectionDiagnosticRunning()) kotlinx.coroutines.delay(10L)
            }
            wearables.stopCamera()
            wearables.stopDeviceMonitoring()
            instrumentation.runOnMainSync { }
            if (mockDeviceKit.isEnabled) mockDeviceKit.disable()
            feedFile.delete()
        }
    }

    @Test
    fun rejectedBusyCameraStartDoesNotReplaceTheActiveListener() = runBlocking {
        val controller = MetaWearablesController(InstrumentationRegistry.getInstrumentation().targetContext)
        val firstStates = java.util.Collections.synchronizedList(mutableListOf<MetaWearablesController.State>())
        val rejectedStates = java.util.Collections.synchronizedList(mutableListOf<MetaWearablesController.State>())
        var rejectedErrorReceived = false
        val firstListener = object : MetaWearablesController.Listener {
            override fun onStateChanged(state: MetaWearablesController.State) { firstStates += state }
            override fun onFrame(jpeg: ByteArray, width: Int, height: Int, presentationTimeUs: Long) = Unit
            override fun onCameraPermissionRequired() = Unit
            override fun onError(message: String) = Unit
        }
        val rejectedListener = object : MetaWearablesController.Listener {
            override fun onStateChanged(state: MetaWearablesController.State) { rejectedStates += state }
            override fun onFrame(jpeg: ByteArray, width: Int, height: Int, presentationTimeUs: Long) = Unit
            override fun onCameraPermissionRequired() = Unit
            override fun onError(message: String) { rejectedErrorReceived = true }
        }

        try {
            assertTrue("DAT must initialize before the listener ownership probe", controller.initialize())
            controller.startCamera(firstListener, CameraQuality.LOW)
            assertTrue(firstStates.contains(MetaWearablesController.State.CONNECTING))

            controller.startCamera(rejectedListener, CameraQuality.LOW)
            assertTrue("The competing listener must receive the busy rejection", rejectedErrorReceived)

            controller.stopCamera()
            val stoppingObserved = kotlinx.coroutines.withTimeoutOrNull(5_000L) {
                while (!firstStates.contains(MetaWearablesController.State.STOPPING)) kotlinx.coroutines.delay(10L)
                true
            } == true
            assertTrue(
                "The active listener must observe STOPPING; first=$firstStates rejected=$rejectedStates",
                stoppingObserved,
            )
            assertFalse("The rejected listener must not receive active stream state", rejectedStates.contains(MetaWearablesController.State.STOPPING))
            val stoppedObserved = kotlinx.coroutines.withTimeoutOrNull(5_000L) {
                while (!firstStates.contains(MetaWearablesController.State.STOPPED)) kotlinx.coroutines.delay(10L)
                true
            } == true
            assertTrue(
                "The active listener must observe STOPPED after cleanup; first=$firstStates rejected=$rejectedStates",
                stoppedObserved,
            )
        } finally {
            controller.close()
        }
    }

    @Test
    fun metaApplicationIntegrationReceivesDecodedMockFrame() = runBlocking {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val targetContext = instrumentation.targetContext
        val testContext = instrumentation.context
        val application = targetContext.applicationContext as ProactiviewApp
        val wearables = application.wearables()
        val feedFile = File(targetContext.cacheDir, "meta-app-mock-feed.mp4")
        val mockDeviceKit = MockDeviceKit.getInstance(targetContext)

        try {
            assertEquals(
                PackageManager.PERMISSION_GRANTED,
                targetContext.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT),
            )
            assertTrue("The Meta build must select the DAT integration", wearables.isAvailable())

            testContext.assets.open("meta-mock-device-feed.mp4").use { input ->
                feedFile.outputStream().use { output -> input.copyTo(output) }
            }
            assertTrue("The HEVC feed must be copied into app cache", feedFile.length() > 0)

            assertTrue("The app integration must initialize DAT", wearables.initialize())
            mockDeviceKit.enable()
            assertTrue("The Mock Device Kit must be active", mockDeviceKit.isEnabled)
            val glasses = pairedMockGlasses(mockDeviceKit)
            glasses.powerOn()
            glasses.unfold()
            glasses.don()
            glasses.services.camera.setCameraFeed(Uri.fromFile(feedFile))

            val result = CompletableDeferred<WearablesIntegration.DiagnosticResult>()
            val gateOwnedDuringCallback = java.util.concurrent.atomic.AtomicReference<Boolean?>()
            wearables.runConnectionDiagnostic(CameraFrameQuality.LOW) {
                gateOwnedDuringCallback.set(wearables.isConnectionDiagnosticRunning())
                result.complete(it)
            }
            val diagnosticResult = withTimeout(45_000L) { result.await() }

            assertEquals(WearablesIntegration.DiagnosticResult.CAMERA_STREAM_OK, diagnosticResult)
            assertEquals(
                "The diagnostic claim must remain held until its completion callback returns",
                true,
                gateOwnedDuringCallback.get(),
            )
            assertEquals("complete", wearables.lastConnectionDiagnosticStageCode())
            val trace = wearables.lastConnectionDiagnosticTrace()
            assertTrue("Expected session creation and camera capability: $trace", trace.contains("session_start"))
            assertTrue("Expected a decoded first frame: $trace", trace.contains("first_frame"))
        } finally {
            wearables.stopCamera()
            wearables.stopDeviceMonitoring()
            if (mockDeviceKit.isEnabled) mockDeviceKit.disable()
            feedFile.delete()
        }
    }
}
