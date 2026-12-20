package pl.proactivelive.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import java.util.UUID;
import org.junit.Test;

public final class PortableArchiveNativeTest {
    private static final UUID REGULAR_ID = UUID.fromString("10234567-89ab-4cde-8012-3456789abcde");
    private static final UUID ZERO_ID = UUID.fromString("00000000-0000-0000-0000-000000000000");

    @Test
    public void sharedConversationBatchRejectsDuplicatesAndDateOverflow() {
        assertEquals(PortableArchiveNative.VALID,
                PortableArchiveNative.validateConversations(new UUID[0], new long[0]));
        assertEquals(PortableArchiveNative.VALID,
                PortableArchiveNative.validateConversations(new UUID[] {REGULAR_ID}, new long[] {0}));
        assertEquals(PortableArchiveNative.DUPLICATE_CONVERSATION_ID,
                PortableArchiveNative.validateConversations(new UUID[] {REGULAR_ID, REGULAR_ID}, new long[] {0, 1}));
        assertEquals(PortableArchiveNative.INVALID_CONVERSATION_ID,
                PortableArchiveNative.validateConversations(new UUID[] {ZERO_ID}, new long[] {0}));
        assertEquals(PortableArchiveNative.INVALID_CONVERSATION_DATE,
                PortableArchiveNative.validateConversations(new UUID[] {REGULAR_ID}, new long[] {-62135596800001L}));
    }

    @Test
    public void sharedSettingsPolicyAcceptsGeminiKeyAndSupportedLanguage() {
        assertTrue(PortableArchiveNative.supportsLanguage(""));
        assertTrue(PortableArchiveNative.isSupportedLanguageCode("zh-Hans"));
        assertFalse(PortableArchiveNative.isSupportedLanguageCode("pt-BR"));
        assertTrue(PortableArchiveNative.isValidApiKey(null));
        assertTrue(PortableArchiveNative.isValidApiKey("aB9._~-"));
        assertFalse(PortableArchiveNative.isValidApiKey("bad@key"));
        assertTrue(PortableArchiveNative.isValidVoiceIdentifier(""));
        assertTrue(PortableArchiveNative.isValidVoiceIdentifier("Kore"));
        assertFalse(PortableArchiveNative.isValidVoiceIdentifier(" Kore"));
    }
}
