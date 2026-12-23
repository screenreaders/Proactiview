import XCTest
#if canImport(ProactiviewMeta)
@testable import ProactiviewMeta
#elseif canImport(Proactiview)
@testable import Proactiview
#endif

private struct APIKeyFetchCall: Equatable, Sendable {
    let key: String
    let storedKeys: [String]
}

private actor APIKeyFetchCallRecorder {
    private var recorded: [APIKeyFetchCall] = []

    func record(_ key: String, storedKeys: [String]) {
        recorded.append(APIKeyFetchCall(key: key, storedKeys: storedKeys))
    }

    func calls() -> [APIKeyFetchCall] { recorded }
}

private actor APIKeyValidationGate {
    private var released: Set<String> = []
    private var continuations: [String: CheckedContinuation<[GeminiLiveModel], Never>] = [:]
    private var waiters: [String: CheckedContinuation<Void, Never>] = [:]

    func fetch(_ key: String) async -> [GeminiLiveModel] {
        if released.contains(key) { return models(for: key) }
        return await withCheckedContinuation { continuation in
            continuations[key] = continuation
            waiters[key]?.resume()
            waiters[key] = nil
        }
    }

    func waitFor(_ key: String) async {
        if continuations[key] != nil { return }
        await withCheckedContinuation { waiters[key] = $0 }
    }

    func finish(_ key: String) {
        released.insert(key)
        continuations.removeValue(forKey: key)?.resume(returning: models(for: key))
    }

    private func models(for key: String) -> [GeminiLiveModel] {
        [GeminiLiveModel(id: "model-" + key, displayName: "Synthetic")]
    }
}

private enum APIKeyFetchTestError: Error {
    case rejected
}

private actor RefreshFailureSequence {
    private var failNextRequest = false

    func failNext() {
        failNextRequest = true
    }

    func fetch(key: String, models: [GeminiLiveModel]) throws -> [GeminiLiveModel] {
        if failNextRequest {
            failNextRequest = false
            throw APIKeyFetchTestError.rejected
        }
        return models
    }
}

private actor RefreshFetchGate {
    private var startedA = false
    private var startedB = false
    private var releases: [String: CheckedContinuation<[GeminiLiveModel], Never>] = [:]
    private var waiters: [String: CheckedContinuation<Void, Never>] = [:]

    func fetch(_ key: String) async -> [GeminiLiveModel] {
        await withCheckedContinuation { continuation in
            releases[key] = continuation
            if key == "synthetic_key_a" { startedA = true } else { startedB = true }
            waiters[key]?.resume()
            waiters[key] = nil
        }
    }

    func waitFor(_ key: String) async {
        if key == "synthetic_key_a" ? startedA : startedB { return }
        await withCheckedContinuation { waiters[key] = $0 }
    }

    func finish(_ key: String) {
        releases[key]?.resume(returning: [GeminiLiveModel(id: key == "synthetic_key_a" ? "model-a" : "model-b", displayName: key)])
        releases[key] = nil
    }
}

@MainActor
final class AppModelAPIKeyValidationTests: XCTestCase {
    func testOlderRefreshCannotReplaceCurrentKeyModelsOrClearLoading() async throws {
        let store = APIKeyStore(service: "pl.proactivelive.app.tests.\(UUID().uuidString)")
        defer { try? store.delete() }
        try store.replaceAll(["synthetic_key_a"])
        let gate = RefreshFetchGate()
        let model = AppModel(keyStore: store, modelCatalogFetcher: { key in
            await gate.fetch(key)
        })

        let taskA = Task { await model.refreshLiveModels() }
        await gate.waitFor("synthetic_key_a")
        try store.replaceAll(["synthetic_key_b"])
        let taskB = Task { await model.refreshLiveModels() }
        await gate.waitFor("synthetic_key_b")
        await gate.finish("synthetic_key_a")
        await taskA.value
        XCTAssertTrue(model.isLoadingLiveModels)
        XCTAssertTrue(model.liveModels.isEmpty)
        await gate.finish("synthetic_key_b")
        await taskB.value
        XCTAssertEqual(model.liveModels.map(\.id), ["model-b"])
        XCTAssertFalse(model.isLoadingLiveModels)
    }

