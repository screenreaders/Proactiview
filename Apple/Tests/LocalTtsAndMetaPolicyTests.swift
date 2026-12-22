import XCTest
#if canImport(ProactiviewMeta)
@testable import ProactiviewMeta
#elseif canImport(Proactiview)
@testable import Proactiview
#endif
#if canImport(MWDATCore)
import MWDATCore
#endif
#if canImport(MWDATCamera)
import MWDATCamera
#endif

final class LocalTtsAndMetaPolicyTests: XCTestCase {
    func testSystemInstructionToggleDefaultsOnAndPersistsOff() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("Proactiview-instruction-toggle-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let settingsURL = directory.appendingPathComponent("settings.json")
        try Data("{\"languageCode\":\"pl\",\"systemInstruction\":\"legacy prompt\"}".utf8).write(to: settingsURL)
        let store = AppSettingsStore(fileURL: settingsURL)
        let defaults = try await store.load()
        XCTAssertTrue(defaults.systemInstructionEnabled)
        XCTAssertEqual(defaults.systemInstruction, "legacy prompt")

        var disabledSettings = defaults
        disabledSettings.systemInstructionEnabled = false
        try await store.save(disabledSettings)

        let restored = try await store.load()
        XCTAssertFalse(restored.systemInstructionEnabled)
    }

    func testMetaCameraDiagnosticStageCodesAreStableAndMatchAndroid() {
        XCTAssertEqual(
            CameraDiagnosticStage.allCases.map(\.code),
            [
                "not_run",
                "sdk_initialization",
                "app_registration",
                "device_monitoring",
                "device_connection",
                "camera_permission_check",
                "camera_permission_denied",
                "session_create",
                "session_start",
                "glasses_app_update_required",
                "session_paused",
                "camera_capability",
                "stream_start",
                "stream_paused",
                "stream_failure",
                "first_frame",
                "frame_decode",
                "session_stop",
                "complete",
                "busy",
                "unavailable"
            ]
        )
    }

    func testMetaSessionGenerationRejectsCallbacksFromAnOlderSession() {
        var generation = MetaCameraSessionGeneration()
        let first = generation.beginNewSession()
        XCTAssertTrue(generation.isCurrent(first))

        generation.invalidate()
        let second = generation.beginNewSession()
        XCTAssertFalse(generation.isCurrent(first))
        XCTAssertTrue(generation.isCurrent(second))
    }

    func testMetaSdkDiagnosticCodesAreClosedAndOmitAssociatedDetails() {
        XCTAssertEqual(
            MetaWearablesDiagnosticCode.stream(.localNetworkPermissionDenied),
            "stream_local_network_permission_denied"
        )
        XCTAssertEqual(
            MetaWearablesDiagnosticCode.stream(.videoStreamingError),
            "stream_video_error"
        )
        XCTAssertEqual(
            MetaWearablesDiagnosticCode.session(.datAppOnTheGlassesUpdateRequired),
            "session_glasses_app_update_required"
        )
        XCTAssertEqual(
            MetaWearablesDiagnosticCode.session(.notRegistered),
            "session_app_not_registered"
        )
        XCTAssertEqual(
            MetaWearablesDiagnosticCode.session(.deviceNotWorn),
            "session_device_not_worn"
        )
        XCTAssertEqual(
            MetaWearablesDiagnosticCode.session(.unexpectedError(description: "private diagnostic detail")),
            "session_unexpected_error"
        )
    }

    func testMetaDiagnosticOnlyAllowlistsSdkErrorDomains() {
        XCTAssertEqual(
            MetaConnectionDiagnosticPolicy.safeErrorCode(domain: "MWDATCore.DeviceSession", code: 47),
            "sdk_error:MWDATCore.DeviceSession:47"
        )
        XCTAssertNil(MetaConnectionDiagnosticPolicy.safeErrorCode(domain: "NSURLErrorDomain", code: -1001))
        XCTAssertNil(MetaConnectionDiagnosticPolicy.safeErrorCode(domain: "private-token-value", code: 1))
    }

