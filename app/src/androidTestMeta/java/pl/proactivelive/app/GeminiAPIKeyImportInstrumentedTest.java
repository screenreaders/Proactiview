package pl.proactivelive.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertThrows;

import androidx.test.ext.junit.runners.AndroidJUnit4;

import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.concurrent.TimeUnit;

import okhttp3.OkHttpClient;
import okhttp3.mockwebserver.MockResponse;
import okhttp3.mockwebserver.MockWebServer;
import okhttp3.mockwebserver.RecordedRequest;
import okhttp3.tls.HandshakeCertificates;
import okhttp3.tls.HeldCertificate;
import org.junit.Test;
import org.junit.runner.RunWith;

@RunWith(AndroidJUnit4.class)
public final class GeminiAPIKeyImportInstrumentedTest {
    private static final String VALID_MODELS = "{\"models\":[{\"name\":\"models/gemini-4-live\","
            + "\"displayName\":\"Gemini Live\",\"supportedGenerationMethods\":[\"bidiGenerateContent\"]}]}";

    @Test
    public void validatesEveryImportedKeyAndKeepsExistingKeysFirst() throws Exception {
        try (TestServer fixture = startServer()) {
            fixture.server().enqueue(new MockResponse().setResponseCode(200).setBody(VALID_MODELS));
            fixture.server().enqueue(new MockResponse().setResponseCode(200).setBody(VALID_MODELS));
            List<String> existing = List.of("synthetic_existing_key");
            List<String> imported = importKeys(fixture, existing,
                    "synthetic_new_key_one\nsynthetic_new_key_two");
            assertEquals(List.of("synthetic_existing_key", "synthetic_new_key_one", "synthetic_new_key_two"), imported);
            RecordedRequest first = fixture.server().takeRequest(1, TimeUnit.SECONDS);
            RecordedRequest second = fixture.server().takeRequest(1, TimeUnit.SECONDS);
            assertEquals("synthetic_new_key_one", first.getHeader("x-goog-api-key"));
            assertEquals("synthetic_new_key_two", second.getHeader("x-goog-api-key"));
            assertNull(first.getRequestUrl().queryParameter("key"));
            assertNull(second.getRequestUrl().queryParameter("key"));
            assertEquals(List.of("synthetic_existing_key"), existing);
        }
    }

    @Test
    public void rejectsWholeImportWhenAnyKeyFailsValidation() throws Exception {
        try (TestServer fixture = startServer()) {
            fixture.server().enqueue(new MockResponse().setResponseCode(200).setBody(VALID_MODELS));
            fixture.server().enqueue(new MockResponse().setResponseCode(403).setBody("{}"));
            List<String> existing = List.of("synthetic_existing_key");
            assertThrows(IOException.class, () -> importKeys(fixture, existing,
                    "synthetic_new_key_one\nsynthetic_new_key_two"));
            assertEquals("synthetic_new_key_one", fixture.server().takeRequest(1, TimeUnit.SECONDS)
                    .getHeader("x-goog-api-key"));
            assertEquals("synthetic_new_key_two", fixture.server().takeRequest(1, TimeUnit.SECONDS)
                    .getHeader("x-goog-api-key"));
            assertEquals(List.of("synthetic_existing_key"), existing);
        }
    }

    @Test
    public void rejectsDuplicateExistingKeyBeforeNetworkRequest() throws Exception {
        try (TestServer fixture = startServer()) {
            List<String> existing = List.of("synthetic_existing_key");
            assertThrows(IllegalArgumentException.class,
                    () -> importKeys(fixture, existing, "synthetic_existing_key"));
            assertNull(fixture.server().takeRequest(250, TimeUnit.MILLISECONDS));
            assertEquals(List.of("synthetic_existing_key"), existing);
        }
    }

    private static List<String> importKeys(TestServer fixture, List<String> existing, String text)
            throws IOException {
        return GeminiAPIKeyImport.prepare(
                new ByteArrayInputStream(text.getBytes(StandardCharsets.UTF_8)), existing,
                new GeminiAPIKeyValidator(fixture.client(), fixture.server().url("/v1beta/models")));
    }

    private static TestServer startServer() throws Exception {
        HeldCertificate certificate = new HeldCertificate.Builder()
                .commonName("localhost")
                .addSubjectAlternativeName("localhost")
                .build();
        HandshakeCertificates serverCertificates = new HandshakeCertificates.Builder()
                .heldCertificate(certificate)
                .build();
        HandshakeCertificates clientCertificates = new HandshakeCertificates.Builder()
                .addTrustedCertificate(certificate.certificate())
                .build();
        MockWebServer server = new MockWebServer();
        server.useHttps(serverCertificates.sslSocketFactory(), false);
        server.start();
        OkHttpClient client = new OkHttpClient.Builder()
                .sslSocketFactory(clientCertificates.sslSocketFactory(), clientCertificates.trustManager())
                .build();
        return new TestServer(server, client);
    }

    private record TestServer(MockWebServer server, OkHttpClient client) implements AutoCloseable {
        @Override public void close() throws IOException { server.shutdown(); }
    }
}
