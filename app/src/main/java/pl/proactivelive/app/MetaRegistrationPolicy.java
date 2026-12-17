package pl.proactivelive.app;

public final class MetaRegistrationPolicy {
    private MetaRegistrationPolicy() { }

    public static boolean shouldShowUnregistration(WearablesIntegration.RegistrationState state) {
        return state == WearablesIntegration.RegistrationState.REGISTERED;
    }

    public static boolean shouldClearCameraPermission(WearablesIntegration.RegistrationState state) {
        return state == WearablesIntegration.RegistrationState.UNREGISTERED;
    }
}
