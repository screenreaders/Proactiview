import Foundation

enum DiagnosticTestState: String, Equatable, Sendable {
    case notRun
    case running
    case success
    case failure
    case permissionRequired
    case unavailable

    var localizationKey: String {
        switch self {
        case .notRun: "diagnostics.test.not_run"
        case .running: "diagnostics.test.running"
        case .success: "diagnostics.test.success"
        case .failure: "diagnostics.test.failure"
        case .permissionRequired: "diagnostics.test.permission_required"
        case .unavailable: "diagnostics.test.unavailable"
        }
    }
}

struct DiagnosticTestStatus: Equatable, Sendable {
    private(set) var state: DiagnosticTestState = .notRun
    private(set) var startedAt: Date?

    mutating func begin(at date: Date = Date()) {
        state = .running
        startedAt = date
    }

    mutating func finish(_ finalState: DiagnosticTestState) {
        guard finalState != .notRun, finalState != .running else { return }
        state = finalState
    }

    mutating func resetIfNotRunning() {
        guard state != .running else { return }
        state = .notRun
        startedAt = nil
    }
}