    func testKeyImportSupersedesOlderRefreshAndPreservesImportedModels() async throws {
        let store = APIKeyStore(service: "pl.proactivelive.app.tests.\(UUID().uuidString)")
        defer { try? store.delete() }
        try store.replaceAll(["synthetic_key_a"])
        let gate = RefreshFetchGate()
        let model = AppModel(keyStore: store, modelCatalogFetcher: { key in
            await gate.fetch(key)
        })

        let refresh = Task { await model.refreshLiveModels() }
        await gate.waitFor("synthetic_key_a")
        let keyImport = Task {
            try await model.testAndSaveAPIKeys(
                from: Data("synthetic_key_b".utf8),
                appending: false
            )
        }
        await gate.waitFor("synthetic_key_b")
        await gate.finish("synthetic_key_b")
        _ = try await keyImport.value

        XCTAssertEqual(try store.readAll(), ["synthetic_key_b"])
        XCTAssertEqual(model.liveModels.map(\.id), ["model-b"])
        XCTAssertFalse(model.isLoadingLiveModels)

        await gate.finish("synthetic_key_a")
        await refresh.value
        XCTAssertEqual(model.liveModels.map(\.id), ["model-b"])
        XCTAssertFalse(model.isLoadingLiveModels)
    }

    func testChangingKeyWithoutStartingAnotherRefreshClearsStaleLoadingState() async throws {
        let store = APIKeyStore(service: "pl.proactivelive.app.tests.\(UUID().uuidString)")
        defer { try? store.delete() }
        try store.replaceAll(["synthetic_key_a"])
        let gate = RefreshFetchGate()
        let model = AppModel(keyStore: store, modelCatalogFetcher: { key in
            await gate.fetch(key)
        })

        let task = Task { await model.refreshLiveModels() }
        await gate.waitFor("synthetic_key_a")
        try store.replaceAll(["synthetic_key_b"])
        await gate.finish("synthetic_key_a")
        await task.value

        XCTAssertTrue(model.liveModels.isEmpty)
        XCTAssertFalse(model.isLoadingLiveModels)
    }

    func testFailedRefreshPreservesModelsForUnchangedKeyRing() async throws {
        let store = APIKeyStore(service: "pl.proactivelive.app.tests.\(UUID().uuidString)")
        defer { try? store.delete() }
        try store.replaceAll(["synthetic_stable_key"])
        let expected = [GeminiLiveModel(id: "gemini-4-live", displayName: "Gemini Four")]
        let fetcher = RefreshFailureSequence()
        let model = AppModel(keyStore: store, modelCatalogFetcher: { key in
            try await fetcher.fetch(key: key, models: expected)
        })

        await model.refreshLiveModels()
        XCTAssertEqual(model.liveModels, expected)
        await fetcher.failNext()
        await model.refreshLiveModels()

        XCTAssertEqual(model.liveModels, expected)
        XCTAssertFalse(model.isLoadingLiveModels)
    }

    func testFailedRefreshClearsModelsForChangedKeyRing() async throws {
        let store = APIKeyStore(service: "pl.proactivelive.app.tests.\(UUID().uuidString)")
        defer { try? store.delete() }
        try store.replaceAll(["synthetic_old_key"])
        let expected = [GeminiLiveModel(id: "gemini-4-live", displayName: "Gemini Four")]
        let fetcher = RefreshFailureSequence()
        let model = AppModel(keyStore: store, modelCatalogFetcher: { key in
            try await fetcher.fetch(key: key, models: expected)
        })

        await model.refreshLiveModels()
        try store.replaceAll(["synthetic_new_key"])
        await fetcher.failNext()
        await model.refreshLiveModels()

        XCTAssertTrue(model.liveModels.isEmpty)
        XCTAssertFalse(model.isLoadingLiveModels)
    }

