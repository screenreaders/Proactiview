import Foundation
import VenaLiveCore

struct GeminiLiveModel: Identifiable, Equatable, Sendable {
    let id: String
    let displayName: String
}

enum GeminiLiveModelCatalog {
    private static let endpoint = URL(string: "https://generativelanguage.googleapis.com/v1beta/models")!

    private static func supportsVideo(_ modelID: String) -> Bool {
        let bytes = Array(modelID.utf8)
        return bytes.withUnsafeBufferPointer { buffer in
            vena_live_video_model_supports(buffer.baseAddress, buffer.count) == 1
        }
    }

    static func fetchModels(apiKey: String, session: URLSession = .shared) async throws -> [GeminiLiveModel] {
        var token: String?
        var results: [GeminiLiveModel] = []
        repeat {
            var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
            components.queryItems = [URLQueryItem(name: "pageSize", value: "1000")]
            if let token { components.queryItems?.append(URLQueryItem(name: "pageToken", value: token)) }
            var request = URLRequest(url: components.url!)
            request.httpMethod = "GET"
            request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
            let (data, response): (Data, URLResponse)
            do { (data, response) = try await session.data(for: request) }
            catch { throw CatalogError.requestFailed }
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw CatalogError.requestFailed
            }
            let page: Page
            do { page = try JSONDecoder().decode(Page.self, from: data) }
            catch { throw CatalogError.invalidResponse }
            for item in page.models ?? [] {
                guard let rawName = item.name, rawName.hasPrefix("models/"),
                      let displayName = item.displayName, !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                let id = String(rawName.dropFirst("models/".count))
                guard Self.supportsVideo(id) else { continue }
                guard let methods = item.supportedGenerationMethods,
                      methods.contains(where: { $0.caseInsensitiveCompare("bidiGenerateContent") == .orderedSame }) else { continue }
                results.append(GeminiLiveModel(id: id, displayName: displayName))
            }
            token = page.nextPageToken?.isEmpty == false ? page.nextPageToken : nil
        } while token != nil
        return Array(Dictionary(results.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }).values)
            .sorted { $0.id < $1.id }
    }

    private struct Page: Decodable {
        let models: [Item]?
        let nextPageToken: String?
    }
    private struct Item: Decodable {
        let name: String?
        let displayName: String?
        let supportedGenerationMethods: [String]?
    }
    private enum CatalogError: LocalizedError {
        case requestFailed, invalidResponse
        var errorDescription: String? {
            switch self {
            case .requestFailed: return "Nie udało się pobrać katalogu modeli Gemini."
            case .invalidResponse: return "Gemini zwróciło nieprawidłowy katalog modeli."
            }
        }
    }
}
