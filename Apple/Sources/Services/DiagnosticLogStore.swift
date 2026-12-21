import Foundation

final class DiagnosticLogStore: @unchecked Sendable {
    static let shared = DiagnosticLogStore()

    let audioLogURL: URL
    let voicePreviewLogURL: URL

    private let fileManager: FileManager
    private let lock = NSLock()

    init(
        cacheDirectory: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0],
        fileManager: FileManager = .default
    ) {
        self.fileManager = fileManager
        audioLogURL = cacheDirectory.appendingPathComponent("proactiview-audio-diagnostic.log")
        voicePreviewLogURL = cacheDirectory
            .appendingPathComponent("Proactiview", isDirectory: true)
            .appendingPathComponent("voice-preview-diagnostic.log")
    }

    func clearAll() throws {
        try lock.withLock {
            var firstError: Error?
            for url in [audioLogURL, voicePreviewLogURL] {
                guard fileManager.fileExists(atPath: url.path) else { continue }
                do {
                    try fileManager.removeItem(at: url)
                } catch {
                    if firstError == nil { firstError = error }
                }
            }
            if let firstError { throw firstError }
        }
    }

    func appendVoicePreview(_ message: String) {
        lock.withLock {
            let directory = voicePreviewLogURL.deletingLastPathComponent()
            try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
            guard let data = line.data(using: .utf8) else { return }
            if !fileManager.fileExists(atPath: voicePreviewLogURL.path) {
                try? data.write(to: voicePreviewLogURL, options: .atomic)
            } else if let handle = try? FileHandle(forWritingTo: voicePreviewLogURL) {
                defer { try? handle.close() }
                try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
            }
        }
    }

    func voicePreviewReportText() -> String {
        lock.withLock {
            guard let contents = try? String(contentsOf: voicePreviewLogURL, encoding: .utf8), !contents.isEmpty else {
                return "Brak dziennika próbki głosu."
            }
            return contents.split(separator: "\n").suffix(30).joined(separator: "\n")
        }
    }
}
