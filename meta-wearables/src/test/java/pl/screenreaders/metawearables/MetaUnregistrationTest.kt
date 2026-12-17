package pl.screenreaders.metawearables

import com.meta.wearable.dat.core.types.RegistrationState as DatRegistrationState
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class MetaUnregistrationTest {
    @Test
    fun mapsAllMetaRegistrationStatesWithoutCollapsingInProgressStates() {
        assertEquals(MetaWearablesController.RegistrationState.UNREGISTERED,
            mapRegistrationState(DatRegistrationState.UNAVAILABLE))
        assertEquals(MetaWearablesController.RegistrationState.UNREGISTERED,
            mapRegistrationState(DatRegistrationState.AVAILABLE))
        assertEquals(MetaWearablesController.RegistrationState.UNREGISTERING,
            mapRegistrationState(DatRegistrationState.UNREGISTERING))
        assertEquals(MetaWearablesController.RegistrationState.REGISTERED,
            mapRegistrationState(DatRegistrationState.REGISTERED))
        assertEquals(MetaWearablesController.RegistrationState.REGISTERING,
            mapRegistrationState(DatRegistrationState.REGISTERING))
    }

    @Test
    fun waitsForCameraStopBeforeStartingUnregistration() = runBlocking {
        val events = mutableListOf<String>()
        val result = runAfterCameraStop(
            stopCamera = { events += "camera-stopped" },
            startUnregistration = {
                events += "unregistration-started"
                "started"
            },
        )

        assertEquals(listOf("camera-stopped", "unregistration-started"), events)
        assertEquals("started", result)
    }

    @Test
    fun doesNotStartUnregistrationWhenCameraStopFails() = runBlocking {
        var handoffStarted = false
        val result = runCatching {
            runAfterCameraStop(
                stopCamera = { throw IllegalStateException("controlled stop failure") },
                startUnregistration = { handoffStarted = true },
            )
        }

        assertTrue(result.isFailure)
        assertFalse(handoffStarted)
    }
}
