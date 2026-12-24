import Foundation
import SwiftUI
import UniformTypeIdentifiers
import AVFoundation
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showsVoiceInvocationCall = false
    @AppStorage("VenaAIMetaLastSeenWhatsNewBuild") private var lastSeenMetaWhatsNewBuild = ""
    @State private var homeNavigationPath: [HomeRoute] = []
#if os(iOS)
    @State private var selectedMetaTab = MetaTab.venaAI
#endif

    var body: some View {
        Group {
#if os(iOS)
            if isMetaVariant {
                metaTabs
            } else {
                standardNavigation
            }
#else
            standardNavigation
#endif
        }
        .onAppear(perform: checkForMetaWhatsNew)
        .onChange(of: model.voiceInvocationRequestID) { _, _ in
#if os(iOS)
            if isMetaVariant { selectedMetaTab = .venaAI }
#endif
            homeNavigationPath.removeAll()
            showsVoiceInvocationCall = true
        }
        .onChange(of: model.settings.conversationTranscriptionEnabled) { _, enabled in
            guard !enabled,
                  homeNavigationPath.contains(where: { $0 == .history || $0 == .favorites }) else { return }
            homeNavigationPath.removeAll()
        }
        .alert(L("common.error"), isPresented: Binding(
            get: { model.presentedError != nil },
            set: { if !$0 { model.presentedError = nil } }
        )) {
#if os(iOS) && canImport(MWDATCore) && canImport(MWDATCamera)
            if model.metaWearables.isGlassesAppUpdateRequired {
                Button(L("settings.meta_app_update_open")) {
                    model.presentedError = nil
                    Task { await model.openMetaGlassesAppUpdate() }
                }
            }
#endif
            Button("OK", role: .cancel) {}
        } message: {
#if os(iOS) && canImport(MWDATCore) && canImport(MWDATCamera)
            Text(model.metaWearables.isGlassesAppUpdateRequired
                 ? L("settings.meta_app_update_required")
                 : model.presentedError ?? "")
#else
            Text(model.presentedError ?? "")
#endif
        }
    }

    private var currentWhatsNewBuildIdentifier: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "unknown"
        let build = info["CFBundleVersion"] as? String ?? "unknown"
        return "\(version)+\(build)"
    }

    private func checkForMetaWhatsNew() {
        guard isMetaVariant else { return }
        let currentBuild = currentWhatsNewBuildIdentifier
        guard currentBuild != "unknown+unknown" else { return }
        if lastSeenMetaWhatsNewBuild.isEmpty {
            lastSeenMetaWhatsNewBuild = currentBuild
            return
        }
        guard lastSeenMetaWhatsNewBuild != currentBuild else { return }
#if os(iOS)
        selectedMetaTab = .venaAI
#endif
        homeNavigationPath = [.whatsNew]
    }

#if os(iOS)
    private var whatsNewDestination: some View {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        return WhatsNewView(version: version) {
            lastSeenMetaWhatsNewBuild = currentWhatsNewBuildIdentifier
        }
    }
#else
    private var whatsNewDestination: some View { EmptyView() }
#endif

    private var standardNavigation: some View {
        NavigationStack(path: $homeNavigationPath) { homeList }
    }

    private var homeList: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(isMetaVariant ? "Vena AI" : L("app.name"))
                        .font(.largeTitle.bold())
                        .accessibilityIdentifier("home.title")
                        .accessibilityAddTraits(.isHeader)
                    Text(isMetaVariant ? L("home.meta.subtitle") : L("home.subtitle"))
                        .font(.title2.bold())
                        .accessibilityIdentifier("home.subtitle")
                    Text(isMetaVariant ? L("home.meta.description") : L("home.description"))
                        .font(.body)
                        .foregroundStyle(.primary)
                        .accessibilityIdentifier("home.description")
                }
                .padding(.vertical, 8)

                if let notice = model.homeNotice, !notice.isEmpty {
                    Text(notice)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(notice)
                }

                NavigationLink {
                    CallView(startsAutomatically: true)
                } label: {
                    HomeNavigationLabel(title: L("home.start"), systemImage: "waveform")
                }
                .accessibilityIdentifier("home.start")
                .accessibilityHint("Otwiera ekran rozmowy i prosi o wymagane uprawnienia dopiero po rozpoczęciu połączenia.")

                if model.settings.conversationTranscriptionEnabled {
                    NavigationLink(value: HomeRoute.history) {
                        HomeNavigationLabel(title: L("home.history"), systemImage: "clock")
                    }
                    .accessibilityIdentifier("home.history")

                    NavigationLink(value: HomeRoute.favorites) {
                        HomeNavigationLabel(title: L("home.favorites"), systemImage: "star")
                    }
                    .accessibilityIdentifier("home.favorites")
                }

#if os(iOS)
                if !isMetaVariant {
                    NavigationLink {
                        SettingsView()
                    } label: {
                        HomeNavigationLabel(title: L("home.settings"), systemImage: "gear")
                    }
                    .accessibilityIdentifier("home.settings")
                }
#else
                NavigationLink {
                    SettingsView()
                } label: {
                    HomeNavigationLabel(title: L("home.settings"), systemImage: "gear")
                }
                .accessibilityIdentifier("home.settings")
#endif
            }
        }
        .navigationTitle("")
        .navigationDestination(isPresented: $showsVoiceInvocationCall) {
            CallView(startsAutomatically: true)
        }
        .navigationDestination(for: HomeRoute.self) { destination in
            switch destination {
            case .history:
                HistoryView(favoritesOnly: false)
            case .favorites:
                HistoryView(favoritesOnly: true)
            case .whatsNew:
                whatsNewDestination
            }
        }
    }

#if os(iOS)
    private var metaTabs: some View {
        TabView(selection: $selectedMetaTab) {
            NavigationStack(path: $homeNavigationPath) { homeList }
                .tabItem { Label("Vena AI", systemImage: "eye").accessibilityIdentifier("tab.vena-ai") }
                .tag(MetaTab.venaAI)
                .accessibilityIdentifier("tab.vena-ai")

            NavigationStack { SettingsView() }
                .tabItem { Label(L("home.settings"), systemImage: "gear").accessibilityIdentifier("tab.settings") }
                .tag(MetaTab.settings)
                .accessibilityIdentifier("tab.settings")
        }
    }

    private var isMetaVariant: Bool {
        Bundle.main.infoDictionary?["VenaMetaVariant"] as? Bool == true
    }

    private enum MetaTab: Hashable {
        case venaAI
        case settings
    }
#else
    private var isMetaVariant: Bool { false }
#endif

    private enum HomeRoute: Hashable {
        case history
        case favorites
        case whatsNew
    }
}

private struct HomeNavigationLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        Text(title)
            .font(.body)
            .lineLimit(nil)
            .multilineTextAlignment(.leading)
            .accessibilityLabel(Text(title))
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.vertical, 4)
    }
}

#if os(iOS)
private struct WhatsNewView: View {
    let version: String
    let onDisplayed: () -> Void

    var body: some View {
        List {
            Section {
                Text(L("whats_new.content"))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("whats-new.content")
            } header: {
                Text(String(format: L("whats_new.version"), version))
                    .accessibilityIdentifier("whats-new.version")
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .navigationTitle(L("home.whats_new"))
        .onAppear(perform: onDisplayed)
    }
}

private struct SettingsWhatsNewDestination: View {
    @AppStorage("VenaAIMetaLastSeenWhatsNewBuild") private var lastSeenBuild = ""

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }

    private var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
    }

    var body: some View {
        WhatsNewView(version: version) {
            guard !version.isEmpty, !build.isEmpty else { return }
            lastSeenBuild = "\(version)+\(build)"
        }
    }
}

