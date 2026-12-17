package pl.screenreaders.metawearables

import org.junit.Assert.assertEquals
import org.junit.Test

class DeviceAvailabilityPolicyTest {
    @Test fun distinguishesDatAvailabilityFromLiveConnection() {
        assertEquals(DeviceAvailabilityPolicy.Status.DETECTED, DeviceAvailabilityPolicy.status(1, emptyList()))
        assertEquals(DeviceAvailabilityPolicy.Status.DETECTED, DeviceAvailabilityPolicy.status(1, listOf(false, false)))
        assertEquals(DeviceAvailabilityPolicy.Status.CONNECTED, DeviceAvailabilityPolicy.status(1, listOf(false, true)))
        assertEquals(DeviceAvailabilityPolicy.Status.NONE, DeviceAvailabilityPolicy.status(0, emptyList()))
    }
}
