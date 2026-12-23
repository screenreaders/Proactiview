package pl.proactivelive.app;

import java.io.IOException;
import java.util.HashSet;
import java.util.List;
import java.util.Set;

import okhttp3.HttpUrl;
import okhttp3.OkHttpClient;
import okhttp3.Request;
import okhttp3.Response;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

final class GeminiAPIKeyValidator {
    static final String REQUIRED_MODEL_ID = "gemini-4-live";
    private static final String VALIDATION_FAILED = "Gemini API key validation failed";

    private final OkHttpClient client;
    private final HttpUrl endpoint;

    GeminiAPIKeyValidator(OkHttpClient client, HttpUrl endpoint) {
        this.client = client;
        this.endpoint = endpoint;
    }

    void validateAll(List<String> keys) throws IOException {
        final List<String> normalized;
        try {
            normalized = GeminiAPIKeyFileParser.normalize(keys);
        } catch (IllegalArgumentException error) {
            throw invalidResponse();
        }
        for (String key : normalized) validateOne(key);
    }

    private void validateOne(String apiKey) throws IOException {
        String pageToken = null;
        Set<String> seenTokens = new HashSet<>();
        boolean compatibleModelFound = false;
        do {
            HttpUrl.Builder url = endpoint.newBuilder().setQueryParameter("pageSize", "1000");
            if (pageToken != null) url.setQueryParameter("pageToken", pageToken);
            Request request = new Request.Builder()
                    .url(url.build())
                    .header("x-goog-api-key", apiKey)
                    .get()
                    .build();
            final JSONObject page;
            try (Response response = client.newCall(request).execute()) {
                if (!response.isSuccessful() || response.body() == null) throw invalidResponse();
                page = new JSONObject(response.body().string());
            } catch (JSONException | RuntimeException error) {
                throw invalidResponse();
            }
            JSONArray models;
            try {
                if (page.has("models") && page.opt("models") != JSONObject.NULL
                        && !(page.opt("models") instanceof JSONArray)) throw invalidResponse();
                models = page.optJSONArray("models");
                if (models != null) {
                    for (int index = 0; index < models.length(); index++) {
                        JSONObject model = models.optJSONObject(index);
                        if (model == null) throw invalidResponse();
                        String name = optionalString(model, "name");
                        String displayName = optionalString(model, "displayName");
                        JSONArray methods = optionalStringArray(model, "supportedGenerationMethods");
                        if (name == null || !name.startsWith("models/") || displayName == null
                                || displayName.trim().isEmpty() || methods == null) continue;
                        String modelId = name.substring("models/".length());
                        if (!REQUIRED_MODEL_ID.equals(modelId)) continue;
                        for (int method = 0; method < methods.length(); method++) {
                            if ("bidiGenerateContent".equalsIgnoreCase(methods.getString(method))) {
                                compatibleModelFound = true;
                                break;
                            }
                        }
                    }
                }
                pageToken = optionalString(page, "nextPageToken");
            } catch (JSONException error) {
                throw invalidResponse();
            }
            if (pageToken != null && !pageToken.isEmpty() && !seenTokens.add(pageToken)) {
                throw invalidResponse();
            }
            if (pageToken != null && pageToken.isEmpty()) pageToken = null;
        } while (pageToken != null);
        if (!compatibleModelFound) throw invalidResponse();
    }

    private static String optionalString(JSONObject object, String key) throws JSONException, IOException {
        if (!object.has(key) || object.opt(key) == JSONObject.NULL) return null;
        Object value = object.opt(key);
        if (!(value instanceof String text)) throw invalidResponse();
        return text;
    }

    private static JSONArray optionalStringArray(JSONObject object, String key) throws JSONException, IOException {
        if (!object.has(key) || object.opt(key) == JSONObject.NULL) return null;
        Object value = object.opt(key);
        if (!(value instanceof JSONArray array)) throw invalidResponse();
        for (int index = 0; index < array.length(); index++) {
            if (!(array.get(index) instanceof String)) throw invalidResponse();
        }
        return array;
    }

    private static IOException invalidResponse() {
        return new IOException(VALIDATION_FAILED);
    }
}