private struct HelpView: View {
    var body: some View {
        List {
            Section(L("help.title_mobile")) {
                Text(L("help.shake"))
                Text(L("help.history_mobile"))
                Text(L("help.controls_mobile"))
            }
            Section(L("help.voice")) {
                Text(L("help.voice_examples"))
                Text(L("help.voice_light"))
            }
        }
        .navigationTitle(L("home.help"))
    }
}

private struct DiagnosticsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var apiKeyConfigured: Bool? = nil
    @State private var cameraPermissionStatusKey: String?
    @State private var microphonePermissionStatusKey: String?
    @State private var reportCopied = false
    @State private var logsCleared = false
    @State private var isAllDiagnosticTestsRunning = false
    @State private var allDiagnosticTestsStatusKey = "diagnostics.test.not_run"
#if canImport(MWDATCore) && canImport(MWDATCamera)
    @State private var metaDiagnosticResult: MetaConnectionDiagnosticPolicy.Result?
#endif

    var body: some View {
        List {
            Section(L("diagnostics.permissions")) {
                LabeledContent(L("call.camera"), value: cameraPermissionStatus)
                LabeledContent(L("call.microphone"), value: microphonePermissionStatus)
            }

            Section(L("diagnostics.device_tests")) {
                Button(L("diagnostics.run_all_tests")) {
                    runAllDiagnosticTests()
                }
                .disabled(!model.canRunDeviceDiagnostics || isAllDiagnosticTestsRunning)
                .accessibilityIdentifier("diagnostics.run-all-tests")
                Text(L(allDiagnosticTestsStatusKey))
                    .accessibilityIdentifier("diagnostics.run-all-tests.status")
                    .accessibilityAddTraits(.updatesFrequently)

                diagnosticTestRow(
                    titleKey: "call.camera",
                    status: model.phoneCameraDiagnostic,
                    identifier: "diagnostics.phone-camera.test"
                ) {
                    Task { await model.runPhoneCameraDiagnostic() }
                }
                diagnosticTestRow(
                    titleKey: "call.microphone",
                    status: model.microphoneDiagnostic,
                    identifier: "diagnostics.microphone.test"
                ) {
                    Task { await model.runMicrophoneDiagnostic() }
                }
                Text(L("diagnostics.test_safety_note"))
                    .font(.footnote)
            }

            Section(L("diagnostics.gemini")) {
                LabeledContent(L("diagnostics.api_key"), value: apiKeyStatus)
                diagnosticTestRow(
                    titleKey: "diagnostics.gemini",
                    status: model.geminiConnectionDiagnostic,
                    identifier: "diagnostics.gemini.test"
                ) {
                    Task { await model.runGeminiConnectionDiagnostic() }
                }
                Text(L("diagnostics.gemini_test_note"))
                    .font(.footnote)
                NavigationLink(L("diagnostics.open_call")) {
                    CallView(startsAutomatically: false)
                }
            }

#if canImport(MWDATCore) && canImport(MWDATCamera)
            metaDiagnostics
#else
            Section(L("diagnostics.meta")) {
                Text(L("diagnostics.meta_unavailable"))
            }
#endif

            Section {
                Button(L("diagnostics.copy_report")) {
                    copyDiagnosticReport()
                }
                .accessibilityIdentifier("diagnostics.copy-report")
                Button(L("diagnostics.clear_logs")) {
                    reportCopied = false
                    logsCleared = model.clearDiagnosticLogs()
                }
                .disabled(!model.canClearDiagnosticLogs)
                .accessibilityIdentifier("diagnostics.clear-logs")
                if reportCopied {
                    Text(L("diagnostics.report_copied"))
                        .accessibilityAddTraits(.updatesFrequently)
                }
                if logsCleared {
                    Text(L("diagnostics.logs_cleared"))
                        .accessibilityIdentifier("diagnostics.logs-cleared")
                        .accessibilityAddTraits(.updatesFrequently)
                }
            }
        }
        .navigationTitle(L("diagnostics.title"))
        .onAppear {
            model.invalidateDeviceDiagnosticResults()
            if !isAllDiagnosticTestsRunning {
                allDiagnosticTestsStatusKey = "diagnostics.test.not_run"
            }
            refreshSystemPermissionStatuses()
#if canImport(MWDATCore) && canImport(MWDATCamera)
            refreshMetaCameraPermissionStatus()
#endif
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                model.invalidateDeviceDiagnosticResults()
                if !isAllDiagnosticTestsRunning {
                    allDiagnosticTestsStatusKey = "diagnostics.test.not_run"
                }
                refreshSystemPermissionStatuses()
            }
#if canImport(MWDATCore) && canImport(MWDATCamera)
            if phase == .active { refreshMetaCameraPermissionStatus() }
#endif
        }
#if canImport(MWDATCore) && canImport(MWDATCamera)
        .onChange(of: model.metaWearables.registrationState) { _, state in
            if state == .registered {
                refreshMetaCameraPermissionStatus()
            } else {
                invalidateMetaDiagnosticResult()
            }
        }
        .onChange(of: model.metaWearables.hasCameraPermission) { _, _ in
            invalidateMetaDiagnosticResult()
        }
#endif
    }

    private func runAllDiagnosticTests() {
        guard !isAllDiagnosticTestsRunning, model.canRunDeviceDiagnostics else { return }
        isAllDiagnosticTestsRunning = true
        allDiagnosticTestsStatusKey = "diagnostics.test.running"
#if canImport(MWDATCore) && canImport(MWDATCamera)
        metaDiagnosticResult = nil
#endif
        Task {
            await model.runAllDeviceDiagnostics()
            var allSucceeded = model.phoneCameraDiagnostic.state == .success
                && model.microphoneDiagnostic.state == .success
                && model.geminiConnectionDiagnostic.state == .success
#if canImport(MWDATCore) && canImport(MWDATCamera)
            metaDiagnosticResult = await runMetaDiagnosticForRunAll()
            allSucceeded = allSucceeded && metaDiagnosticResult == .cameraStreamOK
#endif
            allDiagnosticTestsStatusKey = allSucceeded ? "diagnostics.test.success" : "diagnostics.test.failure"
            isAllDiagnosticTestsRunning = false
        }
    }

#if canImport(MWDATCore) && canImport(MWDATCamera)
    private func runMetaDiagnosticForRunAll() async -> MetaConnectionDiagnosticPolicy.Result {
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ui-test-deterministic-diagnostics") {
            return .unavailable
        }
#endif
        return await model.metaWearables.runConnectionDiagnostic(
            quality: model.settings.metaCameraFrameQuality
        )
    }
#endif

    private func refreshSystemPermissionStatuses() {
        apiKeyConfigured = model.hasAPIKey()
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: cameraPermissionStatusKey = "diagnostics.permission_granted"
        case .denied, .restricted: cameraPermissionStatusKey = "diagnostics.permission_denied"
        case .notDetermined: cameraPermissionStatusKey = "diagnostics.permission_not_requested"
        @unknown default: cameraPermissionStatusKey = "diagnostics.not_checked"
        }
#if os(iOS)
        switch AVAudioSession.sharedInstance().recordPermission {
        case .granted: microphonePermissionStatusKey = "diagnostics.permission_granted"
        case .denied: microphonePermissionStatusKey = "diagnostics.permission_denied"
        case .undetermined: microphonePermissionStatusKey = "diagnostics.permission_not_requested"
        @unknown default: microphonePermissionStatusKey = "diagnostics.not_checked"
        }
#else
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: microphonePermissionStatusKey = "diagnostics.permission_granted"
        case .denied, .restricted: microphonePermissionStatusKey = "diagnostics.permission_denied"
        case .notDetermined: microphonePermissionStatusKey = "diagnostics.permission_not_requested"
        @unknown default: microphonePermissionStatusKey = "diagnostics.not_checked"
        }
#endif
    }

