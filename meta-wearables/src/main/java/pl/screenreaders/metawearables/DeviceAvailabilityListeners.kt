package pl.screenreaders.metawearables

internal class DeviceAvailabilityListeners {
    @Volatile private var primary: ((Boolean) -> Unit)? = null
    @Volatile private var diagnostic: ((Boolean) -> Unit)? = null

    fun setPrimary(listener: (Boolean) -> Unit) {
        primary = listener
    }

    fun clearPrimary() {
        primary = null
    }

    fun setDiagnostic(listener: (Boolean) -> Unit) {
        diagnostic = listener
    }

    fun clearDiagnostic() {
        diagnostic = null
    }

    fun publish(connected: Boolean) {
        primary?.invoke(connected)
        diagnostic?.invoke(connected)
    }
}
