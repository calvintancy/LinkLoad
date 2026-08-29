public struct StatusPresentation: Equatable, Sendable {
    public static let accessibilityLabel = "LinkLoad status"
    public static let accessibilityHelp = "Shows wired Ethernet state and the higher of CPU and GPU load. Click for details."

    public let title: String
    public let ethernetSymbolName: String
    public let accessibilityValue: String
    public let dominantLoad: DominantLoad

    public init(state: TelemetryState) {
        let dominant = Self.dominant(cpu: state.cpu, gpu: state.gpu.reading)
        dominantLoad = dominant
        title = dominant.title
        ethernetSymbolName = Self.ethernetSymbolName(state.ethernet.aggregateLink)
        accessibilityValue = [
            "Ethernet \(state.ethernet.aggregateLink.accessibilityName)",
            state.cpu.accessibilityDescription(resource: "CPU"),
            state.gpu.reading.accessibilityDescription(resource: "GPU"),
            "showing \(dominant.reading.accessibilityDescription(resource: dominant.resource.fullName).lowercased())",
        ].joined(separator: "; ")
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

    public static func ethernetSymbolName(_ state: PhysicalLinkState) -> String {
        switch state {
        case .connected: "cable.connector"
        case .disconnected: "cable.connector.slash"
        case .unknown: "cable.connector"
        }
    }
}

private extension PhysicalLinkState {
    var accessibilityName: String {
        switch self {
        case .connected: "connected"
        case .disconnected: "disconnected"
        case .unknown: "unknown"
        }
    }
}
