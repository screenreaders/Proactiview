import Foundation

enum TranscriptCapturePolicy {
    static func shouldCapture(enabled: Bool, text: String) -> Bool {
        enabled && !text.isEmpty
    }
}