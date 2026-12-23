package pl.proactivelive.app;

import java.io.IOException;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import okhttp3.HttpUrl;
import okhttp3.OkHttpClient;
import okhttp3.Request;
import okhttp3.Response;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

final class GeminiLiveModelCatalog {
    private static final String INVALID_RESPONSE = "Gemini returned an invalid live-model catalog";

    record Model(String id, String displayName) { }

    private final OkHttpClient client;
    private final HttpUrl endpoint;

    GeminiLiveModelCatalog(OkHttpClient client, HttpUrl endpoint) {
        this.client = client;
        this.endpoint = endpoint;
    }

    List<Model> fetchCommonModels(List<String> apiKeys) throws IOException {
        final List<String> normalizedKeys;
        try {
            normalizedKeys = GeminiAPIKeyFileParser.normalize(apiKeys);
        } catch (IllegalArgumentException invalidKeys) {
            throw new IOException("Gemini live-model catalog requires a valid API-key ring");
        }

        Set<String> commonIds = null;
        Map<String, Model> firstKeyModels = null;
        for (String apiKey : normalizedKeys) {
            Map<String, Model> available = fetchForKey(apiKey);
            if (commonIds == null) {
                commonIds = new LinkedHashSet<>(available.keySet());
                firstKeyModels = available;
            } else {
                commonIds.retainAll(available.keySet());
            }
        }

        List<Model> common = new ArrayList<>();
        if (commonIds != null && firstKeyModels != null) {
            for (String id : commonIds) {
                Model model = firstKeyModels.get(id);
                if (model != null) common.add(model);
            }
        }
        common.sort((left, right) -> left.id().compareTo(right.id()));
        return List.copyOf(common);
    }

    private Map<String, Model> fetchForKey(String apiKey) throws IOException {
        Map<String, Model> modelsById = new LinkedHashMap<>();
        Set<String> seenPageTokens = new HashSet<>();
        String pageToken = null;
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
                if (!response.isSuccessful() || response.body() == null) {
                    throw new IOException("Gemini live-model catalog request failed");
                }
                try {
                    page = new JSONObject(response.body().string());
                } catch (JSONException malformed) {
                    throw invalidResponse();
                }
            }

            JSONArray entries = optionalArray(page, "models");
            if (entries != null) {
                for (int index = 0; index < entries.length(); index++) {
                    JSONObject item = entries.optJSONObject(index);
                    if (item == null) throw invalidResponse();
                    String fullName = optionalString(item, "name");
                    String displayName = optionalString(item, "displayName");
                    JSONArray methods = optionalArray(item, "supportedGenerationMethods");
                    if (fullName == null || !fullName.startsWith("models/")
                            || displayName == null || displayName.trim().isEmpty() || methods == null) continue;
                    String id = fullName.substring("models/".length());
                    if (!PortableArchiveNative.isSupportedLiveVideoModel(id) || !supportsBidi(methods)) continue;
                    modelsById.putIfAbsent(id, new Model(id, displayName));
                }
            }

            pageToken = optionalString(page, "nextPageToken");
            if (pageToken != null && pageToken.isEmpty()) pageToken = null;
            if (pageToken != null && !seenPageTokens.add(pageToken)) throw invalidResponse();
        } while (pageToken != null);
        return modelsById;
    }

    private static JSONArray optionalArray(JSONObject object, String key) throws IOException {
        if (!object.has(key) || object.isNull(key)) return null;
        Object value = object.opt(key);
        if (!(value instanceof JSONArray array)) throw invalidResponse();
        return array;
    }

    private static String optionalString(JSONObject object, String key) throws IOException {
        if (!object.has(key) || object.isNull(key)) return null;
        Object value = object.opt(key);
        if (!(value instanceof String text)) throw invalidResponse();
        return text;
    }

    private static boolean supportsBidi(JSONArray methods) throws IOException {
        for (int index = 0; index < methods.length(); index++) {
            Object method = methods.opt(index);
            if (!(method instanceof String text)) throw invalidResponse();
            if ("bidiGenerateContent".equalsIgnoreCase(text)) return true;
        }
        return false;
    }

    private static IOException invalidResponse() {
        return new IOException(INVALID_RESPONSE);
    }
}
