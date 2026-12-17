package pl.screenreaders.metawearables

import org.junit.Assert.assertEquals
import org.junit.Test

class DeviceAvailabilityListenersTest {
    @Test
    fun diagnosticObserverDoesNotReplaceActivityListener() {
        val listeners = DeviceAvailabilityListeners()
        val activityUpdates = mutableListOf<Boolean>()
        val diagnosticUpdates = mutableListOf<Boolean>()

        listeners.setPrimary { activityUpdates.add(it) }
        listeners.setDiagnostic { diagnosticUpdates.add(it) }
        listeners.publish(true)
        listeners.clearDiagnostic()
        listeners.publish(false)

        assertEquals(listOf(true, false), activityUpdates)
        assertEquals(listOf(true), diagnosticUpdates)
    }
}
