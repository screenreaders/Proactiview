import Foundation

/// Test seam for exercising diagnostic result transitions without claiming that
/// AVFoundation, microphone hardware, or Gemini was exercised.
struct DeviceDiagnosticProbeOverrides {
    typealias Probe = @MainActor () async -> DiagnosticTestState

    var phoneCamera: Probe?
    var microphone: Probe?
    var geminiConnection: Probe?

    init(
        phoneCamera: Probe? = nil,
        microphone: Probe? = nil,
        geminiConnection: Probe? = nil
    ) {
        self.phoneCamera = phoneCamera
        self.microphone = microphone
        self.geminiConnection = geminiConnection
    }
}
