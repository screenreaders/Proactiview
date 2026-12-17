package pl.proactivelive.app;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

public final class MetaRegistrationPolicyTest {
    @Test
    public void showsUnregistrationOnlyForConfirmedRegistration() {
        assertTrue(MetaRegistrationPolicy.shouldShowUnregistration(
                WearablesIntegration.RegistrationState.REGISTERED));
        assertFalse(MetaRegistrationPolicy.shouldShowUnregistration(
                WearablesIntegration.RegistrationState.UNREGISTERED));
        assertFalse(MetaRegistrationPolicy.shouldShowUnregistration(
                WearablesIntegration.RegistrationState.UNKNOWN));
        assertFalse(MetaRegistrationPolicy.shouldShowUnregistration(
                WearablesIntegration.RegistrationState.REGISTERING));
        assertFalse(MetaRegistrationPolicy.shouldShowUnregistration(
                WearablesIntegration.RegistrationState.UNREGISTERING));
    }

    @Test
    public void clearsCameraPermissionOnlyAfterConfirmedUnregistration() {
        assertTrue(MetaRegistrationPolicy.shouldClearCameraPermission(
                WearablesIntegration.RegistrationState.UNREGISTERED));
        assertFalse(MetaRegistrationPolicy.shouldClearCameraPermission(
                WearablesIntegration.RegistrationState.UNKNOWN));
        assertFalse(MetaRegistrationPolicy.shouldClearCameraPermission(
                WearablesIntegration.RegistrationState.REGISTERING));
        assertFalse(MetaRegistrationPolicy.shouldClearCameraPermission(
                WearablesIntegration.RegistrationState.REGISTERED));
        assertFalse(MetaRegistrationPolicy.shouldClearCameraPermission(
                WearablesIntegration.RegistrationState.UNREGISTERING));
    }
}
