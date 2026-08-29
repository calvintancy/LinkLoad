import Combine
import LinkLoadCore

@MainActor
final class StatusStore: ObservableObject {
    @Published private(set) var state = TelemetryState()

    func accept(_ event: TelemetryEvent) {
        var next = state
        guard TelemetryReducer.reduce(&next, event: event) else { return }
        state = next
    }
}
