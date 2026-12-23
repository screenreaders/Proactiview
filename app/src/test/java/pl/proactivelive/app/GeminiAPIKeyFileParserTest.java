package pl.proactivelive.app;

import static org.junit.Assert.assertEquals;

import org.junit.Test;

import java.nio.charset.StandardCharsets;
import java.util.List;

public final class GeminiAPIKeyFileParserTest {
    @Test
    public void parsesOneSyntheticKeyPerLine() {
        List<String> parsed = GeminiAPIKeyFileParser.parse(
                "alpha-key_1\n beta.key~2 \n\n".getBytes(StandardCharsets.UTF_8));
        assertEquals(List.of("alpha-key_1", "beta.key~2"), parsed);
    }

    @Test
    public void parsesSupportedJsonKeyArray() {
        List<String> parsed = GeminiAPIKeyFileParser.parse(
                "{\"apiKeys\":[\"alpha-key_1\",\"beta.key~2\"]}".getBytes(StandardCharsets.UTF_8));
        assertEquals(List.of("alpha-key_1", "beta.key~2"), parsed);
        assertEquals(List.of("alpha-key_1", "beta.key~2"), GeminiAPIKeyFileParser.parse(
                "[\"alpha-key_1\",\"beta.key~2\"]".getBytes(StandardCharsets.UTF_8)));
    }

    @Test
    public void acceptsUtf8BomBeforeKeyList() {
        assertEquals(List.of("alpha-key_1"), GeminiAPIKeyFileParser.parse(
                "\ufeffalpha-key_1".getBytes(StandardCharsets.UTF_8)));
    }

    @Test(expected = IllegalArgumentException.class)
    public void rejectsMalformedUtf8() {
        GeminiAPIKeyFileParser.parse(new byte[] {(byte) 0xc3, 0x28});
    }

    @Test(expected = IllegalArgumentException.class)
    public void rejectsInvalidNativeKeyCharacters() {
        GeminiAPIKeyFileParser.parse("bad@key".getBytes(StandardCharsets.UTF_8));
    }

    @Test(expected = IllegalArgumentException.class)
    public void rejectsOversizedFileEvenWhenPaddingIsIgnored() {
        String padded = "alpha-key_1\n" + " ".repeat(GeminiAPIKeyFileParser.MAXIMUM_FILE_LENGTH) + "\n";
        GeminiAPIKeyFileParser.parse(padded.getBytes(StandardCharsets.UTF_8));
    }

    @Test(expected = IllegalArgumentException.class)
    public void rejectsDuplicateKeys() {
        GeminiAPIKeyFileParser.parse("alpha-key_1\nalpha-key_1".getBytes(StandardCharsets.UTF_8));
    }

    @Test(expected = IllegalArgumentException.class)
    public void rejectsWhitespaceInsideKey() {
        GeminiAPIKeyFileParser.parse("alpha key".getBytes(StandardCharsets.UTF_8));
    }

    @Test(expected = IllegalArgumentException.class)
    public void rejectsMoreThanTenKeys() {
        GeminiAPIKeyFileParser.parse(("a1\na2\na3\na4\na5\na6\na7\na8\na9\na10\na11")
                .getBytes(StandardCharsets.UTF_8));
    }

    @Test(expected = IllegalArgumentException.class)
    public void rejectsJsonWithTrailingContent() {
        GeminiAPIKeyFileParser.parse("{\"apiKeys\":[\"alpha-key_1\"]} trailing"
                .getBytes(StandardCharsets.UTF_8));
    }

    @Test(expected = IllegalArgumentException.class)
    public void rejectsMalformedTopLevelKeyInsteadOfFallingBackToNestedKey() {
        GeminiAPIKeyFileParser.parse("{\"apiKey\":5,\"settings\":{\"apiKey\":\"alpha-key_1\"}}"
                .getBytes(StandardCharsets.UTF_8));
    }
}
