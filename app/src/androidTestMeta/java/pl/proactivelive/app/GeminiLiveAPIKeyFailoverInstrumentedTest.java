package pl.proactivelive.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import androidx.test.ext.junit.runners.AndroidJUnit4;

import java.util.List;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;

import okhttp3.HttpUrl;
import okhttp3.OkHttpClient;
import okhttp3.WebSocket;
import okhttp3.WebSocketListener;
import okhttp3.mockwebserver.MockResponse;
import okhttp3.mockwebserver.MockWebServer;
import okhttp3.mockwebserver.RecordedRequest;
import okhttp3.tls.HandshakeCertificates;
import okhttp3.tls.HeldCertificate;
import org.junit.Test;
import org.junit.runner.RunWith;

@RunWith(AndroidJUnit4.class)
public final class GeminiLiveAPIKeyFailoverInstrumentedTest {
    @Test
    public void handshake402UsesNextKeyAndCompletesSetup() throws Exception {
        TestServer fixture = startServer();
        CountDownLatch connected = new CountDownLatch(1);
        AtomicInteger ended = new AtomicInteger(0);
        AtomicInteger acceptedIndex = new AtomicInteger(-1);
        fixture.server().enqueue(new MockResponse().setResponseCode(402));
        fixture.server().enqueue(webSocket((socket, message) -> socket.send("{\"setupComplete\":{}}")));
        GeminiLive live = newLive(fixture, listener(connected, ended, acceptedIndex));
        try {
            live.start(List.of("synthetic_key_one", "synthetic_key_two"));
            assertTrue("second-key setup did not complete", connected.await(5, TimeUnit.SECONDS));
            RecordedRequest first = fixture.server().takeRequest(1, TimeUnit.SECONDS);
            RecordedRequest second = fixture.server().takeRequest(1, TimeUnit.SECONDS);
            assertEquals("synthetic_key_one", first.getRequestUrl().queryParameter("key"));
            assertEquals("synthetic_key_two", second.getRequestUrl().queryParameter("key"));
            assertEquals(1, acceptedIndex.get());
            assertEquals(0, ended.get());
        } finally {
            live.close();
            fixture.server().shutdown();
        }
    }

    @Test
    public void non402HandshakeErrorsNeverRotateKeys() throws Exception {
        TestServer fixture = startServer();
        try {
            for (int code : new int[]{401, 403, 429, 500}) {
                CountDownLatch ended = new CountDownLatch(1);
                AtomicInteger status = new AtomicInteger(0);
                fixture.server().enqueue(new MockResponse().setResponseCode(code));
                GeminiLive live = newLive(fixture,
                        listener(new CountDownLatch(1), ended, status));
                try {
                    live.start(List.of("synthetic_key_one", "synthetic_key_two"));
                    assertTrue("handshake error did not finish: " + code,
                            ended.await(5, TimeUnit.SECONDS));
                    assertEquals("synthetic_key_one", fixture.server().takeRequest(1, TimeUnit.SECONDS)
                            .getRequestUrl().queryParameter("key"));
                    assertNull(fixture.server().takeRequest(250, TimeUnit.MILLISECONDS));
                } finally {
                    live.close();
                }
            }
        } finally {
            fixture.server().shutdown();
        }
    }

    @Test
    public void allHandshake402ResponsesEndWithoutLeakingKeys() throws Exception {
        TestServer fixture = startServer();
        CountDownLatch ended = new CountDownLatch(1);
        AtomicInteger status = new AtomicInteger(0);
        fixture.server().enqueue(new MockResponse().setResponseCode(402));
        fixture.server().enqueue(new MockResponse().setResponseCode(402));
        GeminiLive live = newLive(fixture, listener(new CountDownLatch(1), ended, status));
        try {
            live.start(List.of("synthetic_key_one", "synthetic_key_two"));
            assertTrue("exhausted handshake did not finish", ended.await(5, TimeUnit.SECONDS));
            assertEquals(R.string.call_api_error, status.get());
            assertEquals("synthetic_key_one", fixture.server().takeRequest(1, TimeUnit.SECONDS)
                    .getRequestUrl().queryParameter("key"));
            assertEquals("synthetic_key_two", fixture.server().takeRequest(1, TimeUnit.SECONDS)
                    .getRequestUrl().queryParameter("key"));
            assertNull(fixture.server().takeRequest(250, TimeUnit.MILLISECONDS));
        } finally {
            live.close();
            fixture.server().shutdown();
        }
    }

