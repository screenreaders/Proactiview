package pl.screenreaders.metawearables

internal object MetaConnectionDiagnosticPolicy {
    fun canStartCamera(diagnosticInProgress: Boolean, isDiagnosticProbe: Boolean): Boolean =
        !diagnosticInProgress || isDiagnosticProbe

    fun preflight(
        registered: Boolean,
        connectionKnown: Boolean,
        glassesConnected: Boolean,
        cameraPermissionGranted: Boolean?,
    ): MetaWearablesController.DiagnosticResult? = when {
        !registered -> MetaWearablesController.DiagnosticResult.APP_NOT_REGISTERED
        !connectionKnown -> MetaWearablesController.DiagnosticResult.CONNECTION_UNKNOWN
        !glassesConnected -> MetaWearablesController.DiagnosticResult.GLASSES_NOT_CONNECTED
        cameraPermissionGranted == false -> MetaWearablesController.DiagnosticResult.CAMERA_PERMISSION_REQUIRED
        else -> null
    }
}