    func testRefreshPublishesOnlyModelsSharedByEveryStoredKey() async throws {
        let store = APIKeyStore(service: "pl.proactivelive.app.tests.\(UUID().uuidString)")
        defer { try? store.delete() }
        try store.replaceAll(["synthetic_key_one", "synthetic_key_two"])
        let recorder = APIKeyFetchCallRecorder()
        let shared = GeminiLiveModel(id: "gemini-4-live", displayName: "Gemini Four")
        let model = AppModel(keyStore: store, modelCatalogFetcher: { key in
            await recorder.record(key, storedKeys: try store.readAll())
            switch key {
            case "synthetic_key_one":
                return [shared, GeminiLiveModel(id: "only-one", displayName: "Only One")]
            case "synthetic_key_two":
                return [shared, GeminiLiveModel(id: "only-two", displayName: "Only Two")]
            default:
                return []
            }
        })

        await model.refreshLiveModels()

        let calls = await recorder.calls()
        XCTAssertEqual(calls.map(\.key), ["synthetic_key_one", "synthetic_key_two"])
        XCTAssertEqual(model.liveModels, [shared])
    }

    func testEveryImportedKeyIsValidatedBeforeTheRingIsStored() async throws {
        let store = APIKeyStore(service: "pl.proactivelive.app.tests.\(UUID().uuidString)")
        defer { try? store.delete() }
        let recorder = APIKeyFetchCallRecorder()
        let model = AppModel(keyStore: store, modelCatalogFetcher: { key in
            await recorder.record(key, storedKeys: try store.readAll())
            return [GeminiLiveModel(id: "gemini-4-live", displayName: "Gemini 4 Live")]
        })

        let testedCount = try await model.testAndSaveAPIKeys(
            from: Data("synthetic_key_one\nsynthetic_key_two".utf8),
            appending: false
        )

        let calls = await recorder.calls()
        let validationCalls = calls.filter { $0.storedKeys.isEmpty }
        XCTAssertEqual(testedCount, 2)
        XCTAssertEqual(validationCalls.map(\.key), ["synthetic_key_one", "synthetic_key_two"])
        XCTAssertEqual(validationCalls.map(\.storedKeys), [[], []])
        XCTAssertEqual(try store.readAll(), ["synthetic_key_one", "synthetic_key_two"])
    }

    func testFailureOnAnyImportedKeyLeavesPreviousRingUntouched() async throws {
        let store = APIKeyStore(service: "pl.proactivelive.app.tests.\(UUID().uuidString)")
        defer { try? store.delete() }
        try store.replaceAll(["synthetic_existing_key"])
        let model = AppModel(keyStore: store, modelCatalogFetcher: { key in
            if key == "synthetic_key_two" { throw APIKeyFetchTestError.rejected }
            return [GeminiLiveModel(id: "gemini-4-live", displayName: "Gemini 4 Live")]
        })

        do {
            _ = try await model.testAndSaveAPIKeys(
                from: Data("synthetic_key_one\nsynthetic_key_two".utf8),
                appending: false
            )
            XCTFail("The key ring must not be written when any supplied key fails validation.")
        } catch is APIKeyFetchTestError {
            XCTAssertEqual(try store.readAll(), ["synthetic_existing_key"])
        }
    }

    func testNewestConcurrentKeySaveWinsWithoutWritingTheOlderValidation() async throws {
        let store = APIKeyStore(service: "pl.proactivelive.app.tests.\(UUID().uuidString)")
        defer { try? store.delete() }
        try store.replaceAll(["synthetic_existing_key"])
        let gate = APIKeyValidationGate()
        let model = AppModel(keyStore: store, modelCatalogFetcher: { key in
            await gate.fetch(key)
        })

        let older = Task {
            try await model.testAndSaveAPIKeys(
                from: Data("synthetic_key_a".utf8),
                appending: false
            )
        }
        await gate.waitFor("synthetic_key_a")
        let newer = Task {
            try await model.testAndSaveAPIKeys(
                from: Data("synthetic_key_b".utf8),
                appending: false
            )
        }
        await gate.waitFor("synthetic_key_b")

        await gate.finish("synthetic_key_a")
        do {
            _ = try await older.value
            XCTFail("An older in-flight validation must not overwrite the newer request.")
        } catch GeminiAPIKeyValidationError.changedDuringValidation {
            XCTAssertEqual(try store.readAll(), ["synthetic_existing_key"])
        }

        await gate.finish("synthetic_key_b")
        _ = try await newer.value
        XCTAssertEqual(try store.readAll(), ["synthetic_key_b"])
    }

