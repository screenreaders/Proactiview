package pl.proactivelive.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.TimeUnit;
import okhttp3.OkHttpClient;
import okhttp3.mockwebserver.Dispatcher;
import okhttp3.mockwebserver.MockResponse;
import okhttp3.mockwebserver.MockWebServer;
import okhttp3.mockwebserver.RecordedRequest;
import org.junit.Test;

public final class GeminiLiveModelCatalogTest {
    @Test
    public void liveCallSetupUsesTheSelectedSharedModel() throws Exception {
        org.json.JSONObject request = GeminiLive.setup(
                "gemini-live-1", "instruction", "", null, false);
        assertEquals("models/gemini-live-1", request.getJSONObject("setup").getString("model"));
    }

    @Test
    public void returnsOnlyModelsSharedByEveryFailoverKeyAndAcceptedBySharedPolicy() throws Exception {
        MockWebServer server = new MockWebServer();
        List<String> keyOrder = new ArrayList<>();
        server.setDispatcher(new Dispatcher() {
            @Override
            public MockResponse dispatch(RecordedRequest request) {
                String key = request.getHeader("x-goog-api-key");
                keyOrder.add(key);
                if ("synthetic_key_one".equals(key)
                        && "one-next".equals(request.getRequestUrl().queryParameter("pageToken"))) {
                    return json("{\"models\":[{\"name\":\"models/gemini-2.5-flash-live\","
                            + "\"displayName\":\"Flash Live\",\"supportedGenerationMethods\":[\"bidiGenerateContent\"]}]}" );
                }
                if ("synthetic_key_one".equals(key)) {
                    return json("{\"models\":["
                            + "{\"name\":\"models/gemini-live-1\",\"displayName\":\"Live One\",\"supportedGenerationMethods\":[\"bidiGenerateContent\"]},"
                            + "{\"name\":\"models/gemini-4-live\",\"displayName\":\"Gemini Four\",\"supportedGenerationMethods\":[\"bidiGenerateContent\"]}],"
                            + "\"nextPageToken\":\"one-next\"}");
                }
                if ("synthetic_key_two".equals(key)) {
                    return json("{\"models\":["
                            + "{\"name\":\"models/gemini-4-live\",\"displayName\":\"Gemini Four Alternate Label\",\"supportedGenerationMethods\":[\"BidiGenerateContent\"]},"
                            + "{\"name\":\"models/gemini-live-1\",\"displayName\":\"Live One\",\"supportedGenerationMethods\":[\"generateContent\"]}]}" );
                }
                return new MockResponse().setResponseCode(401).setBody("{}");
            }
        });
        server.start();
        try {
            GeminiLiveModelCatalog catalog = new GeminiLiveModelCatalog(new OkHttpClient(), server.url("/v1beta/models"));
            List<GeminiLiveModelCatalog.Model> models = catalog.fetchCommonModels(
                    List.of("synthetic_key_one", "synthetic_key_two"));

            assertEquals(List.of(new GeminiLiveModelCatalog.Model("gemini-4-live", "Gemini Four")), models);
            assertEquals(List.of("synthetic_key_one", "synthetic_key_one", "synthetic_key_two"), keyOrder);
            for (int requestIndex = 0; requestIndex < 3; requestIndex++) {
                RecordedRequest request = server.takeRequest(1, TimeUnit.SECONDS);
                assertNull(request.getRequestUrl().queryParameter("key"));
            }
        } finally {
            server.shutdown();
        }
    }

    @Test
    public void liveSetupDiagnosticWaitsForSetupCompleteWithoutSendingMedia() throws Exception {
        MockWebServer server = new MockWebServer();
        java.util.concurrent.atomic.AtomicInteger setupMessages = new java.util.concurrent.atomic.AtomicInteger();
        java.util.concurrent.atomic.AtomicInteger mediaMessages = new java.util.concurrent.atomic.AtomicInteger();
        server.enqueue(new MockResponse().withWebSocketUpgrade(new okhttp3.WebSocketListener() {
            @Override public void onMessage(okhttp3.WebSocket socket, String text) {
                try {
                    org.json.JSONObject message = new org.json.JSONObject(text);
                    if (message.has("setup")) {
                        setupMessages.incrementAndGet();
                        socket.send("{\"setupComplete\":{}}");
                    }
                    else mediaMessages.incrementAndGet();
                } catch (org.json.JSONException malformed) { socket.close(1003, "invalid test message"); }
            }
        }));
        server.start();
        try {
            assertEquals(GeminiLive.DiagnosticResult.SETUP_COMPLETE, GeminiLive.setupDiagnostic(
                    new OkHttpClient(), server.url("/ws"), List.of("synthetic_key"), 2, TimeUnit.SECONDS));
            assertEquals(1, setupMessages.get());
            assertEquals(0, mediaMessages.get());
        } finally { server.shutdown(); }
    }

    private static MockResponse json(String body) {
        return new MockResponse().setResponseCode(200).setHeader("Content-Type", "application/json").setBody(body);
    }
}
