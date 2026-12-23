import Foundation
import XCTest
#if canImport(ProactiviewMeta)
@testable import ProactiviewMeta
#elseif canImport(Proactiview)
@testable import Proactiview
#endif
import VenaLiveCore

final class GeminiLiveModelCatalogTests: XCTestCase {
    private final class StubURLProtocol: URLProtocol {
        static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            do {
                let (response, data) = try Self.handler!(request)
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data)
                client?.urlProtocolDidFinishLoading(self)
            } catch { client?.urlProtocol(self, didFailWithError: error) }
        }
        override func stopLoading() {}
    }

    private func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: config)
    }

    private func response(_ request: URLRequest, status: Int = 200, json: String) -> (HTTPURLResponse, Data) {
        (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
    }

    func testSharedVideoModelPolicyMatchesCanonicalCorpus() throws {
        guard let url = Bundle(for: Self.self).url(forResource: "video_model_policy_cases", withExtension: "csv") else {
            XCTFail("Canonical shared video-model corpus is missing from the test bundle")
            return
        }
        let lines = try String(contentsOf: url, encoding: .utf8).split(whereSeparator: \.isNewline)
        XCTAssertEqual(lines.first, "case,id_hex,expected")
        var caseIDs: [String] = []
        for line in lines.dropFirst() {
            let fields = line.split(separator: ",", omittingEmptySubsequences: false)
            XCTAssertEqual(fields.count, 3)
            guard fields.count == 3 else { continue }
            caseIDs.append(String(fields[0]))
            let bytes = decodeHex(String(fields[1]))
            let actual = bytes.withUnsafeBufferPointer { buffer in
                vena_live_video_model_supports(buffer.baseAddress, buffer.count) == 1
            }
            XCTAssertEqual(actual, fields[2] == "1", String(fields[0]))
        }
        XCTAssertEqual(caseIDs, [
            "allows_gemini_live_1", "allows_gemini_4_live", "rejects_unknown_live",
            "rejects_unconfirmed_flash", "rejects_model_prefix", "rejects_case_variant",
            "rejects_embedded_nul", "rejects_empty"
        ])
    }

    private func decodeHex(_ value: String) -> [UInt8] {
        guard value != "-" else { return [] }
        var bytes: [UInt8] = []
        var index = value.startIndex
        while index < value.endIndex {
            let next = value.index(index, offsetBy: 2)
            guard let byte = UInt8(value[index..<next], radix: 16) else { return [] }
            bytes.append(byte)
            index = next
        }
        return bytes
    }

    func testReturnsOnlyConfirmedVideoCompatibleModelsAndUsesHeader() async throws {
        StubURLProtocol.handler = { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "x-goog-api-key"), "synthetic-key")
            XCTAssertFalse(request.url!.absoluteString.contains("synthetic-key"))
            return self.response(request, json: #"{"models":[{"name":"models/gemini-live-1","displayName":"Live 1","supportedGenerationMethods":["bidiGenerateContent"]},{"name":"models/gemini-4-live","displayName":"Live 4","supportedGenerationMethods":["bidiGenerateContent"]},{"name":"models/gemini-audio","displayName":"Audio","supportedGenerationMethods":["bidiGenerateContent"]},{"name":"models/gemini-translate","displayName":"Translate","supportedGenerationMethods":["bidiGenerateContent"]},{"name":"models/gemini-duplex","displayName":"Duplex","supportedGenerationMethods":["bidiGenerateContent"]},{"name":"models/gemini-unknown","displayName":"Unknown","supportedGenerationMethods":["generateContent"]}]}"#)
        }
        let models = try await GeminiLiveModelCatalog.fetchModels(apiKey: "synthetic-key", session: session())
        XCTAssertEqual(models, [GeminiLiveModel(id: "gemini-4-live", displayName: "Live 4"), GeminiLiveModel(id: "gemini-live-1", displayName: "Live 1")])
    }

    func testPaginatesAndRejectsMalformedEntries() async throws {
        var requested: [String] = []
        StubURLProtocol.handler = { request in
            requested.append(request.url!.absoluteString)
            if request.url!.query?.contains("pageToken=next") == true {
                return self.response(request, json: #"{"models":[{"name":"models/gemini-live-1","displayName":"One","supportedGenerationMethods":["bidiGenerateContent"]},{"name":"models/gemini-4-live","displayName":""}]}"#)
            }
            return self.response(request, json: #"{"models":[{"name":"models/gemini-4-live"},{"name":"","displayName":"No id"}],"nextPageToken":"next"}"#)
        }
        let result = try await GeminiLiveModelCatalog.fetchModels(apiKey: "synthetic", session: session())
        XCTAssertEqual(result, [GeminiLiveModel(id: "gemini-live-1", displayName: "One")])
        XCTAssertEqual(requested.count, 2)
    }

    func testHTTPAndMalformedErrorsDoNotExposeSecret() async {
        for status in [401, 402, 429, 500] {
            let payload = #"{"error":"synthetic-secret"}"#
            StubURLProtocol.handler = { request in self.response(request, status: status, json: payload) }
            do {
                _ = try await GeminiLiveModelCatalog.fetchModels(apiKey: "synthetic-secret", session: session())
                XCTFail("Expected request failure")
            } catch { XCTAssertFalse(String(describing: error).contains("synthetic-secret")) }
        }
        StubURLProtocol.handler = { request in self.response(request, status: 200, json: "not-json") }
        do {
            _ = try await GeminiLiveModelCatalog.fetchModels(apiKey: "synthetic-secret", session: session())
            XCTFail("Expected invalid response")
        } catch { XCTAssertFalse(String(describing: error).contains("synthetic-secret")) }
    }
}
