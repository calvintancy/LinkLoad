public struct SystemLoadSnapshot: Equatable, Sendable {
    public let cpu: LoadReading
    public let gpu: GPULoadSnapshot

    public init(
        cpu: LoadReading = .warmingUp,
        gpu: GPULoadSnapshot = .init(reading: .warmingUp)
    ) {
        self.cpu = cpu
        self.gpu = gpu
    }
}

public struct TelemetryState: Equatable, Sendable {
    public internal(set) var load: SystemLoadSnapshot
    public var ethernet: EthernetSnapshot

    public var cpu: LoadReading { load.cpu }
    public var gpu: GPULoadSnapshot { load.gpu }

    public init(
        cpu: LoadReading = .warmingUp,
        gpu: GPULoadSnapshot = .init(reading: .warmingUp),
        ethernet: EthernetSnapshot = .init()
    ) {
        load = SystemLoadSnapshot(cpu: cpu, gpu: gpu)
        self.ethernet = ethernet
    }

    public init(
        load: SystemLoadSnapshot,
        ethernet: EthernetSnapshot = .init()
    ) {
        self.load = load
        self.ethernet = ethernet
    }
}

public enum TelemetryEvent: Equatable, Sendable {
    case load(SystemLoadSnapshot)
    case ethernetAdapters([EthernetAdapter])
    case wiredRoute(WiredRouteState)
}

public enum TelemetryReducer {
    @discardableResult
    public static func reduce(_ state: inout TelemetryState, event: TelemetryEvent) -> Bool {
        let original = state
        switch event {
        case let .load(snapshot):
            state.load = snapshot
        case let .ethernetAdapters(adapters):
            state.ethernet = EthernetSnapshot(adapters: adapters, route: state.ethernet.route)
        case let .wiredRoute(route):
            state.ethernet = EthernetSnapshot(adapters: state.ethernet.adapters, route: route)
        }
        return state != original
    }
}
