import Foundation
import AVFoundation

enum GeminiAPIKeyValidationError: LocalizedError {
    case noCompatibleLiveModels
    case changedDuringValidation

    var errorDescription: String? {
        switch self {
        case .noCompatibleLiveModels: L("settings.api_key_no_live_models")
        case .changedDuringValidation: L("settings.api_keys_changed_during_test")
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var conversations: [Conversation] = []
    @Published var callState: CallState = .idle
    @Published private(set) var liveTranscript: [TranscriptEntry] = []
    @Published var presentedError: String?
    @Published var homeNotice: String?
    @Published private(set) var voiceInvocationRequestID = 0
    @Published private(set) var isMicrophoneEnabled = true
    @Published private(set) var isCameraEnabled = false
    @Published private(set) var isCameraRequestedEnabled = false
    @Published private(set) var isUsingFrontCamera = false
    @Published private(set) var isLightEnabled = false
    @Published private(set) var isUsingMetaCamera = false
    @Published private(set) var isScreenSharing = false
    @Published private(set) var isSavingPhoto = false
    @Published private(set) var isComposingMessage = false
    @Published var isTranscriptVisible = true
    @Published private(set) var settings = AppSettings()
    @Published private(set) var liveModels: [GeminiLiveModel] = []
    @Published private(set) var isLoadingLiveModels = false
    @Published private(set) var assistantVoices: [GeminiVoiceOption] = AppSettings.availableVoices.map {
        GeminiVoiceOption(id: $0, name: $0, usesDemo: false)
    }
    @Published private(set) var isLoadingVoices = false
    @Published private(set) var previewingVoiceID: String?
    @Published private(set) var geminiTechnicalState = "Nie połączono"
    @Published private(set) var microphoneTechnicalState = "Nieaktywny"
    @Published private(set) var phoneCameraDiagnostic = DiagnosticTestStatus()
    @Published private(set) var microphoneDiagnostic = DiagnosticTestStatus()
    @Published private(set) var geminiConnectionDiagnostic = DiagnosticTestStatus()
    @Published private(set) var isDeviceDiagnosticRunning = false

    let store: ConversationStore
    let keyStore: APIKeyStore
    let settingsStore: AppSettingsStore
    private let fetchLiveModels: @Sendable (String) async throws -> [GeminiLiveModel]
    private let diagnosticProbeOverrides: DeviceDiagnosticProbeOverrides?
    private let transport = GeminiLiveTransport()
    private let audio = LiveAudioEngine()
    private let localTranscriptSpeaker = LocalTranscriptSpeaker()
#if canImport(MWDATCore) && canImport(MWDATCamera)
    let metaWearables = MetaWearablesController()
    private var metaCameraUnavailableForCurrentConnection = false
    private var activeMetaCameraQuality: CameraFrameQuality?
#endif
    private let callSounds = CallSoundPlayer()
    private lazy var camera = LiveCameraController()
    #if os(macOS)
    private let screenCapture = MacScreenCaptureController()
    #endif
    private var eventTask: Task<Void, Never>?
    private var activeTranscriptSpeaker: Bool?
    private var continuedConversationID: UUID?
    private var diagnosticAudioPacketCount = 0
    private var diagnosticPCMBufferCount = 0
#if canImport(MWDATCore) && canImport(MWDATCamera)
    private var diagnosticMetaFrameCount = 0
#endif
    private var preConnectionResponseAudio: [Data] = []
    private var shouldStartCameraForSession = false
    private var connectionCuePlayed = false
    private var localTtsActive = false
    private var localSpeechPlaybackActive = false
    private var remoteResponsePlaybackActive = false
    private var voicePreviewPlayer: AVAudioPlayer?
    private var voicePreviewGeneration = UUID()
    private var shakeRestoreState: (microphone: Bool, camera: Bool, light: Bool)?
    private var cameraWasEnabledBeforeMessageComposition = false
    private var lightWasEnabledBeforeMessageComposition = false
    private var cameraStartInProgress = false
    private var liveModelsRefreshGeneration = UUID()
    private var liveModelsAPIKeySnapshot: Set<String>?
    private var apiKeyValidationGeneration = UUID()
    private var activeConnectionAPIKeys: [String]?

    init(
        store: ConversationStore = ConversationStore(),
        keyStore: APIKeyStore = APIKeyStore(),
        settingsStore: AppSettingsStore = AppSettingsStore(),
        modelCatalogFetcher: @escaping @Sendable (String) async throws -> [GeminiLiveModel] = { apiKey in
            try await GeminiLiveModelCatalog.fetchModels(apiKey: apiKey)
        },
        diagnosticProbeOverrides: DeviceDiagnosticProbeOverrides? = nil
    ) {
        self.store = store
        self.keyStore = keyStore
        self.settingsStore = settingsStore
        self.fetchLiveModels = modelCatalogFetcher
        self.diagnosticProbeOverrides = diagnosticProbeOverrides
#if canImport(MWDATCore) && canImport(MWDATCamera)
        metaWearables.onConnectionChange = { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.metaCameraUnavailableForCurrentConnection = false
                guard self.settings.automaticCameraSource,
                      self.isCameraEnabled,
                      self.callState == .connecting || self.callState == .connected || self.callState == .reconnecting else { return }
                await self.applyCameraState(enabled: true)
            }
        }
        metaWearables.onUnexpectedSessionStop = { [weak self] in
            Task { @MainActor in
                await self?.handleMetaCameraFailure(L("meta.session_stopped"))
            }
        }
        metaWearables.onCameraStreamFailure = { [weak self] message in
            Task { @MainActor in
                await self?.handleMetaCameraFailure(message)
            }
        }
        metaWearables.onVoiceInvocation = { [weak self] in
            guard let self else { return false }
            return self.requestVoiceConversation()
        }
        metaWearables.isConversationActive = { [weak self] in
            guard let self else { return true }
            return self.callState == .connecting || self.callState == .connected || self.callState == .reconnecting
        }
        metaWearables.onVoiceInvocationError = { [weak self] message in
            self?.presentedError = message
        }
#endif
    }

    func load() async {
        do {
            conversations = try await store.load().sorted { $0.updatedAt > $1.updatedAt }
        } catch {
            presentedError = error.localizedDescription
            return
        }

        do {
            let loadedSettings = try await settingsStore.load()
            AppLocalization.setLanguage(loadedSettings.languageCode)
            settings = loadedSettings
#if canImport(MWDATCore) && canImport(MWDATCamera)
            metaWearables.startMonitoring()
#endif
        } catch {
            let code = AppSettingsReadDiagnostic.safeCode(for: error) ?? "other"
            diagnostic("settings_read_error category_code=\(code)")
            presentedError = error.localizedDescription
        }
    }

    func saveSettings(_ newSettings: AppSettings) async {
        let previousSettings = settings
        do {
            try await settingsStore.save(newSettings)
            AppLocalization.setLanguage(newSettings.languageCode)
            settings = newSettings
            if previousSettings.conversationTranscriptionEnabled != newSettings.conversationTranscriptionEnabled,
               !newSettings.conversationTranscriptionEnabled {
                liveTranscript.removeAll()
                continuedConversationID = nil
            }
            if previousSettings.localTtsEnabled != newSettings.localTtsEnabled
                || (newSettings.localTtsEnabled && (
                    previousSettings.languageCode != newSettings.languageCode
                    || previousSettings.localTtsSpeedPercent != newSettings.localTtsSpeedPercent
                    || previousSettings.localTtsVolumePercent != newSettings.localTtsVolumePercent
                )) {
                if callState == .connecting || callState == .connected || callState == .reconnecting {
                    audio.interruptPlayback()
                    configureLocalTtsMode()
                    if newSettings.localTtsEnabled && !localTtsActive {
                        presentedError = L("settings.local_tts_unavailable")
                    }
                } else {
                    localTranscriptSpeaker.stop()
                    localTtsActive = false
                }
            }
            if previousSettings.echoProtection != newSettings.echoProtection,
               callState == .connected || callState == .reconnecting {
                audio.setCaptureEnabled(
                    isMicrophoneEnabled
                        && (!newSettings.echoProtection
                            || (!remoteResponsePlaybackActive && !localSpeechPlaybackActive))
                )
            }
#if canImport(MWDATCore) && canImport(MWDATCamera)
            if (previousSettings.automaticCameraSource != newSettings.automaticCameraSource
                || previousSettings.phoneCameraFrameQuality != newSettings.phoneCameraFrameQuality
                || previousSettings.metaCameraFrameQuality != newSettings.metaCameraFrameQuality),
               isCameraEnabled,
               callState == .connecting || callState == .connected || callState == .reconnecting {
                await applyCameraState(enabled: true)
            }
#endif
        } catch {
            presentedError = error.localizedDescription
        }
    }

#if canImport(MWDATCore) && canImport(MWDATCamera)
    func startMetaRegistration() async {
        do { try await metaWearables.startRegistration() }
        catch { presentedError = error.localizedDescription }
    }

    func startMetaUnregistration() async {
        do { try await metaWearables.startUnregistration() }
        catch { presentedError = error.localizedDescription }
    }

    func openMetaGlassesAppUpdate() async {
        do { try await metaWearables.openGlassesAppUpdate() }
        catch { presentedError = error.localizedDescription }
    }

    func requestMetaCameraPermission() async {
        do {
            let granted = try await metaWearables.requestCameraPermission()
            homeNotice = L(granted ? "meta.camera_permission_granted" : "meta.camera_permission_denied")
            if granted, settings.automaticCameraSource, isCameraEnabled {
                await applyCameraState(enabled: true)
            }
        } catch {
            presentedError = error.localizedDescription
        }
    }

    func handleMetaURL(_ url: URL) async {
        do { _ = try await metaWearables.handleURL(url) }
        catch { presentedError = error.localizedDescription }
    }

    private func requestVoiceConversation() -> Bool {
        guard !metaWearables.isConnectionDiagnosticRunning else {
            presentedError = L("settings.meta_connection_test_busy")
            return false
        }
        guard callState == .idle || callState == .ended else {
            presentedError = L("meta.voice_call_active")
            return false
        }
        homeNotice = nil
        voiceInvocationRequestID += 1
        return true
    }
#endif

    func exportArchive(includeAPIKey: Bool) throws -> ProactiviewArchiveDocument {
        let archive = PortableArchive(
            format: "Proactiview",
            version: 1,
            settings: PortableSettings(
                apiKey: includeAPIKey ? try keyStore.read() : nil,
                voice: settings.voiceName,
                language: settings.languageCode,
                windowsCameraId: settings.windowsCameraId,
                echoProtection: settings.echoProtection,
                prompts: [settings.languageCode: settings.systemInstruction],
                friendlyCaptureNames: settings.friendlyCaptureNames,
                captureNameDateTime: settings.captureNameDateTime
            ),
            conversations: conversations
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return ProactiviewArchiveDocument(data: try encoder.encode(archive))
    }

    func importArchive(_ data: Data) async {
        do {
            let archive = try await store.importArchive(data)
            if let key = archive.settings.apiKey?.trimmingCharacters(in: .whitespacesAndNewlines),
               !key.isEmpty,
               !(try keyStore.readAll()).contains(key) {
                _ = try await testAndSaveAPIKeys(from: Data(key.utf8), appending: true)
            }
            var importedSettings = settings
            importedSettings.voiceName = archive.settings.voice ?? ""
            importedSettings.echoProtection = archive.settings.echoProtection ?? false
            let importedLanguage = archive.settings.language ?? AppSettings.defaultLanguageCode
            importedSettings.languageCode = AppSettings.supportedLanguageCodes.contains(importedLanguage)
                ? importedLanguage
                : AppSettings.defaultLanguageCode
            let importedInstruction = archive.settings.prompts?[importedSettings.languageCode] ?? ""
            importedSettings.systemInstruction = importedInstruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? AppSettings.defaultSystemInstruction(for: importedSettings.languageCode)
                : importedInstruction
            importedSettings.windowsCameraId = archive.settings.windowsCameraId ?? ""
            importedSettings.friendlyCaptureNames = archive.settings.friendlyCaptureNames ?? importedSettings.friendlyCaptureNames
            importedSettings.captureNameDateTime = archive.settings.captureNameDateTime ?? importedSettings.captureNameDateTime
            try await settingsStore.save(importedSettings)
            let importedConversations = try await store.mergeImported(archive.conversations)
            AppLocalization.setLanguage(importedSettings.languageCode)
            settings = importedSettings
            conversations = importedConversations.sorted { $0.updatedAt > $1.updatedAt }
        } catch {
            presentedError = error.localizedDescription
        }
    }

    func testAndSaveAPIKeys(from data: Data, appending: Bool) async throws -> Int {
        let generation = UUID()
        apiKeyValidationGeneration = generation
        let importedKeys = try GeminiAPIKeyFileParser.parse(data)
        let existingKeys = try keyStore.readAll()
        if appending && importedKeys.contains(where: { existingKeys.contains($0) }) {
            throw GeminiAPIKeyFileParser.ParseError.duplicateKeys
        }
        let candidates = appending ? existingKeys + importedKeys : importedKeys
        _ = try GeminiAPIKeyFileParser.normalize(candidates)

        let importedModels = try await fetchCommonModels(for: importedKeys)
        let commonModels: [GeminiLiveModel]
        if appending && !existingKeys.isEmpty {
            let existingModels: [GeminiLiveModel]
            if liveModelsAPIKeySnapshot == Set(existingKeys) {
                existingModels = liveModels
            } else {
                existingModels = try await fetchCommonModels(for: existingKeys)
            }
            let importedModelIDs = Set(importedModels.map(\.id))
            commonModels = existingModels.filter { importedModelIDs.contains($0.id) }.sorted { $0.id < $1.id }
        } else {
            commonModels = importedModels
        }
        guard !commonModels.isEmpty else { throw GeminiAPIKeyValidationError.noCompatibleLiveModels }

        guard generation == apiKeyValidationGeneration else {
            throw GeminiAPIKeyValidationError.changedDuringValidation
        }
        guard try keyStore.replaceAllIfUnchanged(expected: existingKeys, replacement: candidates) else {
            throw GeminiAPIKeyValidationError.changedDuringValidation
        }
        liveModelsAPIKeySnapshot = Set(candidates)
        liveModelsRefreshGeneration = UUID()
        isLoadingLiveModels = false
        await applyLiveModels(commonModels)
        return importedKeys.count
    }

    func hasAPIKey() -> Bool {
        do { return !(try keyStore.readAll()).isEmpty }
        catch {
            presentedError = error.localizedDescription
            return false
        }
    }

    var canRunDeviceDiagnostics: Bool {
        guard !isDeviceDiagnosticRunning,
              previewingVoiceID == nil,
              !isSavingPhoto,
              !isComposingMessage,
              !cameraStartInProgress else { return false }
        switch callState {
        case .connecting, .connected, .reconnecting:
            return false
        default:
            break
        }
#if canImport(MWDATCore) && canImport(MWDATCamera)
        return !metaWearables.isConnectionDiagnosticRunning
#else
        return true
#endif
    }

    func invalidateDeviceDiagnosticResults() {
        phoneCameraDiagnostic.resetIfNotRunning()
        microphoneDiagnostic.resetIfNotRunning()
        geminiConnectionDiagnostic.resetIfNotRunning()
    }

    func runPhoneCameraDiagnostic() async {
        if let probe = diagnosticProbeOverrides?.phoneCamera {
            await runInjectedDiagnostic(probe, kind: .phoneCamera)
            return
        }
        guard canRunDeviceDiagnostics else { return }
        phoneCameraDiagnostic.begin()
        isDeviceDiagnosticRunning = true
        defer { isDeviceDiagnosticRunning = false }

#if targetEnvironment(simulator)
        phoneCameraDiagnostic.finish(.unavailable)
        return
#else
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
            phoneCameraDiagnostic.finish(.permissionRequired)
            return
        }
        let position: LiveCameraController.CameraPosition
        if camera.hasBackCamera {
            position = .back
        } else if camera.hasFrontCamera {
            position = .front
        } else {
            phoneCameraDiagnostic.finish(.unavailable)
            return
        }

        let (frames, continuation) = AsyncStream<Bool>.makeStream()
        do {
            try await camera.start(position: position, quality: settings.phoneCameraFrameQuality) { jpeg in
                continuation.yield(!jpeg.isEmpty)
                continuation.finish()
            }
            let receivedFrame = await waitForDiagnosticSample(frames, timeout: .seconds(5))
            continuation.finish()
            await camera.stopAndWait()
            phoneCameraDiagnostic.finish(receivedFrame ? .success : .failure)
        } catch {
            continuation.finish()
            await camera.stopAndWait()
            phoneCameraDiagnostic.finish(.failure)
        }
#endif
    }

    func runMicrophoneDiagnostic() async {
        if let probe = diagnosticProbeOverrides?.microphone {
            uiTestDiagnosticTrace("microphone.override.enter")
            await runInjectedDiagnostic(probe, kind: .microphone)
            uiTestDiagnosticTrace("microphone.override.return state=\(microphoneDiagnostic.state.rawValue) deviceRunning=\(isDeviceDiagnosticRunning)")
            return
        }
        let canStart = canRunDeviceDiagnostics
        uiTestDiagnosticTrace("microphone.hardware.canRun=\(canStart)")
        guard canStart else { return }
        microphoneDiagnostic.begin()
        isDeviceDiagnosticRunning = true
        defer { isDeviceDiagnosticRunning = false }

        guard microphonePermissionIsGranted else {
            microphoneDiagnostic.finish(.permissionRequired)
            return
        }
        let microphone = LiveAudioEngine()
        let (samples, continuation) = AsyncStream<Bool>.makeStream()
        do {
            try microphone.start(captureHandler: { pcm in
                continuation.yield(!pcm.isEmpty)
                continuation.finish()
            })
            let receivedSample = await waitForDiagnosticSample(samples, timeout: .seconds(5))
            continuation.finish()
            microphone.stop()
            microphoneDiagnostic.finish(receivedSample ? .success : .failure)
        } catch {
            continuation.finish()
            microphone.stop()
            microphoneDiagnostic.finish(.failure)
        }
    }

    func runGeminiConnectionDiagnostic() async {
        if let probe = diagnosticProbeOverrides?.geminiConnection {
            await runInjectedDiagnostic(probe, kind: .geminiConnection)
            return
        }
        guard canRunDeviceDiagnostics else { return }
        geminiConnectionDiagnostic.begin()
        isDeviceDiagnosticRunning = true
        defer { isDeviceDiagnosticRunning = false }

        let probe = GeminiLiveTransport()
        do {
            let keys = try keyStore.readAll()
            guard !keys.isEmpty else {
                geminiConnectionDiagnostic.finish(.failure)
                return
            }
            let events = await probe.eventStream()
            let configuration = GeminiLiveConfiguration(
                instruction: "",
                voiceName: "",
                history: [],
                videoEnabled: false,
                lightControlEnabled: false,
                screenSharingAvailable: false,
                photoCaptureAvailable: false
            )
            try await probe.connect(apiKeys: keys, configuration: configuration)
            let connected = await waitForGeminiSetup(events, timeout: .seconds(15))
            if connected {
                let activeKeyIndex = await probe.currentAPIKeyIndex()
                if activeKeyIndex > 0 {
                    if !keys.indices.contains(activeKeyIndex) {
                        diagnostic("promowanie klucza API Gemini nie powiodło się")
                    } else {
                        do {
                            let promoted = try keyStore.promoteIfUnchanged(
                                expected: keys,
                                acceptedKey: keys[activeKeyIndex]
                            )
                            if !promoted {
                                diagnostic("klucz diagnostyczny: pominięto promocję po zmianie pierścienia")
                            }
                        } catch {
                            diagnostic("promowanie klucza API Gemini nie powiodło się")
                        }
                    }
                }
            }
            await probe.close()
            geminiConnectionDiagnostic.finish(connected ? .success : .failure)
        } catch {
            await probe.close()
            geminiConnectionDiagnostic.finish(.failure)
        }
    }

    private func uiTestDiagnosticTrace(_ message: String) {
#if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("-ui-test-deterministic-diagnostics") else { return }
        print("UI_TEST_DIAGNOSTIC_TRACE \(message)")
#endif
    }

    func runAllDeviceDiagnostics() async {
        let canStart = canRunDeviceDiagnostics
        uiTestDiagnosticTrace("run-all.begin canRun=\(canStart) deviceRunning=\(isDeviceDiagnosticRunning)")
        guard canStart else { return }
        await runPhoneCameraDiagnostic()
        uiTestDiagnosticTrace("run-all.after-phone-camera state=\(phoneCameraDiagnostic.state.rawValue) deviceRunning=\(isDeviceDiagnosticRunning)")
        await runMicrophoneDiagnostic()
        uiTestDiagnosticTrace("run-all.after-microphone state=\(microphoneDiagnostic.state.rawValue) deviceRunning=\(isDeviceDiagnosticRunning)")
        await runGeminiConnectionDiagnostic()
        uiTestDiagnosticTrace("run-all.after-gemini state=\(geminiConnectionDiagnostic.state.rawValue) deviceRunning=\(isDeviceDiagnosticRunning)")
    }

    private enum DeviceDiagnosticKind {
        case phoneCamera
        case microphone
        case geminiConnection
    }

    private func runInjectedDiagnostic(
        _ probe: DeviceDiagnosticProbeOverrides.Probe,
        kind: DeviceDiagnosticKind
    ) async {
        let canStart = canRunDeviceDiagnostics
        uiTestDiagnosticTrace("injected.\(String(describing: kind)) canRun=\(canStart) deviceRunning=\(isDeviceDiagnosticRunning)")
        guard canStart else { return }
        isDeviceDiagnosticRunning = true
        defer { isDeviceDiagnosticRunning = false }

        switch kind {
        case .phoneCamera:
            phoneCameraDiagnostic.begin()
        case .microphone:
            microphoneDiagnostic.begin()
        case .geminiConnection:
            geminiConnectionDiagnostic.begin()
        }

        let result = await probe()
        switch kind {
        case .phoneCamera:
            phoneCameraDiagnostic.finish(result)
        case .microphone:
            microphoneDiagnostic.finish(result)
        case .geminiConnection:
            geminiConnectionDiagnostic.finish(result)
        }
    }

    private var microphonePermissionIsGranted: Bool {
#if os(iOS)
        AVAudioSession.sharedInstance().recordPermission == .granted
#else
        AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
#endif
    }

    private func waitForDiagnosticSample(_ samples: AsyncStream<Bool>, timeout: Duration) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                for await received in samples { return received }
                return false
            }
            group.addTask {
                do {
                    try await Task.sleep(for: timeout)
                    return false
                } catch {
                    return false
                }
            }
            let result = await group.next() ?? false
            group.cancelAll()
            return result
        }
    }

    private func waitForGeminiSetup(
        _ events: AsyncThrowingStream<GeminiLiveTransport.Event, Error>,
        timeout: Duration
    ) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                do {
                    for try await event in events {
                        if case .connected = event { return true }
                        if case .ended = event { return false }
                    }
                } catch {
                    return false
                }
                return false
            }
            group.addTask {
                do {
                    try await Task.sleep(for: timeout)
                    return false
                } catch {
                    return false
                }
            }
            let result = await group.next() ?? false
            group.cancelAll()
            return result
        }
    }

    private var localizedVoiceSampleText: String {
        let localized = L("settings.voice_sample_text")
        let displayName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Proactiview"
        return localized.replacingOccurrences(of: "Proactiview", with: displayName)
    }

    func loadAssistantVoices(languageCode: String? = nil) async {
        guard !isLoadingVoices else { return }
        isLoadingVoices = true
        defer { isLoadingVoices = false }
        do {
            guard let key = try keyStore.read(), !key.isEmpty else { return }
            let code = languageCode ?? settings.languageCode
            let remote = try await GeminiVoiceService.voices(apiKey: key, locale: Locale(identifier: code))
            let standard = AppSettings.availableVoices.map {
                GeminiVoiceOption(id: $0, name: $0, usesDemo: false)
            }
            assistantVoices = standard + remote.filter { candidate in
                !standard.contains(where: { $0.id.caseInsensitiveCompare(candidate.id) == .orderedSame })
            }
        } catch {
            VoicePreviewDiagnostics.write("catalog error=\(error.localizedDescription)")
            assistantVoices = AppSettings.availableVoices.map {
                GeminiVoiceOption(id: $0, name: $0, usesDemo: false)
            }
        }
    }

    func previewAssistantVoice(id: String) async {
        if let current = previewingVoiceID {
            stopVoicePreview()
            if current == id { return }
        }
        guard let voice = assistantVoices.first(where: { $0.id == id }) else { return }
        let generation = UUID()
        voicePreviewGeneration = generation
        previewingVoiceID = id
        defer {
            if voicePreviewGeneration == generation {
                previewingVoiceID = nil
                voicePreviewPlayer = nil
            }
        }
        do {
            let key = try keyStore.read() ?? ""
            let data = try await GeminiVoiceService.preview(
                voice: voice,
                apiKey: key,
                sampleText: localizedVoiceSampleText
            )
            guard voicePreviewGeneration == generation else { return }
            let player = try AVAudioPlayer(data: data)
            voicePreviewPlayer = player
            player.prepareToPlay()
            let started = player.play()
            VoicePreviewDiagnostics.write(
                "player voice=\(voice.id.isEmpty ? "default" : voice.id) started=\(started) duration=\(player.duration)"
            )
            while player.isPlaying && !Task.isCancelled && voicePreviewGeneration == generation {
                try await Task.sleep(for: .milliseconds(100))
            }
        } catch {
            guard voicePreviewGeneration == generation else { return }
            VoicePreviewDiagnostics.write(
                "error voice=\(voice.id.isEmpty ? "default" : voice.id) domain=\((error as NSError).domain) code=\((error as NSError).code)"
            )
            presentedError = (error as? GeminiVoiceError)?.errorDescription ?? L("settings.voice_preview_error")
        }
    }

    func stopVoicePreview() {
        voicePreviewGeneration = UUID()
        voicePreviewPlayer?.stop()
        voicePreviewPlayer = nil
        previewingVoiceID = nil
    }

    func shareableConversationText(_ conversation: Conversation) -> String {
        let title = conversation.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? L("call.default_name")
            : conversation.name
        return ConversationShareFormatter.format(
            name: title,
            transcript: conversation.transcript,
            userLabel: L("speaker.user"),
            geminiLabel: L("speaker.gemini")
        )
    }

    func toggleFavorite(_ id: UUID) async {
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[index].favorite.toggle()
        conversations[index].updatedAt = Int64(Date().timeIntervalSince1970 * 1_000)
        do { try await store.save(conversations) }
        catch { presentedError = error.localizedDescription }
    }

    func deleteConversation(_ id: UUID) async {
        conversations.removeAll { $0.id == id }
        do { try await store.save(conversations) }
        catch { presentedError = error.localizedDescription }
    }

    func deleteConversations(_ ids: Set<UUID>) async {
        conversations.removeAll { ids.contains($0.id) }
        do { try await store.save(conversations) }
        catch { presentedError = error.localizedDescription }
    }

    func setFavorite(_ ids: Set<UUID>, favorite: Bool) async {
        for index in conversations.indices where ids.contains(conversations[index].id) {
            conversations[index].favorite = favorite
            conversations[index].updatedAt = Int64(Date().timeIntervalSince1970 * 1_000)
        }
        do { try await store.save(conversations) }
        catch { presentedError = error.localizedDescription }
    }

    func renameConversation(_ id: UUID, name: String) async {
        let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty,
              let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[index].name = normalized
        conversations[index].updatedAt = Int64(Date().timeIntervalSince1970 * 1_000)
        do { try await store.save(conversations) }
        catch { presentedError = error.localizedDescription }
    }

    private func fetchCommonModels(for keys: [String]) async throws -> [GeminiLiveModel] {
        guard !keys.isEmpty else { return [] }
        var commonByID: [String: GeminiLiveModel]?
        for key in keys {
            let available = try await fetchLiveModels(key)
            let availableByID = Dictionary(
                available.map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first }
            )
            if let current = commonByID {
                commonByID = current.filter { availableByID[$0.key] != nil }
            } else {
                commonByID = availableByID
            }
        }
        return (commonByID.map { Array($0.values) } ?? []).sorted { $0.id < $1.id }
    }

    private func applyLiveModels(_ models: [GeminiLiveModel]) async {
        liveModels = models
        guard !models.isEmpty,
              !models.contains(where: { $0.id == settings.liveModelName }) else { return }
        let fallback = models.first(where: { $0.id == "gemini-4-live" }) ?? models[0]
        var updatedSettings = settings
        updatedSettings.liveModelName = fallback.id
        settings = updatedSettings
        do { try await settingsStore.save(updatedSettings) }
        catch { presentedError = error.localizedDescription }
    }

    func refreshLiveModels() async {
        let generation = UUID()
        liveModelsRefreshGeneration = generation
        isLoadingLiveModels = true

        let keys: [String]
        do {
            keys = try keyStore.readAll()
        } catch {
            guard generation == liveModelsRefreshGeneration else { return }
            liveModels = []
            liveModelsAPIKeySnapshot = nil
            isLoadingLiveModels = false
            presentedError = error.localizedDescription
            return
        }
        guard !keys.isEmpty else {
            guard generation == liveModelsRefreshGeneration else { return }
            liveModels = []
            liveModelsAPIKeySnapshot = Set(keys)
            isLoadingLiveModels = false
            return
        }

        let models: [GeminiLiveModel]
        do {
            models = try await fetchCommonModels(for: keys)
        } catch {
            guard generation == liveModelsRefreshGeneration else { return }
            if liveModelsAPIKeySnapshot != Set(keys) {
                liveModels = []
                liveModelsAPIKeySnapshot = nil
            }
            isLoadingLiveModels = false
            return
        }
        guard generation == liveModelsRefreshGeneration else { return }

        do {
            let currentKeys = try keyStore.readAll()
            guard currentKeys == keys else {
                liveModels = []
                isLoadingLiveModels = false
                return
            }
        } catch {
            guard generation == liveModelsRefreshGeneration else { return }
            liveModels = []
            isLoadingLiveModels = false
            presentedError = error.localizedDescription
            return
        }

        liveModelsAPIKeySnapshot = Set(keys)
        await applyLiveModels(models)
        guard generation == liveModelsRefreshGeneration else { return }
        isLoadingLiveModels = false
    }

    func startConversation(continuing conversation: Conversation? = nil) async {
        guard callState == .idle || callState == .ended else { return }
        homeNotice = nil
        resetDiagnostics()
        diagnosticAudioPacketCount = 0
        diagnosticPCMBufferCount = 0
#if canImport(MWDATCore) && canImport(MWDATCamera)
        diagnosticMetaFrameCount = 0
#endif
        connectionCuePlayed = false
        preConnectionResponseAudio.removeAll(keepingCapacity: true)
        callSounds.cancelPendingConnectionCue()
        diagnostic("start rozmowy")
        let apiKeys: [String]
        do {
            let storedKeys = try keyStore.readAll()
            guard !storedKeys.isEmpty else {
                presentedError = L("home.no_key")
                return
            }
            apiKeys = storedKeys
        } catch {
            presentedError = error.localizedDescription
            return
        }

        if settings.conversationTranscriptionEnabled {
            liveTranscript = conversation?.transcript ?? []
            continuedConversationID = conversation?.id
        } else {
            liveTranscript = []
            continuedConversationID = nil
        }

        callState = .connecting
        geminiTechnicalState = "Łączenie i uwierzytelnianie"
        microphoneTechnicalState = "Oczekiwanie na połączenie z Gemini"
        configureLocalTtsMode()
        if settings.localTtsEnabled && !localTtsActive {
            presentedError = L("settings.local_tts_unavailable")
        }
        guard await LiveAudioEngine.requestRecordPermission() else {
            callState = .failed(L("call.microphone_permission_error"))
            presentedError = L("call.microphone_permission_error")
            return
        }

        var metaCameraAuthorized = false
#if canImport(MWDATCore) && canImport(MWDATCamera)
        if settings.automaticCameraSource, metaWearables.isDeviceConnected {
            metaCameraAuthorized = await metaWearables.checkCameraPermission()
        }
#endif
        let cameraAuthorized: Bool
        if metaCameraAuthorized {
            cameraAuthorized = true
        } else {
            cameraAuthorized = await LiveCameraController.requestPermission()
        }
        shouldStartCameraForSession = metaCameraAuthorized
            || (cameraAuthorized && (camera.hasBackCamera || camera.hasFrontCamera))

        do {
            let stream = await transport.eventStream()
            eventTask = Task { [weak self] in
                do {
                    for try await event in stream {
                        guard let self else { return }
                        await self.handle(event)
                    }
                } catch {
                    guard let self else { return }
                    await self.finishWithError(error)
                }
            }
            let configuration = GeminiLiveConfiguration(
                instruction: settings.systemInstructionEnabled
                    ? (settings.systemInstruction.isEmpty
                        ? AppSettings.defaultSystemInstruction(for: settings.languageCode)
                        : settings.systemInstruction)
                    : "",
                voiceName: settings.voiceName,
                history: conversation?.transcript ?? [],
                greeting: settings.greeting,
                modelName: settings.liveModelName,
                videoEnabled: GeminiLiveConfiguration.interactiveCallSupportsVideo,
                lightControlEnabled: !metaCameraAuthorized && shouldStartCameraForSession && camera.hasTorch,
                screenSharingAvailable: Self.screenSharingIsAvailable,
                photoCaptureAvailable: shouldStartCameraForSession
            )
            let turnCoverage = configuration.videoEnabled
                ? "TURN_INCLUDES_AUDIO_ACTIVITY_AND_ALL_VIDEO"
                : "TURN_INCLUDES_ONLY_ACTIVITY"
            diagnostic(
                "Gemini video setup: videoEnabled=\(configuration.videoEnabled) " +
                "proactiveVideo=\(configuration.videoEnabled) turnCoverage=\(turnCoverage)"
            )
            activeConnectionAPIKeys = apiKeys
            try await transport.connect(apiKeys: apiKeys, configuration: configuration)
        } catch {
            await finishWithError(error)
        }
    }

    func endConversation() async {
        let wasConnected = callState == .connected || callState == .reconnecting
        activeConnectionAPIKeys = nil
        eventTask?.cancel()
        eventTask = nil
        audio.stop()
        localTranscriptSpeaker.stop()
        localTtsActive = false
        localSpeechPlaybackActive = false
        remoteResponsePlaybackActive = false
        camera.stop()
#if canImport(MWDATCore) && canImport(MWDATCamera)
        let metaSessionStopped = await metaWearables.stopCamera()
        isUsingMetaCamera = false
        activeMetaCameraQuality = nil
        if !metaSessionStopped {
            presentedError = metaWearables.lastError ?? L("meta.session_stop_timeout")
        }
#endif
        #if os(macOS)
        await screenCapture.stop()
        #endif
        await transport.close()
        activeTranscriptSpeaker = nil
        preConnectionResponseAudio.removeAll(keepingCapacity: true)
        callState = .ended
        homeNotice = L("call.ended_notice")
        isCameraEnabled = false
        isCameraRequestedEnabled = false
        isLightEnabled = false
        isScreenSharing = false
        geminiTechnicalState = "Rozłączono"
        microphoneTechnicalState = "Nieaktywny"
        AccessibilityAnnouncer.announce(L("call.state_ended"))
        if wasConnected { callSounds.play(.disconnect) }
        await saveLiveConversationIfNeeded()
    }

    func sendTextMessage(_ text: String) async -> Bool {
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty, callState == .connected else {
            presentedError = L("call.message_error")
            return false
        }
        do {
            try await transport.sendText(message)
            activeTranscriptSpeaker = nil
            appendTranscript(gemini: false, text: message)
            return true
        } catch {
            presentedError = L("call.message_error")
            return false
        }
    }

    func setComposingMessage(_ composing: Bool) async -> Bool {
        if composing {
            guard !isComposingMessage, callState == .connected else { return false }
            isComposingMessage = true
            cameraWasEnabledBeforeMessageComposition = isCameraEnabled || cameraStartInProgress
            lightWasEnabledBeforeMessageComposition = isLightEnabled
            guard isCameraEnabled else { return true }
#if canImport(MWDATCore) && canImport(MWDATCamera)
            if isUsingMetaCamera {
                let stopped = await metaWearables.stopCamera()
                guard stopped else {
                    isComposingMessage = false
                    cameraWasEnabledBeforeMessageComposition = false
                    lightWasEnabledBeforeMessageComposition = false
                    presentedError = metaWearables.lastError ?? L("meta.session_stop_timeout")
                    return false
                }
                isUsingMetaCamera = false
                activeMetaCameraQuality = nil
            } else {
                camera.stop()
            }
#else
            camera.stop()
#endif
            isCameraEnabled = false
            isLightEnabled = false
            return true
        }

        guard isComposingMessage else { return true }
        isComposingMessage = false
        let restoreCamera = cameraWasEnabledBeforeMessageComposition
        let restoreLight = lightWasEnabledBeforeMessageComposition
        cameraWasEnabledBeforeMessageComposition = false
        lightWasEnabledBeforeMessageComposition = false
        guard restoreCamera, callState == .connected, isCameraRequestedEnabled else { return true }
        await applyCameraState(enabled: true)
        if restoreLight, isCameraEnabled, !isUsingMetaCamera {
            do { try await setLight(enabled: true) }
            catch { presentedError = error.localizedDescription }
        }
        return true
    }

    func toggleMicrophone() {
        isMicrophoneEnabled.toggle()
        audio.setCaptureEnabled(
            isMicrophoneEnabled
                && (!settings.echoProtection
                    || (!remoteResponsePlaybackActive && !localSpeechPlaybackActive))
        )
        callSounds.play(isMicrophoneEnabled ? .enable : .disable)
    }

    func handleShakeGesture() async {
        guard !isComposingMessage,
              callState == .connecting || callState == .connected || callState == .reconnecting else { return }
        if let restore = shakeRestoreState {
            shakeRestoreState = nil
            if restore.microphone != isMicrophoneEnabled { toggleMicrophone() }
            if restore.camera, !isCameraEnabled { toggleCamera() }
            if restore.light, isCameraEnabled { try? await setLight(enabled: true) }
            AccessibilityAnnouncer.announce(L("call.media_resumed"))
            callSounds.play(.shakeon)
            return
        }

        shakeRestoreState = (isMicrophoneEnabled, isCameraEnabled, isLightEnabled)
        if isMicrophoneEnabled { toggleMicrophone() }
        if isCameraEnabled {
            camera.stop()
#if canImport(MWDATCore) && canImport(MWDATCamera)
            await metaWearables.stopCamera()
            isUsingMetaCamera = false
            activeMetaCameraQuality = nil
#endif
            isCameraEnabled = false
            isCameraRequestedEnabled = false
            isLightEnabled = false
        }
        AccessibilityAnnouncer.announce(L("call.media_paused"))
        callSounds.play(.shakeoff)
    }

    func toggleCamera() {
        #if os(macOS)
        if isScreenSharing {
            Task {
                await screenCapture.stop()
                isScreenSharing = false
                await applyCameraState(enabled: true)
            }
            return
        }
        #endif
        let shouldEnable = !isCameraRequestedEnabled
        isCameraRequestedEnabled = shouldEnable
        Task { await applyCameraState(enabled: shouldEnable) }
    }

    #if os(macOS)
    func toggleScreenSharing() async {
        if isScreenSharing {
            await screenCapture.stop()
            isScreenSharing = false
            callSounds.play(.disable)
            return
        }
        if isCameraEnabled {
            camera.stop()
            isCameraEnabled = false
            isCameraRequestedEnabled = false
        }
        do {
            try await screenCapture.start { [transport] jpeg in
                Task { await transport.sendVideo(jpeg) }
            }
            isScreenSharing = true
            callSounds.play(.enable)
        } catch {
            presentedError = error.localizedDescription
        }
    }
    #endif

    private func applyCameraState(enabled: Bool) async {
        if !enabled {
            camera.stop()
#if canImport(MWDATCore) && canImport(MWDATCamera)
            let metaSessionStopped = await metaWearables.stopCamera()
            isUsingMetaCamera = false
            activeMetaCameraQuality = nil
            if !metaSessionStopped {
                presentedError = metaWearables.lastError ?? L("meta.session_stop_timeout")
            }
#endif
            #if os(macOS)
            await screenCapture.stop()
#endif
            isCameraEnabled = false
            isCameraRequestedEnabled = false
            isLightEnabled = false
            isScreenSharing = false
            callSounds.play(.disable)
            return
        }
        guard !isComposingMessage, !cameraStartInProgress else { return }
        cameraStartInProgress = true
        defer { cameraStartInProgress = false }
#if canImport(MWDATCore) && canImport(MWDATCamera)
        if await startMetaCameraIfPreferred() {
            if !isComposingMessage { callSounds.play(.enable) }
            return
        }
        if isUsingMetaCamera {
            let stopped = await metaWearables.stopCamera()
            isUsingMetaCamera = false
            activeMetaCameraQuality = nil
            if !stopped {
                presentedError = metaWearables.lastError ?? L("meta.session_stop_timeout")
            }
        }
#endif
        guard await LiveCameraController.requestPermission() else {
            isCameraRequestedEnabled = false
            presentedError = "Proactiview potrzebuje dostępu do kamery, aby opisywać otoczenie."
            return
        }
        do {
            let position: LiveCameraController.CameraPosition = isUsingFrontCamera ? .front : .back
            try await camera.start(position: position, quality: settings.phoneCameraFrameQuality) { [transport] jpeg in
                Task { await transport.sendVideo(jpeg) }
            }
            guard !isComposingMessage else {
                camera.stop()
                return
            }
            isCameraEnabled = true
            isCameraRequestedEnabled = true
            callSounds.play(.enable)
        } catch {
            isCameraRequestedEnabled = isCameraEnabled
            presentedError = error.localizedDescription
        }
    }

    func switchCamera() async {
        guard isCameraEnabled else { return }
#if canImport(MWDATCore) && canImport(MWDATCamera)
        guard !isUsingMetaCamera else { return }
#endif
        let nextFront = !isUsingFrontCamera
        do {
            try await camera.switchCamera(to: nextFront ? .front : .back)
            isUsingFrontCamera = nextFront
            isLightEnabled = false
        } catch {
            presentedError = error.localizedDescription
        }
    }

    func setLight(enabled: Bool) async throws {
#if canImport(MWDATCore) && canImport(MWDATCamera)
        guard !isUsingMetaCamera else { throw LiveCameraError.cannotConfigure }
#endif
        if enabled, isUsingFrontCamera {
            try await camera.switchCamera(to: .back)
            isUsingFrontCamera = false
        }
        try await camera.setTorch(enabled: enabled)
        isLightEnabled = enabled
    }

    func toggleLight() async {
        do {
            try await setLight(enabled: !isLightEnabled)
        } catch {
            presentedError = error.localizedDescription
        }
    }

    func takePhoto(announceFailure: Bool = true) async -> CallPhoto.Result? {
        guard !isSavingPhoto, isCameraEnabled else {
            if announceFailure { presentedError = L("call.photo_failed") }
            return nil
        }
#if canImport(MWDATCore) && canImport(MWDATCamera)
        let jpeg = isUsingMetaCamera ? metaWearables.photoFrame() : camera.photoFrame()
#else
        let jpeg = camera.photoFrame()
#endif
        guard let jpeg else {
            if announceFailure { presentedError = L("call.photo_failed") }
            return nil
        }
        isSavingPhoto = true
        defer { isSavingPhoto = false }
        do {
            let result = try await CallPhoto.save(jpeg)
            callSounds.play(.photo)
            AccessibilityAnnouncer.announce(L("call.photo_saved"))
            return result
        } catch {
            if announceFailure { presentedError = error.localizedDescription }
            return nil
        }
    }

    private func handle(_ event: GeminiLiveTransport.Event) async {
        switch event {
        case let .apiKeyActivated(index):
            guard let activeKeys = activeConnectionAPIKeys, activeKeys.indices.contains(index) else {
                diagnostic("klucz aktywny: pominięto promocję po zmianie pierścienia")
                break
            }
            do {
                let promoted = try keyStore.promoteIfUnchanged(
                    expected: activeKeys,
                    acceptedKey: activeKeys[index]
                )
                if !promoted {
                    diagnostic("klucz aktywny: pominięto promocję po zmianie pierścienia")
                }
            } catch {
                diagnostic("klucz aktywny: nie udało się zapamiętać kolejności")
            }
        case .connected:
            diagnostic("połączono")
            geminiTechnicalState = "Połączono; klucz API zaakceptowany"
            microphoneTechnicalState = "Uruchamianie mikrofonu"
            do {
                try startAudioCapture()
            } catch {
                await finishWithError(error)
                return
            }
            if shouldStartCameraForSession {
                Task { [weak self] in await self?.startDefaultCamera() }
            }
        case .reconnecting:
            diagnostic("ponowne łączenie")
            localTranscriptSpeaker.interrupt()
            callState = .reconnecting
        case let .inputTranscript(text):
            diagnostic("transkrypcja wejścia znaki=\(text.count)")
            appendTranscript(gemini: false, text: text)
        case let .outputTranscript(text):
            diagnostic("transkrypcja wyjścia znaki=\(text.count)")
            appendTranscript(gemini: true, text: text)
            if localTtsActive { localTranscriptSpeaker.appendTranscript(text) }
        case let .audio(data):
            diagnosticAudioPacketCount += 1
            diagnostic("audio pakiet=\(diagnosticAudioPacketCount) bajty=\(data.count)")
            guard LocalTtsPlaybackPolicy.shouldPlayGeminiAudio(localTtsActive: localTtsActive) else { return }
            if !connectionCuePlayed {
                preConnectionResponseAudio.append(data)
                return
            }
            await playResponseAudio(data)
        case .interrupted:
            diagnostic("PRZERWANIE OD GEMINI")
            audio.interruptPlayback()
            localTranscriptSpeaker.interrupt()
            preConnectionResponseAudio.removeAll(keepingCapacity: true)
            activeTranscriptSpeaker = nil
        case .turnComplete:
            diagnostic("koniec tury")
            if localTtsActive { localTranscriptSpeaker.finishTurn() }
            activeTranscriptSpeaker = nil
        case let .mediaDropped(kind, count):
            diagnostic("odrzucono media typ=\(kind) liczba=\(count)")
        case let .mediaSent(kind, count):
            diagnostic("WebSocket send lokalnie zakończony typ=\(kind) liczba=\(count)")
            if kind == "audio" {
                microphoneTechnicalState = "Działa; WebSocket lokalnie przyjął porcję audio"
                if callState == .connecting || callState == .reconnecting {
                    callState = .connected
                }
                if !connectionCuePlayed {
                    connectionCuePlayed = true
                    do { try audio.enqueueBundledSound(named: "connect") }
                    catch { diagnostic("dźwięk połączenia: błąd odtworzenia") }
                    let pending = preConnectionResponseAudio
                    preConnectionResponseAudio.removeAll(keepingCapacity: true)
                    for chunk in pending { await playResponseAudio(chunk) }
                }
            }
        case let .mediaMetrics(message):
            diagnostic(message)
        case let .serverInputModalities(modalities):
            let summary = modalities.isEmpty ? "brak rozpoznanych modalności" : modalities.joined(separator: ",")
            diagnostic("Gemini usageMetadata: modalności wejściowe=" + summary)
        case let .toolRequested(call):
            if call.name == "end_call" {
                let canEndByVoice = isMicrophoneEnabled
                    && connectionCuePlayed
                    && (callState == .connected || callState == .reconnecting)
                if canEndByVoice {
                    try? await transport.sendToolResponse(
                        id: call.id,
                        name: call.name,
                        response: ["ended": true]
                    )
                    await endConversation()
                } else {
                    try? await transport.sendToolResponse(
                        id: call.id,
                        name: call.name,
                        response: ["error": "Live voice input is paused or unavailable"]
                    )
                }
                return
            }
            if call.name == "take_photo" {
                guard isMicrophoneEnabled, connectionCuePlayed,
                      (callState == .connected || callState == .reconnecting) else {
                    try? await transport.sendToolResponse(
                        id: call.id,
                        name: call.name,
                        response: ["error": "Live voice input is paused or unavailable"]
                    )
                    return
                }
                if let result = await takePhoto(announceFailure: false) {
                    try? await transport.sendToolResponse(
                        id: call.id,
                        name: call.name,
                        response: [
                            "saved": true,
                            "fileName": result.fileName,
                            "location": result.location
                        ]
                    )
                } else {
                    try? await transport.sendToolResponse(
                        id: call.id,
                        name: call.name,
                        response: ["error": "A fresh frame from the active camera is unavailable"]
                    )
                }
                return
            }
            do {
                guard call.name == "set_device_light" else {
                    throw LiveCameraError.cannotConfigure
                }
                guard let enabled = call.enabled else { throw LiveCameraError.cannotConfigure }
                try await setLight(enabled: enabled)
                try await transport.sendToolResponse(
                    id: call.id,
                    name: call.name,
                    response: ["success": true, "enabled": enabled]
                )
            } catch {
                try? await transport.sendToolResponse(
                    id: call.id,
                    name: call.name,
                    response: ["success": false, "error": error.localizedDescription]
                )
            }
        case .ended:
            diagnostic("sesja zakończona")
            activeConnectionAPIKeys = nil
            audio.stop()
            localTranscriptSpeaker.stop()
            localTtsActive = false
            localSpeechPlaybackActive = false
            remoteResponsePlaybackActive = false
            camera.stop()
#if canImport(MWDATCore) && canImport(MWDATCamera)
            await metaWearables.stopCamera()
            isUsingMetaCamera = false
            activeMetaCameraQuality = nil
#endif
            #if os(macOS)
            await screenCapture.stop()
            #endif
            callState = .ended
            homeNotice = L("call.connection_lost_notice")
            shakeRestoreState = nil
            isCameraEnabled = false
            isCameraRequestedEnabled = false
            isLightEnabled = false
            isScreenSharing = false
        }
    }

    @discardableResult
    func clearDiagnosticLogs() -> Bool {
        guard canClearDiagnosticLogs else { return false }
        do {
            try DiagnosticLogStore.shared.clearAll()
            diagnosticAudioPacketCount = 0
            diagnosticPCMBufferCount = 0
#if canImport(MWDATCore) && canImport(MWDATCamera)
            diagnosticMetaFrameCount = 0
#endif
            return true
        } catch {
            presentedError = error.localizedDescription
            return false
        }
    }

    var canClearDiagnosticLogs: Bool {
        guard !isDeviceDiagnosticRunning else { return false }
        switch callState {
        case .connecting, .connected, .reconnecting:
            return false
        default:
            break
        }
        guard previewingVoiceID == nil else { return false }
#if canImport(MWDATCore) && canImport(MWDATCamera)
        return !metaWearables.isConnectionDiagnosticRunning
#else
        return true
#endif
    }

    func diagnosticLogText() -> String {
        let entries = (try? String(contentsOf: diagnosticURL, encoding: .utf8)) ?? "Brak dziennika przebiegu rozmowy."
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
#if canImport(MWDATCore) && canImport(MWDATCamera)
        let metaPermissionStatus: String
        if metaWearables.cameraPermissionCheckFailed {
            metaPermissionStatus = "query_failed"
        } else if !metaWearables.hasCheckedCameraPermission {
            metaPermissionStatus = "not_checked"
        } else {
            metaPermissionStatus = metaWearables.hasCameraPermission ? "granted" : "denied"
        }
        let metaFrames = "; Meta DAT klatki=\(diagnosticMetaFrameCount); zgoda kamery=\(metaPermissionStatus); ostatni test DAT: etap=\(metaWearables.lastConnectionDiagnosticStageCode); błąd=\(metaWearables.lastConnectionDiagnosticErrorCode ?? "brak")"
#else
        let metaFrames = "; Meta DAT stage code=not_applicable"
#endif
        let header = "Vena AI — iOS; wersja=\(version); PCM bufory=\(diagnosticPCMBufferCount), pakiety odpowiedzi audio Gemini=\(diagnosticAudioPacketCount)\(metaFrames)\n"
        let deviceTests = [
            "phone_camera=\(phoneCameraDiagnostic.state.rawValue) at=\(diagnosticTimestamp(phoneCameraDiagnostic.startedAt))",
            "microphone=\(microphoneDiagnostic.state.rawValue) at=\(diagnosticTimestamp(microphoneDiagnostic.startedAt))",
            "gemini_setup=\(geminiConnectionDiagnostic.state.rawValue) at=\(diagnosticTimestamp(geminiConnectionDiagnostic.startedAt))"
        ].joined(separator: "; ")
        return header + "Testy urządzeń: " + deviceTests + "\n" + entries + "\nDziennik próbki głosu:\n" + VoicePreviewDiagnostics.reportText()
    }

    private func diagnosticTimestamp(_ date: Date?) -> String {
        guard let date else { return "not_run" }
        return ISO8601DateFormatter().string(from: date)
    }

    private func diagnostic(_ message: String) {
        let timestamp = String(format: "%.3f", Date().timeIntervalSince1970)
        let line = Data("PROACTIVIEW_DIAG \(timestamp) \(message)\n".utf8)
        FileHandle.standardOutput.write(line)
        let url = diagnosticURL
        if FileManager.default.fileExists(atPath: url.path),
           let file = try? FileHandle(forWritingTo: url) {
            try? file.seekToEnd()
            try? file.write(contentsOf: line)
            try? file.close()
        } else {
            do {
                try line.write(to: url, options: .atomic)
            } catch {
                FileHandle.standardOutput.write(Data("PROACTIVIEW_DIAG_FILE_WRITE_FAILED\n".utf8))
            }
        }
    }

    private func resetDiagnostics() {
        try? FileManager.default.removeItem(at: diagnosticURL)
    }

    private var diagnosticURL: URL {
        DiagnosticLogStore.shared.audioLogURL
    }

    private func appendTranscript(gemini: Bool, text: String) {
        guard TranscriptCapturePolicy.shouldCapture(enabled: settings.conversationTranscriptionEnabled, text: text) else { return }
        if activeTranscriptSpeaker == gemini, !liveTranscript.isEmpty {
            liveTranscript[liveTranscript.count - 1].text += text
        } else {
            liveTranscript.append(TranscriptEntry(gemini: gemini, text: text))
            activeTranscriptSpeaker = gemini
        }
    }

    private func finishWithError(_ error: Error) async {
        let shouldPlayDisconnect = connectionCuePlayed
        activeConnectionAPIKeys = nil
        callSounds.cancelPendingConnectionCue()
        eventTask?.cancel()
        eventTask = nil
        audio.stop()
        localTranscriptSpeaker.stop()
        localTtsActive = false
        localSpeechPlaybackActive = false
        remoteResponsePlaybackActive = false
        camera.stop()
#if canImport(MWDATCore) && canImport(MWDATCamera)
        await metaWearables.stopCamera()
        isUsingMetaCamera = false
        activeMetaCameraQuality = nil
#endif
        #if os(macOS)
        await screenCapture.stop()
        #endif
        preConnectionResponseAudio.removeAll(keepingCapacity: true)
        await transport.close()
        callState = .failed(error.localizedDescription)
        isCameraEnabled = false
        isCameraRequestedEnabled = false
        isLightEnabled = false
        isScreenSharing = false
        geminiTechnicalState = "Błąd połączenia"
        microphoneTechnicalState = "Błąd: \(error.localizedDescription)"
        homeNotice = String(
            format: L("call.connection_error_notice"),
            error.localizedDescription
        )
        AccessibilityAnnouncer.announce(String(format: L("call.state_failed"), error.localizedDescription))
        if shouldPlayDisconnect { callSounds.play(.disconnect) }
    }

    private func saveLiveConversationIfNeeded() async {
        guard settings.conversationTranscriptionEnabled, !liveTranscript.isEmpty else { return }
        if let continuedConversationID,
           let index = conversations.firstIndex(where: { $0.id == continuedConversationID }) {
            conversations[index].transcript = liveTranscript
            conversations[index].updatedAt = Int64(Date().timeIntervalSince1970 * 1_000)
            let continued = conversations.remove(at: index)
            conversations.insert(continued, at: 0)
            do { try await store.save(conversations) }
            catch { presentedError = error.localizedDescription }
            liveTranscript = []
            self.continuedConversationID = nil
            return
        }
        let candidateName = liveTranscript.first.map {
            String($0.text.prefix(60)).trimmingCharacters(in: .whitespacesAndNewlines)
        } ?? ""
        let conversation = Conversation(
            name: candidateName.isEmpty ? L("call.default_name") : candidateName,
            transcript: liveTranscript
        )
        conversations.insert(conversation, at: 0)
        do { try await store.save(conversations) }
        catch { presentedError = error.localizedDescription }
        liveTranscript = []
        continuedConversationID = nil
    }

    private func startAudioCapture() throws {
        microphoneTechnicalState = "Uruchamianie mikrofonu"
        localSpeechPlaybackActive = false
        remoteResponsePlaybackActive = false
        audio.setPlaybackActivityHandler { [weak self] playbackActive in
            Task { @MainActor in
                guard let self else { return }
                self.remoteResponsePlaybackActive = playbackActive
                guard self.settings.echoProtection else { return }
                self.audio.setCaptureEnabled(
                    self.isMicrophoneEnabled && !playbackActive && !self.localSpeechPlaybackActive
                )
            }
        }
        localTranscriptSpeaker.onPlaybackActivity = { [weak self] speaking in
            Task { @MainActor in
                guard let self else { return }
                self.localSpeechPlaybackActive = speaking
                guard self.settings.echoProtection else { return }
                self.audio.setCaptureEnabled(
                    self.isMicrophoneEnabled && !speaking && !self.remoteResponsePlaybackActive
                )
            }
        }
        try audio.start { [weak self, transport] pcm in
            Task { @MainActor in
                guard let self else { return }
                self.diagnosticPCMBufferCount += 1
                if self.diagnosticPCMBufferCount == 1 || self.diagnosticPCMBufferCount.isMultiple(of: 25) {
                    self.diagnostic("PCM przekazany do Gemini nr=\(self.diagnosticPCMBufferCount) bajty=\(pcm.count)")
                }
                await transport.sendAudio(pcm)
            }
        } diagnosticHandler: { [weak self] message in
            Task { @MainActor in
                self?.diagnostic(message)
                self?.microphoneTechnicalState = message
            }
        }
    }

    private func playResponseAudio(_ data: Data) async {
        do { try audio.enqueuePlayback(data) }
        catch { await finishWithError(error) }
    }

    private func configureLocalTtsMode() {
        localTranscriptSpeaker.stop()
        guard settings.localTtsEnabled else {
            localTtsActive = false
            return
        }
        let voiceAvailable = localTranscriptSpeaker.configure(
            languageCode: settings.languageCode,
            preferredVoiceIdentifier: settings.localTtsVoiceIdentifier,
            speechRatePercent: settings.localTtsSpeedPercent,
            volumePercent: settings.localTtsVolumePercent
        )
        localTtsActive = LocalTtsPlaybackPolicy.shouldUseLocalTts(
            preferenceEnabled: settings.localTtsEnabled,
            voiceAvailable: voiceAvailable
        )
    }

