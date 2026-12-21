import Foundation
import XCTest
#if canImport(ProactiviewMeta)
@testable import ProactiviewMeta
#elseif canImport(Proactiview)
@testable import Proactiview
#endif

final class DiagnosticLogStoreTests: XCTestCase {
    func testClearAllRemovesBothDiagnosticFilesAndPreservesOtherCacheData() throws {
        let cacheDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DiagnosticLogStoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: cacheDirectory) }

        let store = DiagnosticLogStore(cacheDirectory: cacheDirectory)
        try FileManager.default.createDirectory(
            at: store.voicePreviewLogURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("audio diagnostic".utf8).write(to: store.audioLogURL)
        try Data("voice diagnostic".utf8).write(to: store.voicePreviewLogURL)
        let unrelated = cacheDirectory.appendingPathComponent("keep.me")
        try Data("unrelated cache value".utf8).write(to: unrelated)

        try store.clearAll()

        XCTAssertFalse(FileManager.default.fileExists(atPath: store.audioLogURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.voicePreviewLogURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: unrelated.path))
    }

    func testClearAllIsSafeWhenDiagnosticFilesDoNotExist() throws {
        let cacheDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DiagnosticLogStoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: cacheDirectory) }

        try DiagnosticLogStore(cacheDirectory: cacheDirectory).clearAll()
    }

    func testVoicePreviewLogStoreKeepsOnlyRecentLinesAndCanBeCleared() throws {
        let cacheDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DiagnosticLogStoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: cacheDirectory) }

        let store = DiagnosticLogStore(cacheDirectory: cacheDirectory)
        for index in 0..<35 {
            store.appendVoicePreview("entry=\(index)")
        }

        let reportLines = store.voicePreviewReportText().split(separator: "\n").map(String.init)
        XCTAssertFalse(reportLines.contains(where: { $0.hasSuffix("entry=0") }))
        XCTAssertTrue(reportLines.contains(where: { $0.hasSuffix("entry=5") }))
        XCTAssertTrue(reportLines.contains(where: { $0.hasSuffix("entry=34") }))
        try store.clearAll()
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.voicePreviewLogURL.path))
    }
}
