public struct StatusPresentation: Equatable, Sendable {
    public static let accessibilityLabel = "LinkLoad status"
    /// The panel's height in points when the screen has room for it.
    public static let preferredPanelHeight = 760.0

    /// The panel's height for a screen whose visible area, below the menu bar, is this tall. The popover's
    /// arrow and edges take about 26 pt more, and the rest is margin, so the panel's top stays on screen.
    public static func panelHeight(visibleScreenHeight: Double) -> Double {
        min(preferredPanelHeight, visibleScreenHeight - 40)
    }

    public static let slowingDownNotice = "Your Mac is hot and is slowing down to cool off."
    public static let accessibilityHelp = "Shows the network connection and the higher of CPU and GPU load. Click for details."

    public let title: String
    public let networkSymbolName: String
    public let connectionDescription: String
    public let accessibilityValue: String
    public let dominantLoad: DominantLoad

    public init(state: TelemetryState) {
        let dominant = Self.dominant(cpu: state.cpu, gpu: state.gpu.reading)
        dominantLoad = dominant
        title = dominant.title
        networkSymbolName = Self.networkSymbolName(state.network)
        connectionDescription = Self.connectionDescription(state.network)
        var items = [
            connectionDescription,
            state.cpu.accessibilityDescription(resource: "CPU"),
            state.gpu.reading.accessibilityDescription(resource: "GPU"),
            "showing \(dominant.reading.accessibilityDescription(resource: dominant.resource.fullName).lowercased())",
        ]
        if state.isSlowingDown {
            items.append("Mac is hot and slowing down to cool off")
        }
        accessibilityValue = items.joined(separator: "; ")
    }

    public static func dominant(cpu: LoadReading, gpu: LoadReading) -> DominantLoad {
        switch (cpu, gpu) {
        case let (.available(cpuValue), .available(gpuValue)) where gpuValue > cpuValue:
            return DominantLoad(resource: .gpu, reading: .available(gpuValue))
        case let (.available(cpuValue), _):
            return DominantLoad(resource: .cpu, reading: .available(cpuValue))
        case let (_, .available(gpuValue)):
            return DominantLoad(resource: .gpu, reading: .available(gpuValue))
        case (.warmingUp, _):
            return DominantLoad(resource: .cpu, reading: .warmingUp)
        case (_, .warmingUp):
            return DominantLoad(resource: .gpu, reading: .warmingUp)
        default:
            return DominantLoad(resource: .cpu, reading: .unavailable)
        }
    }

    private static func networkSymbolName(_ network: NetworkSnapshot) -> String {
        if network.ethernet.contains(where: { $0.physicalLink == .connected }) {
            return "cable.connector"
        }
        if let wifi = network.wifi {
            return wifi.physicalLink == .connected ? "wifi" : "wifi.slash"
        }
        return "cable.connector.slash"
    }

    private static func connectionDescription(_ network: NetworkSnapshot) -> String {
        if network.ethernet.contains(where: { $0.physicalLink == .connected }) {
            return "Ethernet connected"
        }
        if network.wifi?.physicalLink == .connected {
            return "Wi-Fi connected"
        }
        return "Not connected"
    }
}