#if canImport(MWDATCore) && canImport(MWDATCamera)
    private func refreshMetaCameraPermissionStatus() {
        guard !isAllDiagnosticTestsRunning,
              !model.metaWearables.isConnectionDiagnosticRunning else { return }
        invalidateMetaDiagnosticResult()
        Task { await model.metaWearables.checkCameraPermission() }
    }

    private func invalidateMetaDiagnosticResult() {
        guard !isAllDiagnosticTestsRunning,
              !model.metaWearables.isConnectionDiagnosticRunning else { return }
        metaDiagnosticResult = nil
        model.metaWearables.invalidateConnectionDiagnosticResultForPermissionRefresh()
    }
#endif

    private var apiKeyStatus: String {
        guard let apiKeyConfigured else { return L("diagnostics.not_checked") }
        return L(apiKeyConfigured ? "diagnostics.key_configured" : "diagnostics.key_missing")
    }

    private var cameraPermissionStatus: String {
        L(cameraPermissionStatusKey ?? "diagnostics.not_checked")
    }

    private var microphonePermissionStatus: String {
        L(microphonePermissionStatusKey ?? "diagnostics.not_checked")
    }

    private func diagnosticTestRow(
        titleKey: String,
        status: DiagnosticTestStatus,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L(titleKey))
                Spacer()
                Text(L(status.state.localizationKey))
                    .accessibilityIdentifier("\(identifier).status")
                    .accessibilityAddTraits(.updatesFrequently)
            }
            Button(String(format: L("diagnostics.test_button"), L(titleKey)), action: action)
                .disabled(!model.canRunDeviceDiagnostics || isAllDiagnosticTestsRunning)
                .accessibilityIdentifier(identifier)
        }
    }

#if canImport(MWDATCore) && canImport(MWDATCamera)
    private var metaDiagnostics: some View {
        let controller = model.metaWearables
        return Section(L("diagnostics.meta")) {
            LabeledContent(L("settings.meta_registration"), value: metaRegistrationStatus(controller))
            LabeledContent(L("settings.meta_connection"), value: metaConnectionStatus(controller))
            LabeledContent(L("settings.meta_detected"), value: metaAvailabilityStatus(controller))
            LabeledContent(L("settings.meta_camera_permission"), value: metaCameraPermissionStatus(controller))
            Button(L("settings.meta_connection_test")) {
                metaDiagnosticResult = nil
                Task {
                    metaDiagnosticResult = await controller.runConnectionDiagnostic(
                        quality: model.settings.metaCameraFrameQuality
                    )
                }
            }
            .disabled(controller.isConnectionDiagnosticRunning || isConversationActive || isAllDiagnosticTestsRunning)
            .accessibilityIdentifier("diagnostics.meta.connection-test")
            if controller.isConnectionDiagnosticRunning {
                Text(L("settings.meta_connection_test_running"))
                    .accessibilityAddTraits(.updatesFrequently)
            }
            if let metaDiagnosticResult {
                Text(L(metaDiagnosticMessageKey(metaDiagnosticResult)))
                    .accessibilityIdentifier("diagnostics.meta.connection-test.status")
                Text(String(format: L("settings.meta_connection_test_detail"),
                            controller.lastConnectionDiagnosticStageCode,
                            controller.lastConnectionDiagnosticErrorCode ?? L("diagnostics.not_checked")))
                    .font(.footnote)
                    .accessibilityIdentifier("diagnostics.meta.connection-test.detail")
            } else {
                Text(L("diagnostics.meta_test_not_run"))
                    .font(.footnote)
            }
        }
    }

    private func metaRegistrationStatus(_ controller: MetaWearablesController) -> String {
        switch controller.registrationState {
        case .unavailable: L("meta.registration_unavailable")
        case .available: L("meta.registration_available")
        case .registering: L("meta.registration_registering")
        case .registered: L("meta.registration_registered")
        }
    }

    private func metaConnectionStatus(_ controller: MetaWearablesController) -> String {
        guard controller.hasCheckedConnectionStatus else { return L("diagnostics.not_checked") }
        return L(controller.isDeviceConnected ? "meta.connected" : "meta.not_connected")
    }

    private func metaAvailabilityStatus(_ controller: MetaWearablesController) -> String {
        switch controller.availabilityStatus {
        case .unknown: L("meta.detection_unknown")
        case .notDetected: L("common.no")
        case .detected: L("common.yes")
        }
    }

    private func metaCameraPermissionStatus(_ controller: MetaWearablesController) -> String {
        if controller.cameraPermissionCheckFailed { return L("diagnostics.permission_check_failed") }
        guard controller.hasCheckedCameraPermission else { return L("meta.permission_not_checked") }
        return L(controller.hasCameraPermission ? "meta.permission_granted" : "meta.permission_denied")
    }

    private func metaDiagnosticMessageKey(_ result: MetaConnectionDiagnosticPolicy.Result) -> String {
        switch result {
        case .unavailable: "settings.meta_connection_test_unavailable"
        case .connectionUnknown: "settings.meta_connection_test_unknown"
        case .appNotRegistered: "settings.meta_connection_test_unregistered"
        case .glassesNotConnected: "settings.meta_connection_test_disconnected"
        case .cameraPermissionRequired: "settings.meta_connection_test_permission"
        case .glassesAppUpdateRequired: "settings.meta_app_update_required"
        case .cameraStreamOK: "settings.meta_connection_test_success"
        case .cameraStreamFailed: "settings.meta_connection_test_failed"
        case .cameraStreamTimeout: "settings.meta_connection_test_timeout"
        case .cameraStopFailed: "settings.meta_connection_test_stop_failed"
        case .cameraBusy: "settings.meta_connection_test_busy"
        }
    }

    private var metaDiagnosticStatusForReport: String {
        metaDiagnosticResult.map { L(metaDiagnosticMessageKey($0)) } ?? L("diagnostics.meta_test_not_run")
    }

    private var metaRegistrationStatusForReport: String { metaRegistrationStatus(model.metaWearables) }
    private var metaConnectionStatusForReport: String { metaConnectionStatus(model.metaWearables) }
    private var metaAvailabilityStatusForReport: String { metaAvailabilityStatus(model.metaWearables) }
    private var metaCameraPermissionStatusForReport: String { metaCameraPermissionStatus(model.metaWearables) }
#else
    private var metaDiagnosticStatusForReport: String { L("diagnostics.meta_unavailable") }
    private var metaRegistrationStatusForReport: String { L("diagnostics.not_applicable") }
    private var metaConnectionStatusForReport: String { L("diagnostics.not_applicable") }
    private var metaAvailabilityStatusForReport: String { L("diagnostics.not_applicable") }
    private var metaCameraPermissionStatusForReport: String { L("diagnostics.not_applicable") }
#endif

    private var isConversationActive: Bool {
        switch model.callState {
        case .connecting, .connected, .reconnecting: true
        default: false
        }
    }

    private func copyDiagnosticReport() {
        logsCleared = false
        UIPasteboard.general.string = model.diagnosticLogText()
        reportCopied = true
    }
}
#endif

private struct CallView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let startsAutomatically: Bool
    let conversationToContinue: Conversation?
    @State private var didAttemptAutomaticStart = false
#if os(iOS)
    @State private var shakeDetector = ShakeDetector()
    @State private var showsMessageComposer = false
    @State private var messageDraft = ""
    @State private var isSendingMessage = false
    @FocusState private var messageFieldFocused: Bool
#elseif os(macOS)
    @State private var shortcutMonitor = MacCallShortcutMonitor()
