package pl.screenreaders.metawearables.qa

import android.Manifest
import android.content.pm.PackageManager
import android.net.Uri
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.rule.GrantPermissionRule
import com.meta.wearable.dat.mockdevice.MockDeviceKit
import com.meta.wearable.dat.mockdevice.api.GlassesModel
import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import pl.screenreaders.metawearables.CameraQuality
import pl.screenreaders.metawearables.MetaWearablesController

@RunWith(AndroidJUnit4::class)
class MetaWearablesMockDeviceStreamTest {
    @get:Rule
    val bluetoothPermission: GrantPermissionRule =
        GrantPermissionRule.grant(Manifest.permission.BLUETOOTH_CONNECT)

    @Test
    fun productionDiagnosticReceivesDecodedFrameFromMockGlasses() = runBlocking {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val targetContext = instrumentation.targetContext
        val testContext = instrumentation.context
        val feedFile = File(targetContext.cacheDir, "meta-mock-device-feed.mp4")
        val mockDeviceKit = MockDeviceKit.getInstance(targetContext)
        val controller = MetaWearablesController(targetContext)

        try {
            assertEquals(
                PackageManager.PERMISSION_GRANTED,
                targetContext.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT),
            )

            testContext.assets.open("meta-mock-device-feed.mp4").use { input ->
                feedFile.outputStream().use { output -> input.copyTo(output) }
            }
            assertTrue("The HEVC test feed must be copied into the target app cache", feedFile.length() > 0)

            assertTrue("Production DAT SDK initialization must succeed before enabling the mock", controller.initialize())
            mockDeviceKit.enable()
            assertTrue("Meta Mock Device Kit must be active", mockDeviceKit.isEnabled)
            val glasses = mockDeviceKit.pairGlasses(GlassesModel.RAYBAN_META).getOrThrow()
            glasses.powerOn()
            glasses.unfold()
            glasses.don()
            glasses.services.camera.setCameraFeed(Uri.fromFile(feedFile))

            val result = CompletableDeferred<MetaWearablesController.DiagnosticResult>()
            controller.runConnectionDiagnostic(CameraQuality.MEDIUM) { result.complete(it) }
            val diagnosticResult = withTimeout(45_000L) { result.await() }
            val stage = controller.lastConnectionDiagnosticStageCode()
            val trace = controller.lastConnectionDiagnosticTrace()

            assertEquals(
                "DAT diagnostic result=$diagnosticResult, stage=$stage, trace=$trace",
                MetaWearablesController.DiagnosticResult.CAMERA_STREAM_OK,
                diagnosticResult,
            )
            assertEquals("DAT diagnostic must finish after receiving a decoded frame", "complete", stage)
            assertTrue("Diagnostic trace must include session start: $trace", trace.contains("session_start"))
            assertTrue("Diagnostic trace must include camera capability: $trace", trace.contains("camera_capability"))
            assertTrue("Diagnostic trace must include stream start: $trace", trace.contains("stream_start"))
            assertTrue("Diagnostic trace must include first frame: $trace", trace.contains("first_frame"))
        } finally {
            controller.close()
            if (mockDeviceKit.isEnabled) mockDeviceKit.disable()
            feedFile.delete()
        }
    }
}
