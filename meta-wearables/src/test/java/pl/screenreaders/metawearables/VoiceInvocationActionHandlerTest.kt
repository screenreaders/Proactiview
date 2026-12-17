package pl.screenreaders.metawearables

import com.meta.wearable.dat.core.voiceinvocations.types.actions.LaunchApp
import com.meta.wearable.dat.core.voiceinvocations.types.actions.ResponseHandle
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class VoiceInvocationActionHandlerTest {
    @Test
    fun acknowledgesLaunchOnlyAfterTheAppHasAcceptedIt() = runBlocking {
        var launches = 0
        val response = RecordingResponseHandle()
        val handler = VoiceInvocationActionHandler(onLaunchApp = { launches++; true })

        val handled = handler.handle(LaunchApp(response))

        assertTrue(handled)
        assertEquals(1, launches)
        assertEquals(1, response.successes)
        assertEquals(0, response.failures)
    }

    @Test
    fun reportsFailureWhenTheAppCannotAcceptTheLaunch() = runBlocking {
        var launches = 0
        val response = RecordingResponseHandle()
        val handler = VoiceInvocationActionHandler(onLaunchApp = { launches++; false })

        val handled = handler.handle(LaunchApp(response))

        assertFalse(handled)
        assertEquals(1, launches)
        assertEquals(0, response.successes)
        assertEquals(1, response.failures)
    }

    @Test
    fun acknowledgesFailureWhenTheLaunchCallbackThrows() = runBlocking {
        val response = RecordingResponseHandle()
        val handler = VoiceInvocationActionHandler(onLaunchApp = { error("controlled") })

        val handled = handler.handle(LaunchApp(response))

        assertFalse(handled)
        assertEquals(0, response.successes)
        assertEquals(1, response.failures)
    }

    private class RecordingResponseHandle : ResponseHandle {
        var successes = 0
        var failures = 0

        override suspend fun sendSuccess(actionOutput: String?): Boolean {
            successes++
            return true
        }

        override suspend fun sendFailure(actionOutput: String?): Boolean {
            failures++
            return true
        }
    }
}