    func testPolishGeminiPromptUsesSharedSystemInstructionAndMigratesLegacyDefault() throws {
        let prompt = AppSettings.defaultSystemInstruction(for: "pl")
        let resourceURL = try XCTUnwrap(
            Bundle(for: AppSettingsBundleToken.self).url(
                forResource: "gemini_system_instruction_pl",
                withExtension: "txt"
            )
        )
        let bundledPrompt = try String(contentsOf: resourceURL, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertEqual(prompt, bundledPrompt)
        XCTAssertTrue(prompt.contains("1. TWOJA TOŻSAMOŚĆ I GŁÓWNE ZADANIE"))
        XCTAssertTrue(prompt.contains("15. ROZPOCZĘCIE SESJI"))
        XCTAssertFalse(prompt.contains("ANALIZA TECHNICZNA I ARCHITEKTURA VENA"))

        let legacyPrompt = "Jesteś rzeczowym, przyjaznym asystentem wizualnym osoby niewidomej lub słabowidzącej. Mów w języku użytkownika. Jeśli użytkownik jeszcze się nie odezwał, mów po polsku. Gdy otrzymujesz obraz z kamery, z własnej inicjatywy wspominaj o istotnych zmianach związanych z tym, co użytkownik robi lub o co pyta. Gdy to przydatne, krótko opisuj położenie względem użytkownika lub kadru. Gdy szczegóły są niepewne, powiedz o tym i podaj krótką, konkretną wskazówkę, jak przesunąć lub obrócić aparat albo przedmiot, żeby w kadrze było widać więcej. Unikaj powtarzania opisu sceny, która się nie zmieniła."
        let settingsData = try JSONSerialization.data(withJSONObject: [
            "languageCode": "pl",
            "systemInstruction": legacyPrompt
        ])
        let migrated = try JSONDecoder().decode(AppSettings.self, from: settingsData)
        XCTAssertEqual(migrated.systemInstruction, prompt)
    }

    func testChunkerEmitsCompleteSentenceAndFlushesOnlyRemainingTextAtTurnEnd() {
        var chunker = TranscriptTextChunker()

        XCTAssertEqual(chunker.append("Cześć. Dalej"), ["Cześć."])
        XCTAssertEqual(chunker.finishTurn(), ["Dalej"])
        XCTAssertTrue(chunker.finishTurn().isEmpty)
    }

    func testChunkerSplitsLongTranscriptAtWordBoundaryWithoutLosingText() {
        var chunker = TranscriptTextChunker()
        let text = String(repeating: "słowo ", count: 30).trimmingCharacters(in: .whitespaces)

        var chunks = chunker.append(text)
        chunks += chunker.finishTurn()

        XCTAssertGreaterThan(chunks.count, 1)
        XCTAssertTrue(chunks.allSatisfy { !$0.isEmpty })
        XCTAssertEqual(chunks.joined(separator: " "), text)
    }

    func testChunkerDiscardsPartialAnswerOnInterruption() {
        var chunker = TranscriptTextChunker()

        XCTAssertTrue(chunker.append("nieukończona odpowiedź").isEmpty)
        chunker.clear()
        XCTAssertEqual(chunker.append("nowa odpowiedź."), ["nowa odpowiedź."])
    }

    func testMetaRegistrationActionIsAnAccessibleButtonWithAccurateLabel() throws {
        let source = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Sources/App/RootView.swift"),
            encoding: .utf8
        )
        let action = try XCTUnwrap(source.range(of: "Button(L(\"settings.meta_registration_start\"))"))
        let actionBody = source[action.lowerBound...].prefix(500)
        XCTAssertTrue(actionBody.contains("settings.meta_registration_start"))
        XCTAssertTrue(actionBody.contains("model.startMetaRegistration()"))
        XCTAssertTrue(actionBody.contains("accessibilityLabel"))
    }

    func testAboutKeepsTheIOSVersionCreditAndRemovesAuthorsFromHome() throws {
        let source = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Sources/App/RootView.swift"),
            encoding: .utf8
        )
        let home = source.split(separator: "private var homeList", maxSplits: 1).last.map(String.init) ?? ""
        let settings = source.split(separator: "private struct SettingsView: View", maxSplits: 1).last.map(String.init) ?? ""
        let about = settings.split(separator: "Section(L(\"settings.about_section\"))", maxSplits: 1).last.map(String.init) ?? ""

