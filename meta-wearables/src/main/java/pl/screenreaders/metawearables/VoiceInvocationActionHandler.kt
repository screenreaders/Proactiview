package pl.screenreaders.metawearables

import com.meta.wearable.dat.core.voiceinvocations.types.actions.LaunchApp

/** Handles one Meta LaunchApp action and acknowledges the outcome. */
internal class VoiceInvocationActionHandler(
    private val onLaunchApp: () -> Boolean,
) {
    suspend fun handle(action: LaunchApp): Boolean {
        val launchAccepted = try {
            onLaunchApp()
        } catch (_: Exception) {
            false
        }
        val responseDelivered = try {
            if (launchAccepted) {
                action.responseHandle.sendSuccess(null)
            } else {
                action.responseHandle.sendFailure(null)
            }
        } catch (_: Exception) {
            false
        }
        return launchAccepted && responseDelivered
    }
}
