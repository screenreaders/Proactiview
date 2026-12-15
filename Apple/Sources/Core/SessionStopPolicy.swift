import Foundation

enum SessionStopPolicy {
    static func waitForStop<State: Equatable & Sendable>(
        states: AsyncStream<State>,
        stoppedState: State,
        timeout: Duration
    ) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                for await state in states {
                    if state == stoppedState { return true }
                }
                return false
            }
            group.addTask {
                do {
                    try await Task.sleep(for: timeout)
                } catch {
                    return false
                }
                return false
            }

            let didStop = await group.next() ?? false
            group.cancelAll()
            return didStop
        }
    }
}
