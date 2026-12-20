package pl.proactivelive.app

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

@RunWith(AndroidJUnit4::class)
class MetaAppMockGlassesStreamTest {
    @get:Rule
    val bluetoothPermission: GrantPermissionRule =
        GrantPermissionRule.grant(Manifest.permission.BLUETOOTH_CONNECT)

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
            val glasses = mockDeviceKit.pairGlasses(GlassesModel.RAYBAN_META).getOrThrow()
            glasses.powerOn()
            glasses.unfold()
            glasses.don()
            glasses.services.camera.setCameraFeed(Uri.fromFile(feedFile))

            val result = CompletableDeferred<WearablesIntegration.DiagnosticResult>()
            wearables.runConnectionDiagnostic(CameraFrameQuality.LOW) { result.complete(it) }
            val diagnosticResult = withTimeout(45_000L) { result.await() }

            assertEquals(WearablesIntegration.DiagnosticResult.CAMERA_STREAM_OK, diagnosticResult)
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
