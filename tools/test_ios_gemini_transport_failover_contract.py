#!/usr/bin/env python3
"""Host-side wiring contract for Gemini Live API-key handshake failover."""

from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]


class IOSGeminiTransportFailoverContract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.transport = (ROOT / "Apple/Sources/Services/GeminiLiveTransport.swift").read_text(encoding="utf-8")
        cls.tests = (ROOT / "Apple/Tests/GeminiLiveTransportAPIKeyFailoverTests.swift").read_text(encoding="utf-8")

    def test_open_socket_uses_attempt_chain_for_each_key(self):
        open_socket = self.transport.split("private func openSocket() async throws {", 1)[1].split(
            "private func receiveLoop", 1
        )[0]
        chain = self.transport.split("enum GeminiLiveAPIKeyAttemptChain {", 1)[1].split(
            "actor GeminiLiveTransport", 1
        )[0]
        self.assertIn("while activeAPIKeyIndex < apiKeys.count", open_socket)
        self.assertIn("GeminiLiveAPIKeyAttemptChain.shouldTryNextKey", open_socket)
        self.assertIn("let wsHandshakeResponse = task.response", open_socket)
        self.assertIn("activeAPIKeyIndex += 1", open_socket)
        self.assertIn("statusCode == 402", chain)

    def test_exhausted_402_chain_returns_a_sanitized_terminal_error(self):
        protocol = (ROOT / "Apple/Sources/Services/GeminiLiveProtocol.swift").read_text(encoding="utf-8")
        self.assertIn("case allAPIKeysRejected", protocol)
        self.assertIn("GeminiLiveError.allAPIKeysRejected", self.transport)
        self.assertIn("allKeysRejected", self.transport)
        self.assertIn("HTTP 402", self.tests)
        self.assertNotIn("synthetic_key", self.tests)

    def test_resume_and_post_setup_errors_do_not_rotate_keys(self):
        policy = (ROOT / "Apple/Sources/Services/GeminiAPIKeyFailoverPolicy.swift").read_text(encoding="utf-8")
        self.assertIn("!setupComplete && !isResuming && hasNextKey", policy)
        self.assertIn("isResuming: resumptionHandle != nil", self.transport)

    def test_received_socket_error_keeps_its_response_through_recovery(self):
        receive_loop = self.transport.split("private func receiveLoop(task: URLSessionWebSocketTask)", 1)[1].split(
            "private func handle(", 1
        )[0]
        self.assertIn("recoverOrFinish(error, response: task.response)", receive_loop)


if __name__ == "__main__":
    unittest.main()
