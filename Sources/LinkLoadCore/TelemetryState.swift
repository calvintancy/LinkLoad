public struct SystemLoadSnapshot: Equatable, Sendable {
    public let cpu: LoadReading
    public let cpuCores: [LoadReading]
    public let gpu: GPULoadSnapshot
    public let memory: LoadReading

    public init(
        cpu: LoadReading = .warmingUp,
        cpuCores: [LoadReading] = [],
        gpu: GPULoadSnapshot = .init(reading: .warmingUp),
        memory: LoadReading = .warmingUp
    ) {
        self.cpu = cpu
        self.cpuCores = cpuCores
        self.gpu = gpu
        self.memory = memory
    }
}

public struct TelemetryState: Equatable, Sendable {
    public internal(set) var load: SystemLoadSnapshot
    public var network: NetworkSnapshot

    public var cpu: LoadReading { load.cpu }
    public var cpuCores: [LoadReading] { load.cpuCores }
    public var gpu: GPULoadSnapshot { load.gpu }
    public var memory: LoadReading { load.memory }

    public init(
        cpu: LoadReading = .warmingUp,
        gpu: GPULoadSnapshot = .init(reading: .warmingUp),
        memory: LoadReading = .warmingUp,
        network: NetworkSnapshot = .init()
    ) {
        load = SystemLoadSnapshot(cpu: cpu, gpu: gpu, memory: memory)
        self.network = network
    }

    public init(
        load: SystemLoadSnapshot,
        network: NetworkSnapshot = .init()
    ) {
        self.load = load
        self.network = network
    }
}

public enum TelemetryEvent: Equatable, Sendable {
    case load(SystemLoadSnapshot)
    case networkAdapters(ethernet: [NetworkAdapter], wifi: NetworkAdapter?, primaryInterface: String?)
    case route(RouteState)
}

public enum TelemetryReducer {
    @discardableResult
    public static func reduce(_ state: inout TelemetryState, event: TelemetryEvent) -> Bool {
        let original = state
        switch event {
        case let .load(snapshot):
            state.load = snapshot
        case let .networkAdapters(ethernet, wifi, primaryInterface):
            state.network.ethernet = ethernet
            state.network.wifi = wifi
            state.network.primaryInterface = primaryInterface
        case let .route(route):
            state.network.route = route
        }
        return state != original
    }
}
