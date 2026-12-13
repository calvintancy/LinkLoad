import AppKit
import LinkLoadCore

@MainActor
final class ApplicationDelegate: NSObject, NSApplicationDelegate {
    private let store = StatusStore()
    private let launchAtLogin = LaunchAtLoginModel()
    private let windowSnapping = WindowSnappingFeature()
    private let topApps = TopAppsModel()
    private var loadMonitor: SystemLoadMonitor?
    private var networkMonitor: NetworkMonitor?
    private var statusController: StatusItemController?
    private var diagnosticTask: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusController = StatusItemController(
            store: store,
            launchAtLogin: launchAtLogin,
            windowSnapping: windowSnapping,
            topApps: topApps
        )
        windowSnapping.start()

        let deliver: @Sendable (TelemetryEvent) -> Void = { [weak self] event in
            Task { @MainActor [weak self] in
                self?.store.accept(event)
            }
        }

        let loadMonitor = SystemLoadMonitor(deliver: deliver)
        let networkMonitor = NetworkMonitor(deliver: deliver)
        self.loadMonitor = loadMonitor
        self.networkMonitor = networkMonitor

        loadMonitor.start()
        networkMonitor.start()

        if ProcessInfo.processInfo.environment["LINKLOAD_DIAGNOSTICS"] == "1" {
            topApps.start()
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
        networkMonitor?.stop()
        diagnosticTask?.cancel()
        statusController?.dispose()
        statusController = nil
    }

    private func printDiagnostics() {
        let state = store.state
        let presentation = StatusPresentation(state: state)
        print("menu=\(presentation.networkSymbolName) \(presentation.title)")
        print("cpu=\(state.cpu.shortValue)")
        print("gpu=\(state.gpu.reading.shortValue) [\(state.gpu.coverageDescription)]")
        print("ram=\(state.memory.shortValue)")
        print("memory_pressure=\(state.memoryPressure)")
        print("slowing_down=\(state.isSlowingDown)")
        print("connection=\(presentation.connectionDescription)")
        let active = state.network.activeConnection
        print("active_connection=\(active.map { "\($0.kind.displayName) \($0.bsdName)" } ?? "none")")
        print("route=\(state.network.route.displayName)")
        print("speed=\(state.throughput.text ?? "none")")
        let topCPU = TopAppsCalculator.top(topApps.apps, by: .cpu).map { "\($0.name) \($0.cpuText)" }
        let topMemory = TopAppsCalculator.top(topApps.apps, by: .memory).map { "\($0.name) \($0.memoryText)" }
        print("top_cpu=\(topCPU.joined(separator: ", "))")
        print("top_memory=\(topMemory.joined(separator: ", "))")
        print("launch_at_login=\(launchAtLogin.state.diagnosticDescription)")
        print("window_snapping_intent=\(windowSnapping.state.intentDiagnostic)")
        print("window_snapping_permission=\(windowSnapping.state.permissionDiagnostic)")
        print("window_snapping_shortcuts=\(windowSnapping.state.shortcutDiagnostic)")
        print("window_snapping_chord=\(WindowSnappingFeature.shortcutDescription)")
        print("window_snapping_last_action=\(windowSnapping.state.actionDiagnostic)")
        for adapter in state.network.ethernet + [state.network.wifi].compactMap({ $0 }) {
            print("adapter=\(adapter.displayName) (\(adapter.bsdName)) \(adapter.physicalLink.displayName) \(adapter.addresses.joined(separator: ","))")
        }
    }
}
