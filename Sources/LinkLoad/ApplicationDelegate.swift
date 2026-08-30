import AppKit
import LinkLoadCore

@MainActor
final class ApplicationDelegate: NSObject, NSApplicationDelegate {
    private let store = StatusStore()
    private let launchAtLogin = LaunchAtLoginModel()
    private let windowSnapping = WindowSnappingFeature()
    private var loadMonitor: SystemLoadMonitor?
    private var ethernetMonitor: EthernetMonitor?
    private var statusController: StatusItemController?
    private var diagnosticTask: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusController = StatusItemController(
            store: store,
            launchAtLogin: launchAtLogin,
            windowSnapping: windowSnapping
        )
        windowSnapping.start()

        let deliver: @Sendable (TelemetryEvent) -> Void = { [weak self] event in
            Task { @MainActor [weak self] in
                self?.store.accept(event)
            }
        }

        let loadMonitor = SystemLoadMonitor(deliver: deliver)
        let ethernetMonitor = EthernetMonitor(deliver: deliver)
        self.loadMonitor = loadMonitor
        self.ethernetMonitor = ethernetMonitor

        loadMonitor.start()
        ethernetMonitor.start()

        if ProcessInfo.processInfo.environment["LINKLOAD_DIAGNOSTICS"] == "1" {
            diagnosticTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard let self, !Task.isCancelled else { return }
                self.printDiagnostics()
                NSApplication.shared.terminate(nil)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        windowSnapping.stop()
        loadMonitor?.stop()
        ethernetMonitor?.stop()
        diagnosticTask?.cancel()
        statusController?.dispose()
        statusController = nil
    }

    private func printDiagnostics() {
        let state = store.state
        let presentation = StatusPresentation(state: state)
        print("menu=\(presentation.ethernetSymbolName) \(presentation.title)")
        print("cpu=\(state.cpu.shortValue)")
        print("gpu=\(state.gpu.reading.shortValue) [\(state.gpu.coverageDescription)]")
        print("ram=\(state.memory.shortValue)")
        print("ethernet=\(state.ethernet.aggregateLink.displayName)")
        print("wired_route=\(state.ethernet.route.displayName)")
        print("launch_at_login=\(launchAtLogin.state.diagnosticDescription)")
        print("window_snapping_intent=\(windowSnapping.state.intentDiagnostic)")
        print("window_snapping_permission=\(windowSnapping.state.permissionDiagnostic)")
        print("window_snapping_shortcuts=\(windowSnapping.state.shortcutDiagnostic)")
        print("window_snapping_chord=\(WindowSnappingFeature.shortcutDescription)")
        print("window_snapping_last_action=\(windowSnapping.state.actionDiagnostic)")
        for adapter in state.ethernet.adapters {
            print("adapter=\(adapter.displayName) (\(adapter.bsdName)) \(adapter.physicalLink.displayName) \(adapter.addresses.joined(separator: ","))")
        }
    }
}
