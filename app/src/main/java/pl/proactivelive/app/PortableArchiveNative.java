package pl.proactivelive.app;

import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.UUID;

final class PortableArchiveNative {
    static final int VALID = 0;
    static final int INVALID_ARGUMENT = 1;
    static final int INVALID_CONVERSATION_ID = 2;
    static final int INVALID_CONVERSATION_DATE = 3;
    static final int DUPLICATE_CONVERSATION_ID = 4;
    static final int API_KEY_FAILOVER_NONE = 0;
    static final int API_KEY_FAILOVER_TRY_NEXT = 1;
    static final int API_KEY_FAILOVER_EXHAUSTED = 2;

    static {
        System.loadLibrary("vena_archive");
    }

    private PortableArchiveNative() {}

    static int validateConversation(UUID id, long updatedAtMs) {
        if (id == null) return INVALID_ARGUMENT;
        byte[] uuidBytes = ByteBuffer.allocate(16)
                .putLong(id.getMostSignificantBits())
                .putLong(id.getLeastSignificantBits())
                .array();
        return nativeValidateConversationBytes(uuidBytes, updatedAtMs);
    }

    static int validateConversations(UUID[] ids, long[] updatedAtMs) {
        if (ids == null || updatedAtMs == null || ids.length != updatedAtMs.length
                || ids.length > Integer.MAX_VALUE / 16) return INVALID_ARGUMENT;
        ByteBuffer packedUUIDs = ByteBuffer.allocate(ids.length * 16);
        for (UUID id : ids) {
            if (id == null) return INVALID_ARGUMENT;
            packedUUIDs.putLong(id.getMostSignificantBits());
            packedUUIDs.putLong(id.getLeastSignificantBits());
        }
        return nativeValidateConversations(packedUUIDs.array(), updatedAtMs);
    }

    static boolean supportsLanguage(String value) {
        return value != null && (value.isEmpty() || isSupportedLanguageCode(value));
    }

    static boolean isSupportedLanguageCode(String value) {
        return value != null && nativeIsSupportedLanguage(value.getBytes(StandardCharsets.UTF_8));
    }

    static boolean isValidApiKey(String value) {
        return value == null || nativeIsValidApiKey(value.getBytes(StandardCharsets.UTF_8));
    }

    static int liveAPIKeyFailoverDecision(Integer statusCode, boolean setupComplete,
            boolean isResuming, boolean hasNextKey) {
        return nativeLiveAPIKeyFailoverDecision(statusCode != null, statusCode == null ? 0 : statusCode,
                setupComplete, isResuming, hasNextKey);
    }

    static boolean isValidVoiceIdentifier(String value) {
        byte[] utf8 = strictUtf8(value);
        return utf8 != null && nativeIsValidVoiceIdentifier(utf8);
    }

    static boolean isSupportedLiveVideoModel(String value) {
        byte[] utf8 = strictUtf8(value);
        return utf8 != null && nativeIsSupportedLiveVideoModel(utf8);
    }

    private static byte[] strictUtf8(String value) {
        if (value == null) return null;
        for (int index = 0; index < value.length(); index++) {
            char current = value.charAt(index);
            if (Character.isHighSurrogate(current)) {
                if (index + 1 >= value.length() || !Character.isLowSurrogate(value.charAt(index + 1))) return null;
                index++;
            } else if (Character.isLowSurrogate(current)) {
                return null;
            }
        }
        return value.getBytes(StandardCharsets.UTF_8);
    }

    private static native int nativeValidateConversationBytes(byte[] uuidBytes, long updatedAtMs);
    private static native int nativeValidateConversations(byte[] packedUUIDs, long[] updatedAtMs);
    private static native boolean nativeIsSupportedLanguage(byte[] languageUtf8);
    private static native boolean nativeIsValidApiKey(byte[] apiKeyUtf8);
    private static native int nativeLiveAPIKeyFailoverDecision(boolean statusPresent, int statusCode,
            boolean setupComplete, boolean isResuming, boolean hasNextKey);
    private static native boolean nativeIsValidVoiceIdentifier(byte[] voiceUtf8);
    private static native boolean nativeIsSupportedLiveVideoModel(byte[] modelIdUtf8);
}
