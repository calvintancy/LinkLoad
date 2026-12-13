import AppKit
import Combine
import Foundation
import LinkLoadCore

@MainActor
final class WindowSnappingFeature: NSObject, ObservableObject {
    struct Problem: Error, Equatable, Sendable {
        let summary: String
        let diagnosticCode: Int32?

        init(summary: String, diagnosticCode: Int32? = nil) {
            self.summary = summary
            self.diagnosticCode = diagnosticCode
        }

        var diagnosticDescription: String {
            if let diagnosticCode {
                return "\(summary) [\(diagnosticCode)]"
            }
            return summary
        }
    }

    struct State: Equatable {
        enum Permission: Equatable {
            case unknown
            case trusted
            case required
        }

        enum Shortcuts: Equatable {
            case released
            case acquired
            case conflict
            case failed(Problem)
        }

        enum Availability: Equatable {
            case off
            case active
            case accessibilityRequired
            case shortcutUnavailable
            case error(Problem)
        }

        var isEnabled: Bool
        var permission: Permission
        var shortcuts: Shortcuts
        var cleanupDebtCount: Int
        var lastActionFailure: Problem?

        var availability: Availability {
            guard isEnabled else { return .off }
            guard permission != .required else { return .accessibilityRequired }
            switch shortcuts {
            case .acquired where permission == .trusted:
                return .active
            case .conflict:
                return .shortcutUnavailable
            case let .failed(problem):
                return .error(problem)
            case .released, .acquired:
                return .error(.init(summary: "Window Snapping is not active"))
            }
        }

        var canRetryShortcuts: Bool {
            guard isEnabled, permission == .trusted else { return false }
            return switch shortcuts {
            case .conflict, .failed:
                true
            case .released, .acquired:
                false
            }
        }

        var statusDescription: String {
            switch availability {
            case .off:
                cleanupDebtCount == 0 ? "Off" : "Off · shortcut cleanup needs retry"
            case .active:
                "Active"
            case .accessibilityRequired:
                "Accessibility permission required"
            case .shortcutUnavailable:
                "Shortcut unavailable"
            case let .error(problem):
                problem.summary
            }
        }

        var shortcutFailure: Problem? {
            guard case let .failed(problem) = shortcuts else { return nil }
            return problem
        }

        var intentDiagnostic: String { isEnabled ? "On" : "Off" }

        var permissionDiagnostic: String {
            switch permission {
            case .unknown: "Unknown"
            case .trusted: "Trusted"
            case .required: "Required"
            }
        }

        var shortcutDiagnostic: String {
            let ownership: String
            switch shortcuts {
            case .released:
                ownership = "Released (0 of 4)"
            case .acquired:
                ownership = "Acquired (4 of 4)"
            case .conflict:
                ownership = "Conflict (0 of 4)"
            case let .failed(problem):
                ownership = "Error: \(problem.diagnosticDescription) (0 of 4)"
            }
            return "\(ownership); cleanup_debt=\(cleanupDebtCount)"
        }

        var actionDiagnostic: String {
            lastActionFailure?.diagnosticDescription ?? "None"
        }
    }

    static let shortcutDescription = WindowSnapShortcut.displayDescription

    @Published private(set) var state: State

    private static let enabledPreferenceKey = "app.linkload.window-snapping.enabled"
    private static let accessibilityChangedNotification = Notification.Name("com.apple.accessibility.api")

    private let defaults: UserDefaults
    private let registry: CarbonHotKeyRegistry
    private let accessibility: AccessibilityWindowClient
    private let screenSource: AppKitScreenLayoutSource
    private let notificationCenter: NotificationCenter
    private var started = false
    private var session: SnapSession?
    private var sessionWindow: AccessibilityWindowClient.FocusedWindow?

    init(
        defaults: UserDefaults = .standard,
        registry: CarbonHotKeyRegistry = CarbonHotKeyRegistry(),
        accessibility: AccessibilityWindowClient = AccessibilityWindowClient(),
        screenSource: AppKitScreenLayoutSource = AppKitScreenLayoutSource(),
        notificationCenter: NotificationCenter = .default
    ) {
        self.defaults = defaults
        self.registry = registry
        self.accessibility = accessibility
        self.screenSource = screenSource
        self.notificationCenter = notificationCenter
        state = State(
            isEnabled: defaults.bool(forKey: Self.enabledPreferenceKey),
            permission: .unknown,
            shortcuts: .released,
            cleanupDebtCount: 0,
            lastActionFailure: nil
        )
        super.init()
    }

    func start() {
        if !started {
            started = true
            notificationCenter.addObserver(
                self,
                selector: #selector(screenParametersChanged),
                name: NSApplication.didChangeScreenParametersNotification,
                object: nil
            )
            // AXIsProcessTrusted() keeps answering from a cache until this process
            // receives the notification below. AppKit holds distributed notifications
            // from inactive apps, and a menu bar app is never active, so without
            // .deliverImmediately a permission change would go unnoticed until relaunch.
            DistributedNotificationCenter.default().addObserver(
                self,
                selector: #selector(accessibilityPermissionChanged),
                name: Self.accessibilityChangedNotification,
                object: nil,
                suspensionBehavior: .deliverImmediately
            )
        }
        reconcile()
    }