    @Test
    public void setupCompleteFollowedBy402DoesNotRotateKeys() throws Exception {
        TestServer fixture = startServer();
        CountDownLatch ended = new CountDownLatch(1);
        CountDownLatch connected = new CountDownLatch(1);
        AtomicInteger status = new AtomicInteger(0);
        fixture.server().enqueue(webSocket((socket, message) -> {
            socket.send("{\"setupComplete\":{}}");
            socket.send("{\"error\":{\"code\":402,\"status\":\"PAYMENT_REQUIRED\"}}");
        }));
        GeminiLive live = newLive(fixture, listener(connected, ended, status));
        try {
            live.start(List.of("synthetic_key_one", "synthetic_key_two"));
            assertTrue("post-setup error did not finish", ended.await(5, TimeUnit.SECONDS));
            assertTrue(connected.await(1, TimeUnit.SECONDS));
            assertEquals(R.string.call_api_error, status.get());
            assertEquals("synthetic_key_one", fixture.server().takeRequest(1, TimeUnit.SECONDS)
                    .getRequestUrl().queryParameter("key"));
            assertNull(fixture.server().takeRequest(250, TimeUnit.MILLISECONDS));
        } finally {
            live.close();
            fixture.server().shutdown();
        }
    }

    @Test
    public void resumptionHandshake402DoesNotRotateKeys() throws Exception {
        TestServer fixture = startServer();
        CountDownLatch ended = new CountDownLatch(1);
        AtomicInteger status = new AtomicInteger(0);
        fixture.server().enqueue(webSocket((socket, message) -> socket.send(
                "{\"setupComplete\":{},\"sessionResumptionUpdate\":{\"resumable\":true,"
                        + "\"newHandle\":\"synthetic-handle\"},\"goAway\":{\"timeLeft\":\"0s\"}}")));
        fixture.server().enqueue(new MockResponse().setResponseCode(402));
        GeminiLive live = newLive(fixture, listener(new CountDownLatch(1), ended, status));
        try {
            live.start(List.of("synthetic_key_one", "synthetic_key_two"));
            assertTrue("resumption rejection did not finish", ended.await(5, TimeUnit.SECONDS));
            assertEquals(R.string.call_api_error, status.get());
            assertEquals("synthetic_key_one", fixture.server().takeRequest(1, TimeUnit.SECONDS)
                    .getRequestUrl().queryParameter("key"));
            RecordedRequest resumed = fixture.server().takeRequest(2, TimeUnit.SECONDS);
            assertEquals("synthetic_key_one", resumed.getRequestUrl().queryParameter("key"));
            assertNull(fixture.server().takeRequest(250, TimeUnit.MILLISECONDS));
        } finally {
            live.close();
            fixture.server().shutdown();
        }
    }

    private static GeminiLive newLive(TestServer fixture, GeminiLive.Listener listener) {
        return new GeminiLive("", "", "", List.of(), listener, fixture.client(), fixture.endpoint());
    }

    private static MockResponse webSocket(MessageHandler handler) {
        return new MockResponse().withWebSocketUpgrade(new WebSocketListener() {
            @Override
            public void onMessage(WebSocket socket, String message) {
                handler.onMessage(socket, message);
            }
        });
    }

    private static GeminiLive.Listener listener(CountDownLatch connected, AtomicInteger ended) {
        return listener(connected, new CountDownLatch(1), ended, new AtomicInteger(-1));
    }

    private static GeminiLive.Listener listener(CountDownLatch connected, AtomicInteger ended,
            AtomicInteger acceptedIndex) {
        return listener(connected, new CountDownLatch(1), ended, acceptedIndex);
    }

    private static GeminiLive.Listener listener(CountDownLatch connected, CountDownLatch ended,
            AtomicInteger status) {
        return listener(connected, ended, status, new AtomicInteger(-1));
    }

    private static GeminiLive.Listener listener(CountDownLatch connected, CountDownLatch ended,
            AtomicInteger status, AtomicInteger acceptedIndex) {
        return new GeminiLive.Listener() {
            @Override public void onConnected() { connected.countDown(); }
            @Override public void onApiKeyAccepted(int index) { acceptedIndex.set(index); }
            @Override public void onReconnecting() { }
            @Override public void onAudio(byte[] pcm) { }
            @Override public boolean canEndByVoice() { return false; }
            @Override public void onInterrupted() { }
            @Override public void onTranscript(boolean gemini, String text) { }
            @Override public void onTurnComplete() { }
            @Override public String onLightRequested(boolean enabled) { return ""; }
            @Override public void onCaptureRequested(boolean screenshot, String name, boolean userNamed,
                    java.util.function.Consumer<CallPhoto.Result> complete) { }
            @Override public void onEnded(int endedStatus) {
                status.set(endedStatus);
                ended.countDown();
            }
        };
    }

    private static TestServer startServer() throws Exception {
        HeldCertificate certificate = new HeldCertificate.Builder()
                .commonName("localhost")
                .addSubjectAlternativeName("localhost")
                .addSubjectAlternativeName("127.0.0.1")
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
        HttpUrl endpoint = server.url("/v1beta/models");
        return new TestServer(server, client, endpoint);
    }

    private interface MessageHandler {
        void onMessage(WebSocket socket, String message);
    }

    private record TestServer(MockWebServer server, OkHttpClient client, HttpUrl endpoint) { }
}
