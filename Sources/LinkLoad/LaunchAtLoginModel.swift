import Combine
import ServiceManagement

@MainActor
final class LaunchAtLoginModel: ObservableObject {
    struct State: Equatable {
        enum Status: Equatable {
            case disabled
            case enabled
            case requiresApproval
            case unavailable
        }

        let status: Status
        let errorMessage: String?

        var isSelected: Bool {
            status == .enabled || status == .requiresApproval
        }

        var canToggle: Bool {
            status != .unavailable
        }

        var statusDescription: String {
            switch status {
            case .disabled:
                "Off"
            case .enabled:
                "On"
            case .requiresApproval:
                "Approval required in System Settings"
            case .unavailable:
                "Unavailable for this copy of LinkLoad"
            }
        }
    }

    @Published private(set) var state: State

    private let service: SMAppService

    init(service: SMAppService = .mainApp) {
        self.service = service
        state = State(status: Self.status(for: service.status), errorMessage: nil)
    }

    func refresh() {
        state = State(status: Self.status(for: service.status), errorMessage: nil)
    }

    func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
            refresh()
        } catch {
            state = State(
                status: Self.status(for: service.status),
                errorMessage: error.localizedDescription
            )
        }
    }

    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    private static func status(for status: SMAppService.Status) -> State.Status {
        switch status {
        case .notRegistered:
            .disabled
        case .enabled:
            .enabled
        case .requiresApproval:
            .requiresApproval
        case .notFound:
            .unavailable
        @unknown default:
            .unavailable
        }
    }
}
