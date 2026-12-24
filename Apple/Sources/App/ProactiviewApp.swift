import SwiftUI

@main
struct ProactiviewApp: App {
    @StateObject private var model: AppModel

    init() {
        let diagnosticOverrides: DeviceDiagnosticProbeOverrides?
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ui-test-deterministic-diagnostics") {
            diagnosticOverrides = DeviceDiagnosticProbeOverrides(microphone: { .success })
        } else {
            diagnosticOverrides = nil
        }
        #else
        diagnosticOverrides = nil
        #endif
        _model = StateObject(wrappedValue: AppModel(diagnosticProbeOverrides: diagnosticOverrides))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .task { await model.load() }
                .onOpenURL { url in
#if canImport(MWDATCore) && canImport(MWDATCamera)
                    Task { await model.handleMetaURL(url) }
#endif
                }
        }
        #if os(macOS)
        .defaultSize(width: 720, height: 620)
        #endif
    }
}