    func testAppendingValidKeysPreservesExistingKeysAndTestsOnlyNewEntries() async throws {
        let store = APIKeyStore(service: "pl.proactivelive.app.tests.\(UUID().uuidString)")
        defer { try? store.delete() }
        try store.replaceAll(["synthetic_existing_key"])
        let recorder = APIKeyFetchCallRecorder()
        let model = AppModel(keyStore: store, modelCatalogFetcher: { key in
            await recorder.record(key, storedKeys: try store.readAll())
            if key == "synthetic_existing_key" {
                return [
                    GeminiLiveModel(id: "gemini-live-a", displayName: "Existing A"),
                    GeminiLiveModel(id: "gemini-live-common", displayName: "Existing Common")
                ]
            }
            return [
                GeminiLiveModel(id: "gemini-live-common", displayName: "Imported Common"),
                GeminiLiveModel(id: "gemini-live-new", displayName: "Imported New")
            ]
        })
        await model.refreshLiveModels()
        let baselineCalls = await recorder.calls()

        let testedCount = try await model.testAndSaveAPIKeys(
            from: Data("synthetic_new_key".utf8),
            appending: true
        )

        let calls = await recorder.calls()
        let validationCalls = Array(calls.dropFirst(baselineCalls.count))
        XCTAssertEqual(baselineCalls.map(\.key), ["synthetic_existing_key"])
        XCTAssertEqual(testedCount, 1)
        XCTAssertEqual(validationCalls.map(\.key), ["synthetic_new_key"])
        XCTAssertEqual(try store.readAll(), ["synthetic_existing_key", "synthetic_new_key"])
        XCTAssertEqual(model.liveModels.map(\.id), ["gemini-live-common"])
        XCTAssertEqual(model.liveModels.first?.displayName, "Existing Common")
    }

    func testExternalKeyRingChangeDuringValidationDoesNotGetOverwritten() async throws {
        let store = APIKeyStore(service: "pl.proactivelive.app.tests.\(UUID().uuidString)")
        defer { try? store.delete() }
        try store.replaceAll(["synthetic_existing_key"])
        let gate = APIKeyValidationGate()
        let model = AppModel(keyStore: store, modelCatalogFetcher: { key in
            await gate.fetch(key)
        })

        let validation = Task {
            try await model.testAndSaveAPIKeys(
                from: Data("synthetic_candidate_key".utf8),
                appending: false
            )
        }
        await gate.waitFor("synthetic_candidate_key")
        try store.replaceAll(["synthetic_replacement_key"])
        await gate.finish("synthetic_candidate_key")

        do {
            _ = try await validation.value
            XCTFail("A key ring changed during validation must not be overwritten.")
        } catch GeminiAPIKeyValidationError.changedDuringValidation {
            XCTAssertEqual(try store.readAll(), ["synthetic_replacement_key"])
        }
    }

    func testConditionalKeyringWritesRejectStaleSnapshotsAndPromoteOnlyCurrentKey() throws {
        let store = APIKeyStore(service: "pl.proactivelive.app.tests.\(UUID().uuidString)")
        defer { try? store.delete() }
        let initial = ["synthetic_store_alpha", "synthetic_store_beta"]
        let replacement = ["synthetic_store_new", "synthetic_store_beta"]

        XCTAssertTrue(try store.replaceAllIfUnchanged(expected: [], replacement: initial))
        XCTAssertTrue(try store.replaceAllIfUnchanged(expected: initial, replacement: replacement))
        XCTAssertFalse(try store.promoteIfUnchanged(expected: initial, acceptedKey: initial[1]))
        XCTAssertEqual(try store.readAll(), replacement)

        XCTAssertTrue(try store.promoteIfUnchanged(expected: replacement, acceptedKey: replacement[1]))
        XCTAssertEqual(try store.readAll(), ["synthetic_store_beta", "synthetic_store_new"])
    }
}