    func setEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: Self.enabledPreferenceKey)
        var next = state
        next.isEnabled = enabled
        next.lastActionFailure = nil
        publish(next)
        reconcile()
    }

    func refresh() {
        reconcile()
    }

    func requestAccessibility() {
        _ = accessibility.trust(prompt: true)
    }

    func stop() {
        if started {
            notificationCenter.removeObserver(
                self,
                name: NSApplication.didChangeScreenParametersNotification,
                object: nil
            )
            DistributedNotificationCenter.default().removeObserver(
                self,
                name: Self.accessibilityChangedNotification,
                object: nil
            )
            started = false
        }
        clearSession()
        let cleanupProblem = registry.release()
        var next = state
        next.shortcuts = cleanupProblem.map(State.Shortcuts.failed) ?? .released
        next.cleanupDebtCount = registry.cleanupDebtCount
        publish(next)
    }

    @objc
    private func screenParametersChanged(_ notification: Notification) {
        clearSession()
    }

    @objc
    private func accessibilityPermissionChanged(_ notification: Notification) {
        // Give macOS a moment to refresh its cached answer before re-checking.
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard let self, self.started else { return }
            self.reconcile()
        }
    }

    private func reconcile() {
        let trust = accessibility.trust(prompt: false)
        var next = state
        next.permission = trust == .trusted ? .trusted : .required

        guard state.isEnabled else {
            clearSession()
            let cleanupProblem = registry.release()
            next.shortcuts = cleanupProblem.map(State.Shortcuts.failed) ?? .released
            next.cleanupDebtCount = registry.cleanupDebtCount
            publish(next)
            return
        }

        guard trust == .trusted else {
            clearSession()
            let cleanupProblem = registry.release()
            next.shortcuts = cleanupProblem.map(State.Shortcuts.failed) ?? .released
            next.cleanupDebtCount = registry.cleanupDebtCount
            publish(next)
            return
        }

        switch registry.acquire(deliver: { [weak self] command in
            self?.handle(command)
        }) {
        case .acquired:
            next.shortcuts = .acquired
        case .conflict:
            clearSession()
            next.shortcuts = .conflict
        case let .failed(problem):
            clearSession()
            next.shortcuts = .failed(problem)
        }
        next.cleanupDebtCount = registry.cleanupDebtCount
        publish(next)
    }

    private func handle(_ command: SnapCommand) {
        guard started,
              state.isEnabled,
              state.permission == .trusted,
              registry.isAcquired
        else {
            return
        }

        guard accessibility.trust(prompt: false) == .trusted else {
            clearSession()
            let cleanupProblem = registry.release()
            var next = state
            next.permission = .required
            next.shortcuts = cleanupProblem.map(State.Shortcuts.failed) ?? .released
            next.cleanupDebtCount = registry.cleanupDebtCount
            publish(next)
            return
        }

        let focusedWindow: AccessibilityWindowClient.FocusedWindow
        switch accessibility.focusedWindow() {
        case let .window(window):
            focusedWindow = window
        case .noWindow:
            clearSession()
            clearActionFailure()
            return
        case let .failed(problem):
            clearSession()
            publishActionFailure(problem)
            return
        }

        let layout: ScreenLayout
        switch screenSource.current() {
        case let .success(current):
            layout = current
        case let .failure(problem):
            clearSession()
            publishActionFailure(problem)
            return
        }

        let sameWindow = session != nil
            && sessionWindow.map { accessibility.sameIdentity($0, focusedWindow) } == true
        let decision = WindowSnapEngine.decide(
            command: command,
            currentFrame: focusedWindow.frame,
            sessionWindowMatchesFocusedWindow: sameWindow,
            session: session,
            screens: layout
        )

        switch decision {
        case let .noOperation(nextSession, _):
            session = nextSession
            sessionWindow = nextSession == nil ? nil : focusedWindow
            clearActionFailure()
        case let .setFrame(change):
            switch accessibility.setFrame(
                change.target,
                placement: change.commit.placement,
                expectedSource: change.expectedSource,
                of: focusedWindow
            ) {
            case let .verified(actualFrame):
                session = change.commit.session(afterVerifiedFrame: actualFrame)
                sessionWindow = session == nil ? nil : focusedWindow
                clearActionFailure()
            case let .failed(failure):
                session = WindowSnapEngine.sessionAfterFailedWrite(
                    fallback: change.fallbackSession,
                    verifiedFinalFrame: failure.finalFrame
                )
                sessionWindow = session == nil ? nil : focusedWindow
                publishActionFailure(failure.presentationProblem)
            }
        }
    }

    private func clearSession() {
        session = nil
        sessionWindow = nil
    }

    private func clearActionFailure() {
        guard state.lastActionFailure != nil else { return }
        var next = state
        next.lastActionFailure = nil
        publish(next)
    }

    private func publishActionFailure(_ problem: Problem) {
        var next = state
        next.lastActionFailure = problem
        publish(next)
    }

    private func publish(_ next: State) {
        guard next != state else { return }
        state = next
    }
}