        XCTAssertFalse(home.contains("AuthorsView()"))
        XCTAssertFalse(home.contains("home.authors"))
        XCTAssertTrue(about.contains("Text(\"Kazimierz Parzych\")"))
        XCTAssertTrue(about.contains("settings.apple_version"))
    }

    func testAppendingTranscriptWhenDisabledIsIgnoredAndReenabledCapturesNewText() {
        XCTAssertFalse(TranscriptCapturePolicy.shouldCapture(enabled: false, text: "private text"))
        XCTAssertTrue(TranscriptCapturePolicy.shouldCapture(enabled: true, text: "new reply"))
        XCTAssertFalse(TranscriptCapturePolicy.shouldCapture(enabled: true, text: ""))
    }

    func testSettingsReadDiagnosticAllowlistsOnlySafeNSErrorDomainsAndCode() {
        let error = NSError(domain: "NSCocoaErrorDomain", code: 257, userInfo: [NSLocalizedDescriptionKey: "/private/user/settings.json secret"])
        XCTAssertEqual(AppSettingsReadDiagnostic.safeCode(for: error), "cocoa:257")
        XCTAssertNil(AppSettingsReadDiagnostic.safeCode(for: NSError(domain: "private-token", code: 8)))
    }

    func testLegacySettingsDefaultConversationTranscriptionToEnabled() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("Proactiview-transcript-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let settingsURL = directory.appendingPathComponent("settings.json")
        try Data("{}".utf8).write(to: settingsURL)
        let store = AppSettingsStore(fileURL: settingsURL)
        let legacy = try await store.load()
        XCTAssertTrue(legacy.conversationTranscriptionEnabled)
    }

    func testConversationTranscriptionPersistsAcrossStoreReloadAndCanBeReenabled() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("Proactiview-transcript-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = AppSettingsStore(fileURL: directory.appendingPathComponent("settings.json"))
        var settings = try await store.load()
        XCTAssertTrue(settings.conversationTranscriptionEnabled)

        settings.conversationTranscriptionEnabled = false
        try await store.save(settings)
        let disabled = try await store.load()
        XCTAssertFalse(disabled.conversationTranscriptionEnabled)

        var reenabledSettings = disabled
        reenabledSettings.conversationTranscriptionEnabled = true
        try await store.save(reenabledSettings)
        let reenabled = try await store.load()
        XCTAssertTrue(reenabled.conversationTranscriptionEnabled)
    }

    func testLocalSystemVoiceSelectionPersistsThroughSettingsStore() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("Proactiview-tts-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = AppSettingsStore(fileURL: directory.appendingPathComponent("settings.json"))
        var settings = try await store.load()
        settings.localTtsVoiceIdentifier = "com.apple.voice.premium.en-US.Samantha"
        try await store.save(settings)

        let restored = try await store.load()
        XCTAssertEqual(restored.localTtsVoiceIdentifier, "com.apple.voice.premium.en-US.Samantha")
    }

    func testLocalTtsSpeedAndVolumePersistThroughSettingsStore() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("Proactiview-tts-controls-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = AppSettingsStore(fileURL: directory.appendingPathComponent("settings.json"))
        var settings = try await store.load()
        settings.localTtsSpeedPercent = 150
        settings.localTtsVolumePercent = 35
        try await store.save(settings)

        let restored = try await store.load()
        XCTAssertEqual(restored.localTtsSpeedPercent, 150)
        XCTAssertEqual(restored.localTtsVolumePercent, 35)
    }

    func testLocalVoiceLanguageMatchingUsesPrimaryLanguageAndRejectsOtherLanguages() {
        XCTAssertTrue(LocalTtsVoicePolicy.matchesLanguage("pl-PL", languageCode: "pl"))
        XCTAssertTrue(LocalTtsVoicePolicy.matchesLanguage("en-US", languageCode: "en-GB"))
        XCTAssertFalse(LocalTtsVoicePolicy.matchesLanguage("en-US", languageCode: "pl-PL"))
    }

    func testVoicePolicySelectsBestAvailableVoiceForConversationLanguage() {
        let voices = [
            LocalVoiceDescriptor(identifier: "en-US", language: "en-US", quality: 5),
            LocalVoiceDescriptor(identifier: "pl-basic", language: "pl-PL", quality: 1),
            LocalVoiceDescriptor(identifier: "pl-enhanced", language: "pl-PL", quality: 3)
        ]

        XCTAssertEqual(
            LocalTtsVoicePolicy.selectAvailableVoice(voices: voices, languageCode: "pl")?.identifier,
            "pl-enhanced"
        )
    }

    func testVoicePolicyReturnsNoVoiceWhenLanguageIsUnavailable() {
        let voices = [
            LocalVoiceDescriptor(identifier: "en-US", language: "en-US", quality: 5)
        ]

        XCTAssertNil(LocalTtsVoicePolicy.selectAvailableVoice(voices: voices, languageCode: "pl"))
    }

    func testPlaybackUsesLocalTtsOnlyWhenEnabledAndAVoiceIsAvailable() {
        XCTAssertTrue(LocalTtsPlaybackPolicy.shouldUseLocalTts(preferenceEnabled: true, voiceAvailable: true))
        XCTAssertFalse(LocalTtsPlaybackPolicy.shouldUseLocalTts(preferenceEnabled: true, voiceAvailable: false))
        XCTAssertFalse(LocalTtsPlaybackPolicy.shouldUseLocalTts(preferenceEnabled: false, voiceAvailable: true))
        XCTAssertFalse(LocalTtsPlaybackPolicy.shouldPlayGeminiAudio(localTtsActive: true))
        XCTAssertTrue(LocalTtsPlaybackPolicy.shouldPlayGeminiAudio(localTtsActive: false))
    }

    func testMetaDeviceAvailabilityDistinguishesUnknownFromNotDetected() {
        XCTAssertEqual(MetaConnectionDiagnosticPolicy.availabilityStatus(deviceCount: nil), .unknown)
        XCTAssertEqual(MetaConnectionDiagnosticPolicy.availabilityStatus(deviceCount: 0), .notDetected)
        XCTAssertEqual(MetaConnectionDiagnosticPolicy.availabilityStatus(deviceCount: 1), .detected)
        XCTAssertEqual(MetaConnectionDiagnosticPolicy.availabilityStatus(deviceCount: 2), .detected)
    }
    func testMetaDiagnosticOnlyTreatsAnUncancelledDeadlineAsTimeout() {
        XCTAssertEqual(MetaConnectionDiagnosticPolicy.timeoutResult(sleepCompleted: true), .cameraStreamTimeout)
        XCTAssertEqual(MetaConnectionDiagnosticPolicy.timeoutResult(sleepCompleted: false), .cameraStreamFailed)
    }

    func testMetaDiagnosticRequiresRegistrationBeforeInspectingTheConnection() {
        XCTAssertEqual(
            MetaConnectionDiagnosticPolicy.preflight(
                registered: false,
                connectionKnown: true,
                glassesConnected: true,
                cameraPermissionGranted: true
            ),
            .appNotRegistered
        )
    }

    func testMetaDiagnosticKeepsUnknownConnectionDistinctFromDisconnected() {
        XCTAssertEqual(
            MetaConnectionDiagnosticPolicy.preflight(
                registered: true,
                connectionKnown: false,
                glassesConnected: false,
                cameraPermissionGranted: true
            ),
            .connectionUnknown
        )
    }

    func testMetaDiagnosticReportsGlassesDisconnectedBeforePermission() {
        XCTAssertEqual(
            MetaConnectionDiagnosticPolicy.preflight(
                registered: true,
                connectionKnown: true,
                glassesConnected: false,
                cameraPermissionGranted: false
            ),
            .glassesNotConnected
        )
    }

    func testMetaDiagnosticRequiresGlassesCameraPermission() {
        XCTAssertEqual(
            MetaConnectionDiagnosticPolicy.preflight(
                registered: true,
                connectionKnown: true,
                glassesConnected: true,
                cameraPermissionGranted: false
            ),
            .cameraPermissionRequired
        )
    }

    func testMetaDiagnosticAllowsFirstFrameProbeWhenAllGatesPass() {
        XCTAssertNil(
            MetaConnectionDiagnosticPolicy.preflight(
                registered: true,
                connectionKnown: true,
                glassesConnected: true,
                cameraPermissionGranted: true
            )
        )
    }

    func testMetaDiagnosticAllowsPermissionLookupAfterRegistrationAndConnectionAreKnown() {
        XCTAssertNil(
            MetaConnectionDiagnosticPolicy.preflight(
                registered: true,
                connectionKnown: true,
                glassesConnected: true,
                cameraPermissionGranted: nil
            )
        )
    }

    func testMetaPermissionRefreshInvalidatesStaleResultWithoutChangingOrdinaryLookup() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let controller = try String(
            contentsOf: root.appendingPathComponent("Sources/Services/MetaWearablesController.swift"),
            encoding: .utf8
        )
        let diagnostics = try String(
            contentsOf: root.appendingPathComponent("Sources/App/RootView.swift"),
            encoding: .utf8
        )
        let appModel = try String(
            contentsOf: root.appendingPathComponent("Sources/App/AppModel.swift"),
            encoding: .utf8
        )
        let view = diagnostics.split(separator: "private struct DiagnosticsView", maxSplits: 1)[1]
            .split(separator: "private struct", maxSplits: 1)[0]

        XCTAssertTrue(view.contains("refreshMetaCameraPermissionStatus()"))
        XCTAssertTrue(view.contains("onChange(of: scenePhase)"))
        XCTAssertTrue(view.contains("if phase == .active"))
        XCTAssertTrue(controller.contains("wearables.checkPermissionStatus(.camera)"))
        XCTAssertTrue(controller.contains("cameraPermissionCheckGeneration"))
        let ordinaryCheck = controller.split(separator: "func checkCameraPermission()", maxSplits: 1)[1]
            .split(separator: "private func checkCameraPermissionForDiagnostic", maxSplits: 1)[0]
        XCTAssertTrue(ordinaryCheck.contains("guard generation == cameraPermissionCheckGeneration"))
        XCTAssertFalse(ordinaryCheck.contains("lastConnectionDiagnosticErrorCode"))
        XCTAssertFalse(ordinaryCheck.contains("diagnosticReservationGeneration"))
        XCTAssertTrue(ordinaryCheck.contains("cameraPermissionCheckFailed = true"))

        let refresh = view.split(separator: "private func refreshMetaCameraPermissionStatus()", maxSplits: 1)[1]
            .split(separator: "#endif", maxSplits: 1)[0]
        XCTAssertTrue(refresh.contains("invalidateMetaDiagnosticResult()"))
        let invalidation = view.split(separator: "private func invalidateMetaDiagnosticResult()", maxSplits: 1)[1]
            .split(separator: "private var", maxSplits: 1)[0]
        XCTAssertTrue(invalidation.contains("!isAllDiagnosticTestsRunning"))
        XCTAssertTrue(invalidation.contains("!model.metaWearables.isConnectionDiagnosticRunning"))
        XCTAssertTrue(invalidation.contains("metaDiagnosticResult = nil"))
        XCTAssertTrue(invalidation.contains("invalidateConnectionDiagnosticResultForPermissionRefresh()"))
        let controllerInvalidation = controller
            .split(separator: "func invalidateConnectionDiagnosticResultForPermissionRefresh()", maxSplits: 1)[1]
            .split(separator: "func checkCameraPermission()", maxSplits: 1)[0]
        XCTAssertTrue(controllerInvalidation.contains("guard !isConnectionDiagnosticRunning"))
        XCTAssertTrue(controllerInvalidation.contains("lastConnectionDiagnosticStage = .notRun"))
        XCTAssertTrue(controllerInvalidation.contains("lastConnectionDiagnosticErrorCode = nil"))

        let report = appModel.split(separator: "func diagnosticLogText()", maxSplits: 1)[1]
            .split(separator: "private func diagnosticTimestamp", maxSplits: 1)[0]
        XCTAssertTrue(report.contains("hasCheckedCameraPermission"))
        XCTAssertTrue(report.contains("cameraPermissionCheckFailed"))
        XCTAssertTrue(report.contains("hasCameraPermission"))
        XCTAssertTrue(report.contains("ostatni test DAT"))
    }

    func testMetaDiagnosticPermissionQueryFailureIsUnavailable() {
        XCTAssertEqual(
            MetaConnectionDiagnosticPolicy.cameraPermissionResult(querySucceeded: false, granted: false),
            .unavailable
        )
    }

    func testMetaDiagnosticDeniedCameraPermissionRequiresApproval() {
        XCTAssertEqual(
            MetaConnectionDiagnosticPolicy.cameraPermissionResult(querySucceeded: true, granted: false),
            .cameraPermissionRequired
        )
    }

    func testMetaDiagnosticGrantedCameraPermissionAllowsStreamProbe() {
        XCTAssertNil(
            MetaConnectionDiagnosticPolicy.cameraPermissionResult(querySucceeded: true, granted: true)
        )
    }

