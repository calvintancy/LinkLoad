public struct TelemetryState: Equatable, Sendable {
    public var cpu: LoadReading
    public var gpu: GPULoadSnapshot
    public var ethernet: EthernetSnapshot

    public init(
        cpu: LoadReading = .warmingUp,
        gpu: GPULoadSnapshot = .init(reading: .warmingUp),
        ethernet: EthernetSnapshot = .init()
    ) {
        self.cpu = cpu
        self.gpu = gpu
        self.ethernet = ethernet
    }
}

public enum TelemetryEvent: Equatable, Sendable {
    case cpu(LoadReading)
    case gpu(GPULoadSnapshot)
    case ethernetAdapters([EthernetAdapter])
    case wiredRoute(WiredRouteState)
}

public enum TelemetryReducer {
    @discardableResult
    public static func reduce(_ state: inout TelemetryState, event: TelemetryEvent) -> Bool {
        let original = state
        switch event {
        case let .cpu(reading):
            state.cpu = reading
        case let .gpu(snapshot):
            state.gpu = snapshot
        case let .ethernetAdapters(adapters):
            state.ethernet = EthernetSnapshot(adapters: adapters, route: state.ethernet.route)
        case let .wiredRoute(route):
            state.ethernet = EthernetSnapshot(adapters: state.ethernet.adapters, route: route)
        }
        return state != original
    }
}
