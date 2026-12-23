package pl.proactivelive.app;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import org.json.JSONTokener;

import java.nio.ByteBuffer;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Set;

final class GeminiAPIKeyFileParser {
    static final int MAXIMUM_KEY_COUNT = 10;
    static final int MAXIMUM_FILE_LENGTH = 64 * 1024;
    private static final int MAXIMUM_KEY_LENGTH = 4_096;

    private GeminiAPIKeyFileParser() {}

    static List<String> parse(byte[] data) {
        if (data == null || data.length > MAXIMUM_FILE_LENGTH) throw invalid();
        final String text;
        try {
            text = StandardCharsets.UTF_8.newDecoder()
                    .onMalformedInput(CodingErrorAction.REPORT)
                    .onUnmappableCharacter(CodingErrorAction.REPORT)
                    .decode(ByteBuffer.wrap(data)).toString();
        } catch (CharacterCodingException error) {
            throw invalid();
        }
        String body = text.startsWith("\ufeff") ? text.substring(1) : text;
        String trimmed = body.trim();
        if (trimmed.isEmpty()) throw invalid();
        if (trimmed.startsWith("[") || trimmed.startsWith("{")) {
            try {
                JSONTokener tokener = new JSONTokener(trimmed);
                Object value = tokener.nextValue();
                if (tokener.nextClean() != 0) throw invalid();
                if (value instanceof JSONArray array) return normalize(jsonArray(array));
                if (value instanceof JSONObject object) return normalize(jsonObject(object));
                throw invalid();
            } catch (JSONException error) {
                throw invalid();
            }
        }
        String[] lines = body.split("\\R", -1);
        List<String> keys = new ArrayList<>();
        for (String line : lines) {
            String key = line.trim();
            if (!key.isEmpty()) keys.add(key);
        }
        return normalize(keys);
    }

    static List<String> normalize(List<String> values) {
        if (values == null || values.isEmpty() || values.size() > MAXIMUM_KEY_COUNT) throw invalid();
        List<String> keys = new ArrayList<>(values.size());
        Set<String> seen = new HashSet<>();
        for (String value : values) {
            if (value == null) throw invalid();
            String key = value.trim();
            if (key.isEmpty() || key.length() > MAXIMUM_KEY_LENGTH || !PortableArchiveNative.isValidApiKey(key)
                    || !seen.add(key)) throw invalid();
            keys.add(key);
        }
        return List.copyOf(keys);
    }

    private static List<String> jsonArray(JSONArray array) throws JSONException {
        List<String> values = new ArrayList<>();
        for (int index = 0; index < array.length(); index++) {
            Object item = array.get(index);
            if (!(item instanceof String key)) throw invalid();
            values.add(key);
        }
        return values;
    }

    private static List<String> jsonObject(JSONObject object) throws JSONException {
        if (object.has("apiKeys")) {
            Object multiple = object.opt("apiKeys");
            if (!(multiple instanceof JSONArray array)) throw invalid();
            return jsonArray(array);
        }
        if (object.has("apiKey")) {
            Object one = object.opt("apiKey");
            if (!(one instanceof String key)) throw invalid();
            return List.of(key);
        }
        if (object.has("settings")) {
            Object settings = object.opt("settings");
            if (!(settings instanceof JSONObject nested) || !nested.has("apiKey")) throw invalid();
            Object nestedKey = nested.opt("apiKey");
            if (!(nestedKey instanceof String key)) throw invalid();
            return List.of(key);
        }
        throw invalid();
    }

    private static IllegalArgumentException invalid() {
        return new IllegalArgumentException("Invalid API key file");
    }
}
