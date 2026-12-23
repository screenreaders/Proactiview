package pl.proactivelive.app;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.List;

final class GeminiAPIKeyImport {
    private static final int BUFFER_SIZE = 4096;

    private GeminiAPIKeyImport() { }

    static List<String> prepare(InputStream input, List<String> existing, GeminiAPIKeyValidator validator)
            throws IOException {
        if (input == null || validator == null) throw new IOException("API key import is unavailable");
        byte[] bytes = readBounded(input);
        final List<String> imported;
        try {
            imported = GeminiAPIKeyFileParser.parse(bytes);
        } catch (IllegalArgumentException error) {
            throw new IOException("Invalid API key file");
        }
        List<String> current = existing == null || existing.isEmpty()
                ? List.of()
                : GeminiAPIKeyFileParser.normalize(existing);
        List<String> candidates = new ArrayList<>(current.size() + imported.size());
        candidates.addAll(current);
        candidates.addAll(imported);
        List<String> normalizedCandidates = GeminiAPIKeyFileParser.normalize(candidates);
        validator.validateAll(imported);
        return normalizedCandidates;
    }

    private static byte[] readBounded(InputStream input) throws IOException {
        ByteArrayOutputStream output = new ByteArrayOutputStream();
        byte[] buffer = new byte[BUFFER_SIZE];
        int total = 0;
        int count;
        while ((count = input.read(buffer)) != -1) {
            if (count == 0) {
                int value = input.read();
                if (value == -1) break;
                if (++total > GeminiAPIKeyFileParser.MAXIMUM_FILE_LENGTH) {
                    throw new IOException("API key file is too large");
                }
                output.write(value);
                continue;
            }
            total += count;
            if (total > GeminiAPIKeyFileParser.MAXIMUM_FILE_LENGTH) {
                throw new IOException("API key file is too large");
            }
            output.write(buffer, 0, count);
        }
        return output.toByteArray();
    }
}