#if canImport(MWDATCore) && canImport(MWDATCamera)
    private func handleMetaCameraFailure(_: String) async {
        guard isUsingMetaCamera else { return }
        metaCameraUnavailableForCurrentConnection = true
        diagnostic("kamera Meta DAT: błąd strumienia")
        let metaSessionStopped = await metaWearables.stopCamera()
        isUsingMetaCamera = false
        activeMetaCameraQuality = nil
        isCameraEnabled = false
        if !metaSessionStopped {
            presentedError = metaWearables.lastError ?? L("meta.session_stop_timeout")
        }
        guard isCameraRequestedEnabled,
              callState == .connecting || callState == .connected || callState == .reconnecting else { return }
        await applyCameraState(enabled: true)
    }

    private func startMetaCameraIfPreferred() async -> Bool {
        guard !isComposingMessage,
              settings.automaticCameraSource,
              metaWearables.isDeviceConnected else { return false }
        let permissionGranted = await metaWearables.checkCameraPermission()
        guard !isComposingMessage else { return true }
        let source = CameraSourcePolicy.preferredSource(
            automaticSelectionEnabled: settings.automaticCameraSource,
            connectionStateKnown: true,
            glassesConnected: metaWearables.isDeviceConnected && permissionGranted,
            metaCameraUnavailableForCurrentConnection: metaCameraUnavailableForCurrentConnection
        )
        guard source == .meta else { return false }
        if isUsingMetaCamera,
           CameraSourcePolicy.canReuseActiveMetaCamera(
               activeQuality: activeMetaCameraQuality,
               requestedQuality: settings.metaCameraFrameQuality
           ) {
            isCameraEnabled = true
            isCameraRequestedEnabled = true
            return true
        }
        if isUsingMetaCamera {
            let stopped = await metaWearables.stopCamera()
            isUsingMetaCamera = false
            activeMetaCameraQuality = nil
            if !stopped {
                presentedError = metaWearables.lastError ?? L("meta.session_stop_timeout")
                return false
            }
        }
        do {
            camera.stop()
            try await metaWearables.startCamera(quality: settings.metaCameraFrameQuality) { [weak self, transport] jpeg in
                Task { @MainActor in
                    guard let self else { return }
                    self.diagnosticMetaFrameCount += 1
                    if self.diagnosticMetaFrameCount == 1 || self.diagnosticMetaFrameCount.isMultiple(of: 10) {
                        self.diagnostic("kamera Meta DAT: klatka przekazana nr=\(self.diagnosticMetaFrameCount) bajty=\(jpeg.count)")
                    }
                    await transport.sendVideo(jpeg)
                }
            }
            if isComposingMessage {
                let stopped = await metaWearables.stopCamera()
                isUsingMetaCamera = false
                activeMetaCameraQuality = nil
                if !stopped {
                    presentedError = metaWearables.lastError ?? L("meta.session_stop_timeout")
                }
                return true
            }
            isUsingMetaCamera = true
            activeMetaCameraQuality = settings.metaCameraFrameQuality
            isCameraEnabled = true
            isCameraRequestedEnabled = true
            isUsingFrontCamera = false
            isLightEnabled = false
            diagnostic("kamera: źródło Meta DAT")
            return true
        } catch {
            let metaSessionStopped = await metaWearables.stopCamera()
            isUsingMetaCamera = false
            activeMetaCameraQuality = nil
            diagnostic("kamera Meta DAT: błąd uruchomienia")
            presentedError = metaSessionStopped
                ? error.localizedDescription
                : (metaWearables.lastError ?? L("meta.session_stop_timeout"))
            return false
        }
    }
#endif

    private func startDefaultCamera() async {
        guard !isComposingMessage, !isCameraEnabled, !cameraStartInProgress else { return }
        cameraStartInProgress = true
        defer { cameraStartInProgress = false }
#if canImport(MWDATCore) && canImport(MWDATCamera)
        if await startMetaCameraIfPreferred() { return }
#endif
        let position: LiveCameraController.CameraPosition = camera.hasBackCamera ? .back : .front
        do {
            try await camera.start(position: position, quality: settings.phoneCameraFrameQuality) { [transport] jpeg in
                Task { await transport.sendVideo(jpeg) }
            }
            guard !isComposingMessage else {
                camera.stop()
                return
            }
            isUsingFrontCamera = position == .front
            isCameraEnabled = true
            isCameraRequestedEnabled = true
            diagnostic("kamera: uruchomiona automatycznie po połączeniu")
        } catch {
            shouldStartCameraForSession = false
            diagnostic("kamera: błąd automatycznego startu")
            presentedError = error.localizedDescription
        }
    }

    private static var screenSharingIsAvailable: Bool {
        #if os(macOS)
        true
        #else
        false
        #endif
    }
}