#endif

    init(startsAutomatically: Bool, continuing conversation: Conversation? = nil) {
        self.startsAutomatically = startsAutomatically
        self.conversationToContinue = conversation
    }

    var body: some View {
        VStack(spacing: 16) {
            Image("VenaLogo")
                .resizable()
                .scaledToFit()
                .frame(maxWidth: 180, maxHeight: 76)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)

            Text(model.callState.accessibilityDescription)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            if model.callState == .idle || model.callState == .ended || isFailure {
                Button(L("call.start")) {
                    Task { await model.startConversation() }
                }
                .buttonStyle(.borderedProminent)
                .frame(minHeight: 44)
                .accessibilityHint(L("call.start_hint"))
            } else {
                Button(L("call.end"), role: .destructive) {
                    Task { await model.endConversation() }
                }
                .frame(minHeight: 44)
                .keyboardShortcut(.cancelAction)
            }

            if isActive {
                controls
            }

            if model.isTranscriptVisible {
                if model.liveTranscript.isEmpty {
                    ContentUnavailableView(L("call.transcript_empty"), systemImage: "captions.bubble")
                } else {
                    List(model.liveTranscript) { entry in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.gemini ? L("speaker.gemini") : L("speaker.user"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(entry.text)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(entry.gemini ? L("speaker.gemini") : L("speaker.user"))
                        .accessibilityValue(entry.text)
                    }
                }
            }
        }
        .padding()
        .navigationTitle(L("call.title"))
#if os(iOS)
        .sheet(isPresented: $showsMessageComposer, onDismiss: {
            messageFieldFocused = false
            Task { _ = await model.setComposingMessage(false) }
        }) {
            messageComposerSheet
        }
#endif
        .task {
            guard startsAutomatically, !didAttemptAutomaticStart else { return }
            didAttemptAutomaticStart = true
            await model.startConversation(continuing: conversationToContinue)
        }
        .onChange(of: model.callState) { _, state in
            switch state {
            case .ended, .failed:
                dismiss()
            default:
                break
            }
        }
#if os(iOS)
        .onAppear { configureShakeDetector() }
        .onDisappear { shakeDetector.stop() }
        .onChange(of: model.settings.shakeEnabled) { _, _ in configureShakeDetector() }
        .onChange(of: model.settings.shakeSensitivity) { _, _ in configureShakeDetector() }
#elseif os(macOS)
        .onAppear { configureMacShortcuts() }
        .onDisappear { shortcutMonitor.stop() }
        .onChange(of: model.settings) { _, _ in configureMacShortcuts() }
#endif
    }

#if os(iOS)
    private var messageComposerSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                TextField(L("call.message_hint"), text: $messageDraft)
                    .textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.sentences)
                    .focused($messageFieldFocused)
                    .accessibilityLabel(L("call.message_hint"))
                    .accessibilityIdentifier("call.message.field")
                    .disabled(isSendingMessage)
                    .submitLabel(.send)
                    .onSubmit(sendMessage)

                Button(L("call.message_send")) {
                    sendMessage()
                }
                .buttonStyle(.borderedProminent)
                .frame(minHeight: 44)
                .disabled(
                    isSendingMessage
                        || messageDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || model.callState != .connected
                )
                .accessibilityIdentifier("call.message.send")

                Spacer(minLength: 0)
            }
            .padding()
            .navigationTitle(L("call.message_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("common.cancel")) { showsMessageComposer = false }
                        .accessibilityIdentifier("call.message.cancel")
                }
            }
            .task { messageFieldFocused = true }
        }
        .presentationDetents([.medium])
    }

    private func openMessageComposer() {
        guard model.callState == .connected, !showsMessageComposer else { return }
        Task {
            guard await model.setComposingMessage(true) else { return }
            showsMessageComposer = true
        }
    }

    private func sendMessage() {
        let message = messageDraft
        guard !isSendingMessage, model.callState == .connected,
              !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        isSendingMessage = true
        Task {
            let sent = await model.sendTextMessage(message)
            isSendingMessage = false
            if sent {
                messageDraft = ""
                showsMessageComposer = false
            }
        }
    }

    private func configureShakeDetector() {
        guard model.settings.shakeEnabled else {
            shakeDetector.stop()
            return
        }
        shakeDetector.start(sensitivity: model.settings.shakeSensitivity) {
            guard isActive else { return }
            Task { await model.handleShakeGesture() }
        }
    }
#endif

#if os(macOS)
    private func configureMacShortcuts() {
        shortcutMonitor.start(settings: model.settings) { action in
            guard isActive else { return }
            switch action {
            case .microphone: model.toggleMicrophone()
            case .camera: model.toggleCamera()
            case .photo: Task { await model.takePhoto() }
            case .screen: Task { await model.toggleScreenSharing() }
            case .hangUp: Task { await model.endConversation() }
            }
        }
    }
