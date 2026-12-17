package pl.screenreaders.metawearables

/** Labels DAT-known devices separately from an active link. */
internal object DeviceAvailabilityPolicy {
    enum class Status { NONE, DETECTED, CONNECTED }

    fun status(deviceCount: Int, connectedLinks: List<Boolean>): Status = when {
        deviceCount <= 0 -> Status.NONE
        connectedLinks.any { it } -> Status.CONNECTED
        else -> Status.DETECTED
    }
}
