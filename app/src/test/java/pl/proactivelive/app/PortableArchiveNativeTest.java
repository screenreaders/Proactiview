package pl.proactivelive.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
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

    @Test
    public void sharedLiveVideoModelPolicyMatchesCanonicalCorpus() throws Exception {
        Path caseFile = Path.of(System.getProperty("vena.live.videoModelCaseFile"));
        List<String> lines = Files.readAllLines(caseFile, StandardCharsets.UTF_8);
        assertEquals("case,id_hex,expected", lines.get(0));
        List<String> caseIds = new ArrayList<>();
        for (String line : lines.subList(1, lines.size())) {
            String[] fields = line.split(",", -1);
            assertEquals(3, fields.length);
            caseIds.add(fields[0]);
            byte[] bytes = fields[1].equals("-")
                    ? new byte[0]
                    : java.util.HexFormat.of().parseHex(fields[1]);
            String modelId = new String(bytes, StandardCharsets.UTF_8);
            assertEquals(fields[0], "1".equals(fields[2]),
                    PortableArchiveNative.isSupportedLiveVideoModel(modelId));
        }
        assertEquals(List.of("allows_gemini_live_1", "allows_gemini_4_live", "rejects_unknown_live",
                "rejects_unconfirmed_flash", "rejects_model_prefix", "rejects_case_variant",
                "rejects_embedded_nul", "rejects_empty"), caseIds);
    }

    @Test
    public void sharedLiveApiKeyFailoverMatchesCanonicalCorpus() throws Exception {
        Path caseFile = Path.of(System.getProperty("vena.live.apiKeyFailoverCaseFile"));
        List<String> lines = Files.readAllLines(caseFile, StandardCharsets.UTF_8);
        assertEquals("id,status_present,status_code,setup_complete,is_resuming,has_next_key,expected", lines.get(0));
        List<String> caseIds = new ArrayList<>();
        for (String line : lines.subList(1, lines.size())) {
            String[] fields = line.split(",", -1);
            assertEquals(7, fields.length);
            caseIds.add(fields[0]);
            Integer statusCode = "1".equals(fields[1]) ? Integer.valueOf(fields[2]) : null;
            int expected = switch (fields[6]) {
                case "try_next" -> PortableArchiveNative.API_KEY_FAILOVER_TRY_NEXT;
                case "exhausted" -> PortableArchiveNative.API_KEY_FAILOVER_EXHAUSTED;
                case "none" -> PortableArchiveNative.API_KEY_FAILOVER_NONE;
                default -> throw new AssertionError("Unknown expected failover result");
            };
            int actual = PortableArchiveNative.liveAPIKeyFailoverDecision(statusCode,
                    "1".equals(fields[3]), "1".equals(fields[4]), "1".equals(fields[5]));
            assertEquals(fields[0], expected, actual);
        }
        assertEquals(List.of("pre_setup_402_with_next", "pre_setup_402_exhausted", "post_setup_402",
                "resumption_402", "unauthorized_401", "forbidden_403", "quota_429", "server_500",
                "missing_status", "setup_and_resume_402"), caseIds);
    }
}
