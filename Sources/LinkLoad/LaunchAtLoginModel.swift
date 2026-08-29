import Combine
import Foundation
import LinkLoadCore

@MainActor
final class LaunchAtLoginModel: ObservableObject {
    struct State: Equatable {
        enum Status: Equatable {
            case unavailable
            case disabled
            case enabled
            case needsRepair
        }

        let status: Status
        let errorMessage: String?

        var selection: Bool? {
            switch status {
            case .enabled:
                true
            case .disabled:
                false
            case .unavailable, .needsRepair:
                nil
            }
        }

        var canChange: Bool {
            status != .unavailable
        }

        var statusDescription: String {
            switch status {
            case .unavailable:
                "Unavailable: use the packaged app"
            case .disabled:
                "Off"
            case .enabled:
                "On"
            case .needsRepair:
                "Needs repair: choose Off or On"
            }
        }

        var diagnosticDescription: String {
            if let errorMessage {
                return "\(statusDescription); error: \(errorMessage)"
            }
            return statusDescription
        }
    }

    @Published private(set) var state: State

    private let executableURL: URL?
    private let launchAgentURL: URL
    private let fileManager: FileManager

    init() {
        let fileManager = FileManager.default
        let executableURL = Self.packagedExecutableURL(in: .main)
        let launchAgentURL = fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
            .appendingPathComponent("\(LaunchAgentConfiguration.label).plist")

        self.fileManager = fileManager
        self.executableURL = executableURL
        self.launchAgentURL = launchAgentURL
        state = Self.readState(
            executableURL: executableURL,
            launchAgentURL: launchAgentURL,
            fileManager: fileManager
        )
    }

    func refresh() {
        state = Self.readState(
            executableURL: executableURL,
            launchAgentURL: launchAgentURL,
            fileManager: fileManager
        )
    }

    func setEnabled(_ enabled: Bool) {
        guard let executableURL else {
            state = State(status: .unavailable, errorMessage: nil)
            return
        }

        let previousStatus = state.status
        do {
            if enabled {
                try fileManager.createDirectory(
                    at: launchAgentURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try LaunchAgentConfiguration(executablePath: executableURL.path)
                    .writeAtomically(to: launchAgentURL)
            } else if fileManager.fileExists(atPath: launchAgentURL.path) {
                try fileManager.removeItem(at: launchAgentURL)
            }
            state = State(status: enabled ? .enabled : .disabled, errorMessage: nil)
        } catch {
            state = State(
                status: previousStatus,
                errorMessage: error.localizedDescription
            )
        }
    }

    private static func packagedExecutableURL(in bundle: Bundle) -> URL? {
        guard bundle.bundleIdentifier == LaunchAgentConfiguration.label,
              bundle.bundleURL.pathExtension.lowercased() == "app",
              let executableURL = bundle.executableURL?.standardizedFileURL
        else {
            return nil
        }

        let executableDirectory = bundle.bundleURL
            .appendingPathComponent("Contents/MacOS", isDirectory: true)
            .standardizedFileURL.path + "/"
        guard executableURL.path.hasPrefix(executableDirectory) else {
            return nil
        }
        return executableURL
    }

    private static func readState(
        executableURL: URL?,
        launchAgentURL: URL,
        fileManager: FileManager
    ) -> State {
        guard let executableURL else {
            return State(status: .unavailable, errorMessage: nil)
        }
        guard fileManager.fileExists(atPath: launchAgentURL.path) else {
            return State(status: .disabled, errorMessage: nil)
        }

        let configuration = LaunchAgentConfiguration(executablePath: executableURL.path)
        let inspection: LaunchAgentConfiguration.Inspection
        do {
            inspection = configuration.inspect(propertyListData: try Data(contentsOf: launchAgentURL))
        } catch {
            inspection = .malformed
        }

        switch inspection {
        case .current:
            return State(status: .enabled, errorMessage: nil)
        case .executableMismatch, .malformed:
            return State(status: .needsRepair, errorMessage: nil)
        }
    }
}