#endif

    private var isFailure: Bool {
        if case .failed = model.callState { return true }
        return false
    }

    private var isActive: Bool {
        model.callState == .connecting || model.callState == .connected || model.callState == .reconnecting
    }

    private var controls: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), spacing: 8)], spacing: 8) {
            Button {
                model.toggleMicrophone()
            } label: {
                Label(
                    model.isMicrophoneEnabled
                        ? L("call.microphone_mute")
                        : L("call.microphone_enable"),
                    systemImage: model.isMicrophoneEnabled ? "mic.fill" : "mic.slash.fill"
                )
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityLabel(L("call.microphone"))
            .accessibilityValue(model.isMicrophoneEnabled
                ? L("common.enabled")
                : L("common.disabled"))
            .accessibilityHint(model.isMicrophoneEnabled
                ? L("call.microphone_disable_hint")
                : L("call.microphone_enable_hint"))

            Button {
                model.toggleCamera()
            } label: {
                Label(
                    model.isCameraEnabled
                        ? L("call.camera_disable")
                        : L("call.camera_enable"),
                    systemImage: model.isCameraEnabled ? "video.fill" : "video.slash.fill"
                )
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityLabel(L("call.camera"))
            .accessibilityValue(model.isCameraRequestedEnabled
                ? (model.isUsingMetaCamera ? L("call.camera_source_meta") : L("common.enabled_feminine"))
                : L("common.disabled_feminine"))
            .accessibilityHint(model.isCameraRequestedEnabled
                ? L("call.camera_disable_hint")
                : L("call.camera_enable_hint"))

            Button {
                Task { await model.switchCamera() }
            } label: {
                Label(L("call.camera_switch"), systemImage: "camera.rotate")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .disabled(!model.isCameraEnabled || model.isUsingMetaCamera)
            .accessibilityValue(model.isUsingMetaCamera
                ? L("call.camera_source_meta")
                : (model.isUsingFrontCamera ? L("call.camera_front") : L("call.camera_back")))

            Button {
                Task { await model.takePhoto() }
            } label: {
                Label(L("call.photo"), systemImage: "camera.shutter.button")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .disabled(!model.isCameraEnabled || model.isSavingPhoto)

#if os(macOS)
            Button {
                Task { await model.toggleScreenSharing() }
            } label: {
                Label(
                    model.isScreenSharing ? L("call.screen_stop") : L("call.screen_start"),
                    systemImage: model.isScreenSharing ? "rectangle.slash" : "rectangle.on.rectangle"
                )
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityValue(model.isScreenSharing ? L("common.enabled") : L("common.disabled"))
#endif

            Button {
                Task { await model.toggleLight() }
            } label: {
                Label(
                    model.isLightEnabled
                        ? L("call.light_disable")
                        : L("call.light_enable"),
                    systemImage: model.isLightEnabled ? "flashlight.on.fill" : "flashlight.off.fill"
                )
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .disabled(!model.isCameraEnabled || model.isUsingMetaCamera)

            Button {
                model.isTranscriptVisible.toggle()
            } label: {
                Label(
                    model.isTranscriptVisible
                        ? L("call.transcript_hide")
                        : L("call.transcript_show"),
                    systemImage: "captions.bubble"
                )
                .frame(maxWidth: .infinity, minHeight: 44)
            }
#if os(iOS)
            Button {
                openMessageComposer()
            } label: {
                Label(L("call.message_open"), systemImage: "text.bubble")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .disabled(model.callState != .connected)
            .accessibilityIdentifier("call.message.open")
#endif
        }
        .buttonStyle(.bordered)
    }
}

private struct HistoryView: View {
    @EnvironmentObject private var model: AppModel
    @State private var conversationToDelete: Conversation?
    @State private var conversationToRename: Conversation?
    @State private var renameText = ""
    @State private var selectedConversationIDs: Set<UUID> = []
    @State private var showsSelectedDeleteConfirmation = false
    @State private var conversationToContinue: Conversation?
    let favoritesOnly: Bool

    private var displayedConversations: [Conversation] {
        favoritesOnly ? model.conversations.filter(\.favorite) : model.conversations
    }

    private var allSelectedAreFavorites: Bool {
        let selected = model.conversations.filter { selectedConversationIDs.contains($0.id) }
        return !selected.isEmpty && selected.allSatisfy(\.favorite)
    }

    var body: some View {
        Group {
            if displayedConversations.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(
                    favoritesOnly
                        ? L("favorites.empty")
                        : L("history.empty")
                )
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(favoritesOnly ? "favorites.empty" : "history.empty")
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(favoritesOnly
                ? L("favorites.empty")
                : L("history.empty"))
            .accessibilityIdentifier(favoritesOnly ? "favorites.empty.container" : "history.empty.container")
            } else {
                List(displayedConversations) { conversation in
                    NavigationLink(conversation.name) {
                        TranscriptView(conversation: conversation)
                    }
                    .accessibilityValue([
                        conversation.favorite ? L("history.favorite_value") : "",
                        selectedConversationIDs.contains(conversation.id)
                            ? L("history.selected_value") : ""
                    ].filter { !$0.isEmpty }.joined(separator: ", "))
                    .accessibilityAction(named: selectedConversationIDs.contains(conversation.id)
                        ? L("history.deselect")
                        : L("history.select")) {
                        if selectedConversationIDs.contains(conversation.id) {
                            selectedConversationIDs.remove(conversation.id)
                        } else {
                            selectedConversationIDs.insert(conversation.id)
                        }
                    }
                    .accessibilityAction(named: L("history.rename")) {
                        renameText = conversation.name
                        conversationToRename = conversation
                    }
                    .accessibilityAction(named: L("history.continue")) {
                        conversationToContinue = conversation
                    }
                    .accessibilityAction(named: conversation.favorite
                        ? L("history.favorite_remove")
                        : L("history.favorite_add")) {
                        Task { await model.toggleFavorite(conversation.id) }
                    }
                    .accessibilityAction(named: L("history.delete")) {
                        conversationToDelete = conversation
                    }
                }
            }
        }
        .navigationTitle(favoritesOnly
            ? L("home.favorites")
            : L("home.history"))
        .navigationDestination(isPresented: Binding(
            get: { conversationToContinue != nil },
            set: { if !$0 { conversationToContinue = nil } }
        )) {
            if let conversationToContinue {
                CallView(startsAutomatically: true, continuing: conversationToContinue)
            }
        }
        .toolbar {
            if !selectedConversationIDs.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Menu(L("history.selected_menu")) {
                        Button(allSelectedAreFavorites
                            ? L("history.favorite_remove_selected")
                            : L("history.favorite_add_selected")) {
                            let ids = selectedConversationIDs
                            let newFavoriteValue = !allSelectedAreFavorites
                            selectedConversationIDs.removeAll()
                            Task { await model.setFavorite(ids, favorite: newFavoriteValue) }
                        }
                        Button(L("history.delete_selected"), role: .destructive) {
                            showsSelectedDeleteConfirmation = true
                        }
                        Button(L("history.clear_selection")) {
                            selectedConversationIDs.removeAll()
                        }
                    }
                }
            }
        }
        .confirmationDialog(
            L("history.delete_question"),
            isPresented: Binding(
                get: { conversationToDelete != nil },
                set: { if !$0 { conversationToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(L("history.delete_confirm"), role: .destructive) {
                guard let id = conversationToDelete?.id else { return }
                conversationToDelete = nil
                Task { await model.deleteConversation(id) }
            }
            Button(L("common.cancel"), role: .cancel) {
                conversationToDelete = nil
            }
        }
        .confirmationDialog(
            L("history.delete_selected_question"),
            isPresented: $showsSelectedDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button(L("history.delete_selected"), role: .destructive) {
                let ids = selectedConversationIDs
                selectedConversationIDs.removeAll()
                Task { await model.deleteConversations(ids) }
            }
            Button(L("common.cancel"), role: .cancel) {}
        }
        .alert(
            L("history.rename"),
            isPresented: Binding(
                get: { conversationToRename != nil },
                set: { if !$0 { conversationToRename = nil } }
            )
        ) {
            TextField(L("history.rename_field"), text: $renameText)
            Button(L("common.save")) {
                guard let id = conversationToRename?.id else { return }
                conversationToRename = nil
                Task { await model.renameConversation(id, name: renameText) }
            }
            Button(L("common.cancel"), role: .cancel) {
                conversationToRename = nil
            }
        }
    }
}

private struct TranscriptView: View {
    @EnvironmentObject private var model: AppModel
    let conversation: Conversation

    var body: some View {
        List(conversation.transcript) { entry in
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.gemini ? L("speaker.gemini") : L("speaker.user"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(entry.text)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(entry.gemini ? L("speaker.gemini") : L("speaker.user"))
            .accessibilityValue(entry.text)
        }
        .navigationTitle(conversation.name)
        .safeAreaInset(edge: .bottom) {
            HStack {
                ShareLink(item: model.shareableConversationText(conversation)) {
                    Label(L("history.share"), systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
                .disabled(conversation.transcript.isEmpty)
                .accessibilityIdentifier("history.share")

                Spacer()
                NavigationLink {
                    CallView(startsAutomatically: true, continuing: conversation)
                } label: {
                    Label(L("history.continue"), systemImage: "arrow.forward.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
    }
}

private struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var apiKey = ""
    @State private var storedAPIKeyCount: Int?
    @State private var isSavingAPIKeys = false
    @State private var showsAPIKeyImporter = false
    @State private var confirmation = ""
    @State private var showsDeleteConfirmation = false
    @State private var draft = AppSettings()
    @State private var showsImporter = false
    @State private var showsExporter = false
    @State private var exportedDocument: ProactiviewArchiveDocument?
    @State private var includeAPIKeyInExport = false
    @State private var settingsSaveTask: Task<Void, Never>?
    @State private var showsVoicePicker = false
    @State private var showsLanguagePicker = false
    @State private var isGeminiSettingsExpanded = true
    @State private var localizationRevision = 0
    @State private var isAPIKeyVisible = false
    @FocusState private var isAPIKeyFocused: Bool


    var body: some View {
        Form {
            Section(L("settings.api_section")) {
                DisclosureGroup("Gemini", isExpanded: $isGeminiSettingsExpanded) {
                    apiKeyField
                        .disabled(isSavingAPIKeys)
                    Text(storedAPIKeyCount.map { String(format: L("settings.api_keys_count"), $0) }
                         ?? L("diagnostics.not_checked"))
                        .accessibilityIdentifier("settings.api-key-list")
                    Text(L("settings.api_keys_validation_note"))
                        .font(.footnote)
                    Button(L("settings.api_keys_import")) {
                        showsAPIKeyImporter = true
                    }
                    .accessibilityIdentifier("settings.api-keys-import")
                    .disabled(isSavingAPIKeys)
                    .frame(minHeight: 44)
                    Button(L("settings.api_keys_save")) {
                        saveEnteredAPIKey()
                    }
                    .disabled(apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSavingAPIKeys)
                    .accessibilityIdentifier("settings.api-keys-save")
                    .frame(minHeight: 44)
                    if isSavingAPIKeys {
                        ProgressView(L("settings.api_keys_testing"))
                            .accessibilityIdentifier("settings.api-keys-testing")
                    }

                    Button(L("settings.paste_key")) {
                        pasteAPIKey()
                    }
                    .disabled(isSavingAPIKeys)

                    Link(L("settings.get_key"), destination: URL(string: "https://aistudio.google.com/apikey")!)

                    Button(L("settings.delete_key"), role: .destructive) {
                        showsDeleteConfirmation = true
                    }
                    .disabled(isSavingAPIKeys)
                    .frame(minHeight: 44)
                    .confirmationDialog(
                        L("settings.delete_key_question"),
                        isPresented: $showsDeleteConfirmation,
                        titleVisibility: .visible
                    ) {
                        Button(L("settings.delete_key_confirm"), role: .destructive) {
                            do {
                                try model.keyStore.delete()
                                storedAPIKeyCount = 0
                                apiKey = ""
                                confirmation = L("settings.key_deleted")
                                Task { await model.refreshLiveModels() }
                            } catch {
                                model.presentedError = error.localizedDescription
                            }
                        }
                        Button(L("common.cancel"), role: .cancel) {}
                    }

                    if !confirmation.isEmpty {
                        Text(confirmation)
                            .accessibilityLabel(confirmation)
                    }
                    Link(L("settings.billing"), destination: URL(string: "https://aistudio.google.com/billing")!)
                        .accessibilityIdentifier("settings.billing")
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("settings.gemini-section")
            }

            Section(L("settings.speech_section")) {
                Button {
                    showsLanguagePicker = true
                } label: {
                    Text(L("settings.language") + ": " + languageName(draft.languageCode))
                }
                Button {
                    showsVoicePicker = true
                } label: {
                    Text(String(format: L("settings.voice_button"), selectedVoiceName))
                }
                .disabled(model.isLoadingVoices)
                if model.isLoadingVoices { ProgressView(L("settings.voice_catalog_loading")) }
                Toggle(L("settings.conversation_transcription"), isOn: $draft.conversationTranscriptionEnabled)
                    .accessibilityIdentifier("settings.conversation-transcription")
                    .accessibilityHint(L("settings.conversation_transcription_hint"))
                Text(L("settings.conversation_transcription_info")).font(.footnote)
                Toggle(L("settings.echo_protection"), isOn: $draft.echoProtection)
                Text(L("settings.echo_protection_info")).font(.footnote)
                Toggle(L("settings.local_tts"), isOn: $draft.localTtsEnabled)
                Slider(value: Binding(get: { Double(draft.localTtsSpeedPercent) }, set: { draft.localTtsSpeedPercent = Int($0.rounded()) }), in: 50...200, step: 1) {
                    Text(L("settings.local_tts_speed"))
                }
                .accessibilityLabel(L("settings.local_tts_speed"))
                .accessibilityValue(Text(String(format: L("settings.local_tts_speed_value"), draft.localTtsSpeedPercent)))
                .accessibilityHint(L("settings.local_tts_adjustment_hint"))
                .disabled(!draft.localTtsEnabled)
                Slider(value: Binding(get: { Double(draft.localTtsVolumePercent) }, set: { draft.localTtsVolumePercent = Int($0.rounded()) }), in: 0...100, step: 1) {
                    Text(L("settings.local_tts_volume"))
                }
                .accessibilityLabel(L("settings.local_tts_volume"))
                .accessibilityValue(Text(String(format: L("settings.local_tts_volume_value"), draft.localTtsVolumePercent)))
                .accessibilityHint(L("settings.local_tts_adjustment_hint"))
                .disabled(!draft.localTtsEnabled)
                Text(L("settings.local_tts_info")).font(.footnote)
            }

            Section(L("settings.models_section")) {
                TextField(L("settings.greeting"), text: $draft.greeting)
                Picker(L("settings.live_model"), selection: $draft.liveModelName) {
                    ForEach(model.liveModels) { item in
                        Text(item.displayName)
                            .tag(item.id)
                    }
                }
                .disabled(model.liveModels.isEmpty)
                Button(L("settings.refresh_live_models")) { Task { await model.refreshLiveModels() } }
                if model.liveModels.isEmpty && !model.isLoadingLiveModels {
                    Text(L("settings.live_models_empty"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if model.isLoadingLiveModels {
                    ProgressView(L("settings.live_models_refreshing"))
                        .accessibilityAddTraits(.updatesFrequently)
                }
                Toggle(L("settings.system_instruction"), isOn: $draft.systemInstructionEnabled)
                    .accessibilityIdentifier("settings.system-instruction-enabled")
            }

            Section(L("settings.shortcuts_section")) {
#if os(iOS)
                Toggle(L("settings.shake_enabled"), isOn: $draft.shakeEnabled)
                Picker(L("settings.shake_sensitivity"), selection: $draft.shakeSensitivity) {
                    Text(L("settings.sensitivity_low")).tag(0)
                    Text(L("settings.sensitivity_standard")).tag(1)
                    Text(L("settings.sensitivity_high")).tag(2)
                }
                .disabled(!draft.shakeEnabled)
#else
                Text(L("settings.shortcuts_info"))
                    .font(.footnote)
                Toggle("\(L("settings.shortcut_microphone_global")), Control+Shift+M", isOn: $draft.globalMicrophoneShortcut)
                Toggle("\(L("settings.shortcut_camera_global")), Control+Shift+O", isOn: $draft.globalCameraShortcut)
                Toggle("\(L("settings.shortcut_photo_global")), Control+Shift+P", isOn: $draft.globalPhotoShortcut)
                Toggle("\(L("settings.shortcut_screen_global")), Control+Shift+S", isOn: $draft.globalScreenShortcut)
                Toggle("\(L("settings.shortcut_hangup_global")), Control+Shift+H", isOn: $draft.globalHangUpShortcut)
#endif
            }

            #if os(iOS)
            Section(L("settings.integrations_section")) {
                Picker(L("settings.phone_camera_quality"), selection: $draft.phoneCameraFrameQuality) {
                    Text(L("settings.camera_quality_low")).tag(CameraFrameQuality.low)
                    Text(L("settings.camera_quality_medium")).tag(CameraFrameQuality.medium)
                    Text(L("settings.camera_quality_high")).tag(CameraFrameQuality.high)
                }
                #if canImport(MWDATCore)
                Picker(L("settings.meta_camera_quality"), selection: $draft.metaCameraFrameQuality) {
                    Text(L("settings.camera_quality_low")).tag(CameraFrameQuality.low)
                    Text(L("settings.camera_quality_medium")).tag(CameraFrameQuality.medium)
                    Text(L("settings.camera_quality_high")).tag(CameraFrameQuality.high)
                }
                Toggle(L("settings.camera_source_auto"), isOn: $draft.automaticCameraSource)
                Text(L("settings.camera_source_auto_info")).font(.footnote)
                #endif
                #if canImport(MWDATCore) && canImport(MWDATCamera)
                MetaWearablesSettingsSection(controller: model.metaWearables, model: model)
                #endif
                Button(L("settings.import")) { showsImporter = true }
                Button(L("settings.export")) {
                    do {
                        exportedDocument = try model.exportArchive(includeAPIKey: includeAPIKeyInExport)
                        showsExporter = true
                    } catch { model.presentedError = error.localizedDescription }
                }
                Toggle(L("settings.export_api_key"), isOn: $includeAPIKeyInExport)
                Text(L(includeAPIKeyInExport ? "settings.export_api_key_warning" : "settings.export_api_key_safe")).font(.footnote)
            }
            #endif



#if !os(iOS)
            Section(L("settings.data_section")) {
                Button(L("settings.import")) {
                    showsImporter = true
                }

                Button(L("settings.export")) {
                    do {
                        exportedDocument = try model.exportArchive(includeAPIKey: includeAPIKeyInExport)
                        showsExporter = true
                    } catch {
                        model.presentedError = error.localizedDescription
                    }
                }

                Toggle(L("settings.export_api_key"), isOn: $includeAPIKeyInExport)
                Text(L(includeAPIKeyInExport
                    ? "settings.export_api_key_warning"
                    : "settings.export_api_key_safe"))
                    .font(.footnote)
            }
#endif

#if os(iOS)
            Section(L("home.help")) {
                NavigationLink {
                    SettingsWhatsNewDestination()
                } label: {
                    HomeNavigationLabel(title: L("home.whats_new"), systemImage: "sparkles")
                }
                .accessibilityIdentifier("settings.whats-new")

                NavigationLink { HelpView() } label: {
                    HomeNavigationLabel(title: L("home.help"), systemImage: "questionmark.circle")
                }
                .accessibilityIdentifier("settings.help")

                NavigationLink { DiagnosticsView() } label: {
                    HomeNavigationLabel(title: L("home.diagnostics"), systemImage: "stethoscope")
                }
                .accessibilityIdentifier("settings.diagnostics")
            }
#endif

            Section(L("settings.about_section")) {
                Image("VenaLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 180)
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Kazimierz Parzych")
                        .font(.headline)
                    Text(L("settings.apple_version"))
                    Link("kazek5p@gmail.com", destination: URL(string: "mailto:kazek5p@gmail.com")!)
                }
                .padding(.vertical, 4)
            }
        }
        .id(localizationRevision)
        .navigationTitle("")
        .background {
#if os(iOS)
            BackButtonTitleConfigurator(title: L("home.settings"))
                .frame(width: 0, height: 0)
#endif
        }
        .task {
            draft = model.settings
            storedAPIKeyCount = try? model.keyStore.readAll().count
            apiKey = ""
            await model.refreshLiveModels()
            await model.loadAssistantVoices(languageCode: draft.languageCode)
        }
        .onChange(of: draft) { _, newValue in
            settingsSaveTask?.cancel()
            settingsSaveTask = Task {
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                await model.saveSettings(newValue)
            }
        }
        .onChange(of: draft.languageCode) { oldLanguage, newLanguage in
            AppLocalization.setLanguage(newLanguage)
            localizationRevision += 1
            if draft.systemInstruction.trimmingCharacters(in: .whitespacesAndNewlines)
                == AppSettings.defaultSystemInstruction(for: oldLanguage) {
                draft.systemInstruction = AppSettings.defaultSystemInstruction(for: newLanguage)
            }
            draft.voiceName = ""
            Task { await model.loadAssistantVoices(languageCode: newLanguage) }
        }
        .onDisappear {
            settingsSaveTask?.cancel()
            Task { await model.saveSettings(draft) }
            isAPIKeyVisible = false
        }
        .fileImporter(isPresented: $showsImporter, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let hasAccess = url.startAccessingSecurityScopedResource()
                defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
                let data = try Data(contentsOf: url)
                Task {
                    await model.importArchive(data)
                    draft = model.settings
                    storedAPIKeyCount = try? model.keyStore.readAll().count
                    apiKey = ""
                    confirmation = L("settings.imported")
                }
            } catch {
                model.presentedError = error.localizedDescription
            }
        }
        .fileImporter(isPresented: $showsAPIKeyImporter, allowedContentTypes: [.plainText, .json]) { result in
            do {
                let url = try result.get()
                let hasAccess = url.startAccessingSecurityScopedResource()
                defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
                saveAPIKeys(from: try Data(contentsOf: url), appending: true)
            } catch {
                model.presentedError = error.localizedDescription
            }
        }
        .fileExporter(
            isPresented: $showsExporter,
            document: exportedDocument,
            contentType: .json,
            defaultFilename: "proactiview-backup"
        ) { result in
            if case let .failure(error) = result {
                model.presentedError = error.localizedDescription
            } else {
                confirmation = L("settings.exported")
            }
            exportedDocument = nil
        }
        .sheet(isPresented: $showsVoicePicker) {
            VoicePickerView(selection: $draft.voiceName)
                .environmentObject(model)
        }
        .sheet(isPresented: $showsLanguagePicker) {
            LanguagePickerView(selection: $draft.languageCode)
        }
    }

    private var selectedVoiceName: String {
        guard !draft.voiceName.isEmpty else { return L("settings.voice_auto") }
        return model.assistantVoices.first(where: { $0.id == draft.voiceName })?.name ?? draft.voiceName
    }

    private func languageName(_ code: String) -> String {
        let locale = Locale(identifier: AppLocalization.languageCode)
        return locale.localizedString(forIdentifier: code)?.capitalized(with: locale) ?? code
    }

    @ViewBuilder
    private var apiKeyField: some View {
        if shouldMaskAPIKey {
            VStack(alignment: .leading, spacing: 8) {
                if isAPIKeyVisible {
                    configuredAPIKeyField(TextField(L("settings.api_key"), text: $apiKey))
                } else {
                    configuredAPIKeyField(SecureField(L("settings.api_key"), text: $apiKey))
                }
                Button(L(isAPIKeyVisible ? "settings.api_key_hide" : "settings.api_key_show")) {
                    isAPIKeyVisible.toggle()
                }
                .frame(minHeight: 44)
                .accessibilityIdentifier("settings.api-key-reveal")
                .accessibilityHint(L(isAPIKeyVisible ? "settings.api_key_hide_hint" : "settings.api_key_show_hint"))
            }
        } else {
            configuredAPIKeyField(TextField(L("settings.api_key"), text: $apiKey))
        }
    }

    private var shouldMaskAPIKey: Bool {
#if os(iOS)
        Bundle.main.infoDictionary?["VenaMetaVariant"] as? Bool == true
#else
        false
#endif
    }

    private func configuredAPIKeyField<Field: View>(_ field: Field) -> some View {
#if os(iOS)
        field
            .accessibilityLabel(L("settings.api_key"))
            .accessibilityIdentifier("settings.api-key")
            .accessibilityHint(L("settings.api_key_hint"))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused($isAPIKeyFocused)
            .submitLabel(.done)
#else
        field
            .accessibilityLabel(L("settings.api_key"))
            .accessibilityIdentifier("settings.api-key")
            .accessibilityHint(L("settings.api_key_hint"))
            .focused($isAPIKeyFocused)
#endif
    }

    private func saveEnteredAPIKey() {
        guard !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        saveAPIKeys(from: Data(apiKey.utf8), appending: true)
    }

    private func saveAPIKeys(from data: Data, appending: Bool) {
        guard !isSavingAPIKeys else { return }
        isSavingAPIKeys = true
        Task { @MainActor in
            defer { isSavingAPIKeys = false }
            do {
                let testedCount = try await model.testAndSaveAPIKeys(from: data, appending: appending)
                storedAPIKeyCount = try? model.keyStore.readAll().count
                apiKey = ""
                isAPIKeyVisible = false
                confirmation = String(format: L("settings.api_keys_saved"), testedCount)
            } catch {
                model.presentedError = error.localizedDescription
            }
        }
    }

    private func pasteAPIKey() {
#if os(iOS)
        let clipboardText = UIPasteboard.general.string
#else
        let clipboardText = NSPasteboard.general.string(forType: .string)
#endif
        let normalizedKey = clipboardText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._~-")
        guard !normalizedKey.isEmpty,
              normalizedKey.unicodeScalars.allSatisfy(allowed.contains) else {
            model.presentedError = L("settings.key_clipboard_error")
            return
        }
        apiKey = normalizedKey
    }
}

#if os(iOS) && canImport(MWDATCore) && canImport(MWDATCamera)
private struct MetaWearablesSettingsSection: View {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject var controller: MetaWearablesController
    let model: AppModel
    @State private var showingMetaUnregistrationConfirmation = false
    @State private var metaConnectionDiagnosticResult: MetaConnectionDiagnosticPolicy.Result?

    var body: some View {
        Group {
            LabeledContent(L("settings.meta_registration"), value: registrationStatus)
            Button(L("settings.meta_registration_start")) {
                Task { await model.startMetaRegistration() }
            }
            .accessibilityLabel(L("settings.meta_registration_start"))
            .disabled(controller.registrationState == .registered || controller.registrationState == .registering || controller.isConnectionDiagnosticRunning)
            .frame(minHeight: 44)
            .accessibilityHint(L("settings.meta_registration_hint"))

            if controller.registrationState == .registered {
                Button(L("settings.meta_registration_unregister")) {
                    showingMetaUnregistrationConfirmation = true
                }
                .disabled(controller.isConnectionDiagnosticRunning)
                .frame(minHeight: 44)
                .accessibilityHint(L("settings.meta_registration_unregister_hint"))
            }

            LabeledContent(
                L("settings.meta_connection"),
                value: controller.isDeviceConnected ? L("meta.connected") : L("meta.not_connected")
            )
            LabeledContent(
                L("settings.meta_detected"),
                value: availabilityStatusText
            )
            Button(L("settings.meta_connection_test")) {
                metaConnectionDiagnosticResult = nil
                Task {
                    metaConnectionDiagnosticResult = await controller.runConnectionDiagnostic(
                        quality: model.settings.metaCameraFrameQuality
                    )
                }
            }
            .disabled(controller.isConnectionDiagnosticRunning || isConversationActive)
            .frame(minHeight: 44)
            .accessibilityIdentifier("settings.meta.connection-test")
            .accessibilityHint(L("settings.meta_connection_test_hint"))

            if controller.isConnectionDiagnosticRunning {
                Text(L("settings.meta_connection_test_running"))
                    .accessibilityAddTraits(.updatesFrequently)
            }
            if let result = metaConnectionDiagnosticResult {
                Text(L(diagnosticMessageKey(for: result)))
                    .accessibilityIdentifier("settings.meta.connection-test.status")
            }
            if controller.isGlassesAppUpdateRequired {
                Text(L("settings.meta_app_update_required"))
                    .accessibilityIdentifier("settings.meta.glasses-update-required")
                Button(L("settings.meta_app_update_open")) {
                    Task { await model.openMetaGlassesAppUpdate() }
                }
                .frame(minHeight: 44)
                .accessibilityIdentifier("settings.meta.open-glasses-update")
            }

            LabeledContent(L("settings.meta_camera_permission"), value: cameraPermissionStatus)
            Button(L("settings.meta_camera_permission_request")) {
                Task { await model.requestMetaCameraPermission() }
            }
            .disabled(controller.registrationState != .registered || controller.isConnectionDiagnosticRunning)
            .frame(minHeight: 44)
            .accessibilityHint(L("settings.meta_camera_permission_hint"))

            Text(L("settings.meta_info"))
                .font(.footnote)
            if let error = controller.lastError, !error.isEmpty {
                Text(error)
                    .font(.footnote)
                    .accessibilityLabel("\(L("settings.meta_error")): \(error)")
            }
        }
        .confirmationDialog(
            L("settings.meta_registration_unregister_question"),
            isPresented: $showingMetaUnregistrationConfirmation
        ) {
            Button(L("settings.meta_registration_unregister_confirm"), role: .destructive) {
                Task { await model.startMetaUnregistration() }
            }
            Button(L("common.cancel"), role: .cancel) {}
        }
        .onAppear { refreshCameraPermissionStatus() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refreshCameraPermissionStatus() }
        }
        .onChange(of: controller.registrationState) { _, state in
            if state == .registered { refreshCameraPermissionStatus() }
        }
    }

    private func refreshCameraPermissionStatus() {
        Task { await controller.checkCameraPermission() }
    }

    private var isConversationActive: Bool {
        switch model.callState {
        case .connecting, .connected, .reconnecting:
            return true
        default:
            return false
        }
    }

    private var availabilityStatusText: String {
        switch controller.availabilityStatus {
        case .unknown:
            L("meta.detection_unknown")
        case .notDetected:
            L("common.no")
        case .detected:
            L("common.yes")
        }
    }

    private func diagnosticMessageKey(for result: MetaConnectionDiagnosticPolicy.Result) -> String {
        switch result {
        case .unavailable:
            return "settings.meta_connection_test_unavailable"
        case .connectionUnknown:
            return "settings.meta_connection_test_unknown"
        case .appNotRegistered:
            return "settings.meta_connection_test_unregistered"
        case .glassesNotConnected:
            return "settings.meta_connection_test_disconnected"
        case .cameraPermissionRequired:
            return "settings.meta_connection_test_permission"
        case .glassesAppUpdateRequired:
            return "settings.meta_app_update_required"
        case .cameraStreamOK:
            return "settings.meta_connection_test_success"
        case .cameraStreamFailed:
            return "settings.meta_connection_test_failed"
        case .cameraStreamTimeout:
            return "settings.meta_connection_test_timeout"
        case .cameraStopFailed:
            return "settings.meta_connection_test_stop_failed"
        case .cameraBusy:
            return "settings.meta_connection_test_busy"
        }
    }

    private var registrationStatus: String {
        switch controller.registrationState {
        case .unavailable: L("meta.registration_unavailable")
        case .available: L("meta.registration_available")
        case .registering: L("meta.registration_registering")
        case .registered: L("meta.registration_registered")
        }
    }

    private var cameraPermissionStatus: String {
        guard controller.hasCheckedCameraPermission else { return L("meta.permission_not_checked") }
        return controller.hasCameraPermission ? L("meta.permission_granted") : L("meta.permission_denied")
    }
}
#endif

private struct LanguagePickerView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selection: String

    var body: some View {
        NavigationStack {
            List(AppSettings.supportedLanguageCodes, id: \.self) { code in
                Button {
                    selection = code
                    dismiss()
                } label: {
                    HStack {
                        Text(languageName(code))
                        Spacer()
                        if code == selection {
                            Image(systemName: "checkmark")
                                .accessibilityHidden(true)
                        }
                    }
                }
                .accessibilityValue(code == selection ? L("settings.voice_selected") : "")
            }
            .navigationTitle(L("settings.language"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("common.back")) { dismiss() }
                }
            }
        }
    }

    private func languageName(_ code: String) -> String {
        let locale = Locale(identifier: AppLocalization.languageCode)
        return locale.localizedString(forIdentifier: code)?.capitalized(with: locale) ?? code
    }
}

private struct VoicePickerView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Binding var selection: String
    @State private var previewTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            List {
                if model.previewingVoiceID != nil {
                    ProgressView(L("settings.voice_preview_progress"))
                }
                ForEach(model.assistantVoices) { voice in
                    Button {
                        selection = voice.id
                        previewTask?.cancel()
                        model.stopVoicePreview()
                        previewTask = Task { await model.previewAssistantVoice(id: voice.id) }
                    } label: {
                        HStack {
                            Text(voice.id.isEmpty ? L("settings.voice_auto") : voice.name)
                            Spacer()
                            if selection == voice.id {
                                Image(systemName: "checkmark")
                                    .accessibilityHidden(true)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .accessibilityValue(selection == voice.id
                        ? L("settings.voice_selected")
                        : "")
                    .accessibilityHint(L("settings.voice_choice_hint"))
                }
            }
            .navigationTitle(L("settings.voice"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("common.back")) { dismiss() }
                }
                if model.previewingVoiceID != nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("settings.voice_preview_stop")) {
                            previewTask?.cancel()
                            model.stopVoicePreview()
                        }
                    }
                }
            }
        }
        .onDisappear {
            previewTask?.cancel()
            model.stopVoicePreview()
        }
    }
}

#if os(iOS)
private struct BackButtonTitleConfigurator: UIViewControllerRepresentable {
    let title: String

    func makeUIViewController(context: Context) -> UIViewController {
        UIViewController()
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {
        DispatchQueue.main.async {
            guard let navigationController = controller.navigationController,
                  navigationController.viewControllers.count >= 2 else { return }
            let previousController = navigationController.viewControllers[
                navigationController.viewControllers.count - 2
            ]
            previousController.navigationItem.backButtonTitle = title
            previousController.navigationItem.backButtonDisplayMode = .default
        }
    }
}
#endif
