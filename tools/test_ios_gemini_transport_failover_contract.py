#!/usr/bin/env python3
"""Host-side wiring contract for Gemini Live API-key handshake failover."""

from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]


class IOSGeminiTransportFailoverContract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.transport = (ROOT / "Apple/Sources/Services/GeminiLiveTransport.swift").read_text(encoding="utf-8")
        cls.failover = (ROOT / "Apple/Sources/Services/GeminiAPIKeyFailoverPolicy.swift").read_text(encoding="utf-8")
        cls.shared_policy = (ROOT / "core/live/vena_live_api_key_failover_policy.c").read_text(encoding="utf-8")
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
        self.assertIn("GeminiAPIKeyFailoverPolicy.shouldTryNextKey", chain)
        self.assertIn("vena_live_api_key_failover_decision", self.failover)

    def test_exhausted_402_chain_returns_a_sanitized_terminal_error(self):
        protocol = (ROOT / "Apple/Sources/Services/GeminiLiveProtocol.swift").read_text(encoding="utf-8")
        self.assertIn("case allAPIKeysRejected", protocol)
        self.assertIn("GeminiLiveError.allAPIKeysRejected", self.transport)
        self.assertIn("allKeysRejected", self.transport)
        self.assertIn("HTTP 402", self.tests)
        self.assertNotIn("synthetic_key", self.tests)

    def test_resume_and_post_setup_errors_do_not_rotate_keys(self):
        self.assertIn("isResuming: resumptionHandle != nil", self.transport)
        self.assertIn("setupComplete", self.failover)
        self.assertIn("isResuming", self.failover)
        self.assertIn("status_code != 402", self.shared_policy)
        self.assertIn("setup_complete != 0", self.shared_policy)
        self.assertIn("is_resuming != 0", self.shared_policy)

    def test_keyring_compare_and_write_is_atomic_and_used_by_import_and_promotion(self):
        store = (ROOT / "Apple/Sources/Services/APIKeyStore.swift").read_text(encoding="utf-8")
        app_model = (ROOT / "Apple/Sources/App/AppModel.swift").read_text(encoding="utf-8")
        self.assertIn("func replaceAllIfUnchanged", store)
        self.assertIn("func promoteIfUnchanged", store)
        self.assertIn("private static let keychainLock", store)
        self.assertIn("Self.withKeychainLock { try readAllUnlocked() }", store)
        self.assertIn("guard try readAllUnlocked() == expectedKeys", store)
        self.assertIn("guard current == expectedKeys", store)
        self.assertIn("try replaceAllUnlocked", store)
        self.assertIn("keyStore.replaceAllIfUnchanged(expected: existingKeys, replacement: candidates)", app_model)
        self.assertIn("keyStore.promoteIfUnchanged(", app_model)
        self.assertIn("acceptedKey: keys[activeKeyIndex]", app_model)
        self.assertIn("acceptedKey: activeKeys[index]", app_model)
        self.assertNotIn("keyStore.replaceAll(candidates)", app_model)
        self.assertNotIn("keyStore.promote(index:", app_model)
        self.assertNotIn("try keyStore.readAll() == keys", app_model)

    def test_received_socket_error_keeps_its_response_through_recovery(self):
        receive_loop = self.transport.split("private func receiveLoop(task: URLSessionWebSocketTask)", 1)[1].split(
            "private func handle(", 1
        )[0]
        self.assertIn("recoverOrFinish(error, response: task.response)", receive_loop)

    def test_only_http_response_status_can_trigger_key_rotation(self):
        status_helper = self.transport.split("static func httpStatusCode(response: URLResponse?)", 1)[1].split(
            "private func openSocket()", 1
        )[0]
        self.assertIn("(response as? HTTPURLResponse)?.statusCode", status_helper)
        self.assertNotIn("GeminiLiveError.service", self.transport)
        self.assertNotIn("allAPIKeysRejected { return 402 }", self.transport)
        self.assertIn("Self.httpStatusCode(response: wsHandshakeResponse)", self.transport)
        self.assertIn("Self.httpStatusCode(response: response)", self.transport)


if __name__ == "__main__":
    unittest.main()