#if canImport(ProactiviewMeta)
    @MainActor
    func testMetaControllerConfigurationFailureDoesNotAccessWearablesShared() {
        var sharedAccessCount = 0
        let result = MetaWearablesControllerInitializationPolicy.resolve(
            configure: { throw NSError(domain: "configuration-test", code: 1) },
            shared: { sharedAccessCount += 1; return NSObject() }
        )

        guard case let .failure(error) = result else {
            XCTFail("configuration failure must be returned without accessing Wearables.shared")
            return
        }
        XCTAssertEqual((error as NSError).domain, "configuration-test")
        XCTAssertEqual(sharedAccessCount, 0)
    }

    @MainActor
    func testMetaControllerUsesWearablesSharedOnlyAfterSuccessfulConfiguration() {
        let marker = NSObject()
        var sharedAccessCount = 0
        let result = MetaWearablesControllerInitializationPolicy.resolve(
            configure: {},
            shared: { sharedAccessCount += 1; return marker }
        )

        guard case let .success(interface) = result else {
            XCTFail("successful configuration must access and return Wearables.shared")
            return
        }
        XCTAssertTrue(interface === marker)
        XCTAssertEqual(sharedAccessCount, 1)
    }
#endif

    func testLocalTtsPlaybackPreferencesRoundTripAndLegacyDefaults() throws {
        let legacy = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(legacy.localTtsSpeedPercent, 100)
        XCTAssertEqual(legacy.localTtsVolumePercent, 100)

        let encodedSettings = try JSONDecoder().decode(AppSettings.self, from: Data("""
        {"languageCode":"pl","systemInstruction":"instrukcja","localTtsSpeedPercent":150,"localTtsVolumePercent":25}
        """.utf8))
        let encoded = try JSONEncoder().encode(encodedSettings)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        XCTAssertEqual(object["localTtsSpeedPercent"] as? Int, 150)
        XCTAssertEqual(object["localTtsVolumePercent"] as? Int, 25)
    }

    func testLocalTtsPlaybackPreferencesAreClampedToSupportedRanges() throws {
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data("""
        {"localTtsSpeedPercent":999,"localTtsVolumePercent":-20}
        """.utf8))
        XCTAssertEqual(settings.localTtsSpeedPercent, 200)
        XCTAssertEqual(settings.localTtsVolumePercent, 0)
    }

    func testMetaCallbackRequiresTheAppSchemeAndActionParameter() throws {
        let callback = try XCTUnwrap(URL(string: "proactiviewmeta://callback?metaWearablesAction=register"))
        let missingAction = try XCTUnwrap(URL(string: "proactiviewmeta://callback?source=other"))
        let foreignScheme = try XCTUnwrap(URL(string: "https://example.com/callback?metaWearablesAction=register"))

        XCTAssertTrue(MetaURLPolicy.shouldHandle(callback))
        XCTAssertFalse(MetaURLPolicy.shouldHandle(missingAction))
        XCTAssertFalse(MetaURLPolicy.shouldHandle(foreignScheme))
    }
}
