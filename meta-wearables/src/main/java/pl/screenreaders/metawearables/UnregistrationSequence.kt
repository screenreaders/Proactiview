package pl.screenreaders.metawearables

internal suspend fun <T> runAfterCameraStop(
    stopCamera: suspend () -> Unit,
    startUnregistration: () -> T,
): T {
    stopCamera()
    return startUnregistration()
}
