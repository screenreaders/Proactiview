package pl.proactivelive.app;

import static org.junit.Assert.assertEquals;

import java.util.List;

import org.junit.Test;

public final class ApiKeyStoreKeyringOrderTest {
    @Test
    public void replacingPrimaryPreservesFallbackKeysAndDoesNotExceedLimit() {
        assertEquals(List.of("synthetic_new_key", "synthetic_second_key", "synthetic_third_key"),
                ApiKeyStore.withPrimary(List.of("synthetic_old_key", "synthetic_second_key", "synthetic_third_key"),
                        "synthetic_new_key"));
    }

    @Test
    public void selectingExistingFallbackMovesItFirstWithoutDuplicatingIt() {
        assertEquals(List.of("synthetic_second_key", "synthetic_first_key", "synthetic_third_key"),
                ApiKeyStore.withPrimary(List.of("synthetic_first_key", "synthetic_second_key", "synthetic_third_key"),
                        "synthetic_second_key"));
    }

    @Test
    public void emptyPrimaryRemovesAllStoredKeys() {
        assertEquals(List.of(), ApiKeyStore.withPrimary(
                List.of("synthetic_first_key", "synthetic_second_key"), ""));
    }

    @Test
    public void promotingSuccessfulFallbackPreservesTheRemainingOrder() {
        assertEquals(List.of("synthetic_second_key", "synthetic_first_key", "synthetic_third_key"),
                ApiKeyStore.withPromoted(List.of("synthetic_first_key", "synthetic_second_key", "synthetic_third_key"),
                        "synthetic_second_key"));
    }
}
