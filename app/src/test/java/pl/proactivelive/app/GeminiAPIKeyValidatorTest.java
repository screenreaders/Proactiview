package pl.proactivelive.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertThrows;

import java.io.IOException;
import java.util.List;
import java.util.concurrent.TimeUnit;

import okhttp3.OkHttpClient;
import okhttp3.mockwebserver.MockResponse;
import okhttp3.mockwebserver.MockWebServer;
import okhttp3.mockwebserver.RecordedRequest;
import org.junit.Test;

public final class GeminiAPIKeyValidatorTest {
    @Test
    public void validatesEveryKeyAcrossCatalogPagesUsingHeaderOnly() throws Exception {
        MockWebServer server = new MockWebServer();
        server.enqueue(new MockResponse().setResponseCode(200).setBody(
                "{\"models\":[{\"name\":\"models/other-model\",\"displayName\":\"Other\","
                        + "\"supportedGenerationMethods\":[\"generateContent\"]}],\"nextPageToken\":\"next\"}"));
        server.enqueue(new MockResponse().setResponseCode(200).setBody(
                "{\"models\":[{\"name\":\"models/gemini-4-live\",\"displayName\":\"Gemini Live\","
                        + "\"supportedGenerationMethods\":[\"bidiGenerateContent\"]}]}"));
        server.enqueue(new MockResponse().setResponseCode(200).setBody(
                "{\"models\":[{\"name\":\"models/gemini-4-live\",\"displayName\":\"Gemini Live\","
                        + "\"supportedGenerationMethods\":[\"bidiGenerateContent\"]}]}"));
        server.start();
        try {
            GeminiAPIKeyValidator validator = new GeminiAPIKeyValidator(
                    new OkHttpClient(), server.url("/v1beta/models"));
            validator.validateAll(List.of("synthetic_key_one", "synthetic_key_two"));

            RecordedRequest firstPage = server.takeRequest(1, TimeUnit.SECONDS);
            RecordedRequest secondPage = server.takeRequest(1, TimeUnit.SECONDS);
            RecordedRequest secondKey = server.takeRequest(1, TimeUnit.SECONDS);
            assertEquals("synthetic_key_one", firstPage.getHeader("x-goog-api-key"));
            assertEquals("next", secondPage.getRequestUrl().queryParameter("pageToken"));
            assertEquals("synthetic_key_one", secondPage.getHeader("x-goog-api-key"));
            assertEquals("synthetic_key_two", secondKey.getHeader("x-goog-api-key"));
            assertNull(firstPage.getRequestUrl().queryParameter("key"));
            assertNull(secondPage.getRequestUrl().queryParameter("key"));
            assertNull(secondKey.getRequestUrl().queryParameter("key"));
        } finally {
            server.shutdown();
        }
    }

    @Test
    public void rejectsWholeImportWhenAnyKeyCannotAccessLiveModelCatalog() throws Exception {
        MockWebServer server = new MockWebServer();
        server.enqueue(new MockResponse().setResponseCode(200).setBody(
                "{\"models\":[{\"name\":\"models/gemini-4-live\",\"displayName\":\"Gemini Live\","
                        + "\"supportedGenerationMethods\":[\"bidiGenerateContent\"]}]}"));
        server.enqueue(new MockResponse().setResponseCode(403).setBody("{\"error\":{\"message\":\"redacted\"}}"));
        server.start();
        try {
            GeminiAPIKeyValidator validator = new GeminiAPIKeyValidator(
                    new OkHttpClient(), server.url("/v1beta/models"));
            assertThrows(IOException.class,
                    () -> validator.validateAll(List.of("synthetic_key_one", "synthetic_key_two")));
            assertEquals("synthetic_key_one", server.takeRequest(1, TimeUnit.SECONDS)
                    .getHeader("x-goog-api-key"));
            assertEquals("synthetic_key_two", server.takeRequest(1, TimeUnit.SECONDS)
                    .getHeader("x-goog-api-key"));
        } finally {
            server.shutdown();
        }
    }

    @Test
    public void rejectsCatalogWithBidiModelNotUsedByAndroidTransport() throws Exception {
        MockWebServer server = new MockWebServer();
        server.enqueue(new MockResponse().setResponseCode(200).setBody(
                "{\"models\":[{\"name\":\"models/gemini-live-1\",\"displayName\":\"Gemini Live\","
                        + "\"supportedGenerationMethods\":[\"bidiGenerateContent\"]}]}"));
        server.start();
        try {
            GeminiAPIKeyValidator validator = new GeminiAPIKeyValidator(
                    new OkHttpClient(), server.url("/v1beta/models"));
            assertThrows(IOException.class, () -> validator.validateAll(List.of("synthetic_key_one")));
        } finally {
            server.shutdown();
        }
    }

    @Test
    public void rejectsCatalogWithoutCompatibleBidiModel() throws Exception {
        MockWebServer server = new MockWebServer();
        server.enqueue(new MockResponse().setResponseCode(200).setBody(
                "{\"models\":[{\"name\":\"models/gemini-live-1\",\"displayName\":\"Gemini Live\","
                        + "\"supportedGenerationMethods\":[\"generateContent\"]}]}"));
        server.start();
        try {
            GeminiAPIKeyValidator validator = new GeminiAPIKeyValidator(
                    new OkHttpClient(), server.url("/v1beta/models"));
            assertThrows(IOException.class, () -> validator.validateAll(List.of("synthetic_key_one")));
        } finally {
            server.shutdown();
        }
    }
}
