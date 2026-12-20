import Foundation
import XCTest
#if canImport(ProactiviewMeta)
@testable import ProactiviewMeta
#elseif canImport(Proactiview)
@testable import Proactiview
#endif

private final class GeminiVoiceStubURLProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var configuredStatus = 402
    private static var requestCountStorage = 0

    static func configure(status: Int) {
        lock.lock()
        configuredStatus = status
        requestCountStorage = 0
        lock.unlock()
    }

    static var requestCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return requestCountStorage
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        let status = Self.configuredStatus
        Self.requestCountStorage += 1
        Self.lock.unlock()

        guard let url = request.url,
              let response = HTTPURLResponse(
                  url: url,
                  statusCode: status,
                  httpVersion: "HTTP/1.1",
                  headerFields: ["Content-Type": "application/json"]
              ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data())
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class GeminiVoiceServiceTests: XCTestCase {
    private func session(status: Int) -> URLSession {
        GeminiVoiceStubURLProtocol.configure(status: status)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [GeminiVoiceStubURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    func testHttp402IsReportedAsPaymentRequiredAndIsNotRetried() async throws {
        let urlSession = session(status: 402)
        defer { urlSession.invalidateAndCancel() }
        let sample = UUID().uuidString

        do {
            _ = try await GeminiVoiceService.preview(
                voice: GeminiVoiceOption(id: "Kore", name: "Kore", usesDemo: false),
                apiKey: "synthetic-test-key",
                sampleText: sample,
                session: urlSession
            )
            XCTFail("HTTP 402 must not return audio.")
        } catch let error as GeminiVoiceError {
            guard case .paymentRequired = error else {
                XCTFail("HTTP 402 was not mapped to paymentRequired.")
                return
            }
            XCTAssertEqual(error.errorDescription, L("settings.voice_preview_payment_required"))
        }
        XCTAssertEqual(GeminiVoiceStubURLProtocol.requestCount, 1)
    }

    func testOtherHttpClientErrorShowsStatusInsteadOfInternetMessage() async throws {
        let urlSession = session(status: 403)
        defer { urlSession.invalidateAndCancel() }
        let sample = UUID().uuidString

        do {
            _ = try await GeminiVoiceService.preview(
                voice: GeminiVoiceOption(id: "Kore", name: "Kore", usesDemo: false),
                apiKey: "synthetic-test-key",
                sampleText: sample,
                session: urlSession
            )
            XCTFail("HTTP 403 must not return audio.")
        } catch let error as GeminiVoiceError {
            XCTAssertEqual(
                error.errorDescription,
                String(format: L("settings.voice_preview_http_error"), 403)
            )
        }
        XCTAssertEqual(GeminiVoiceStubURLProtocol.requestCount, 1)
    }
}
