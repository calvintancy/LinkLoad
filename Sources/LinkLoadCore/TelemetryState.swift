import Foundation

public struct SystemLoadSnapshot: Equatable, Sendable {
    public let cpu: LoadReading
    public let cpuCores: [LoadReading]
    public let gpu: GPULoadSnapshot
    public let memory: LoadReading
    public let memoryPressure: MemoryPressure
    public let thermalState: ProcessInfo.ThermalState
    public let interfaceCounters: InterfaceCounterSample?

    public init(
        cpu: LoadReading = .warmingUp,
        cpuCores: [LoadReading] = [],
        gpu: GPULoadSnapshot = .init(reading: .warmingUp),
        memory: LoadReading = .warmingUp,
        memoryPressure: MemoryPressure = .unknown,
        thermalState: ProcessInfo.ThermalState = .nominal,
        interfaceCounters: InterfaceCounterSample? = nil
    ) {
        self.cpu = cpu
        self.cpuCores = cpuCores
        self.gpu = gpu
        self.memory = memory
        self.memoryPressure = memoryPressure
        self.thermalState = thermalState
        self.interfaceCounters = interfaceCounters
    }
}

public struct TelemetryState: Equatable, Sendable {
    public internal(set) var load: SystemLoadSnapshot
    public var network: NetworkSnapshot
    /// Speed of the active connection, measured between the last two load samples.
    public internal(set) var throughput: NetworkThroughput = .warmingUp
    public internal(set) var history = LoadHistory()

    public var cpu: LoadReading { load.cpu }
    public var cpuCores: [LoadReading] { load.cpuCores }
    public var gpu: GPULoadSnapshot { load.gpu }
    public var memory: LoadReading { load.memory }
    public var memoryPressure: MemoryPressure { load.memoryPressure }
    /// macOS is slowing the Mac down to cool it.
    public var isSlowingDown: Bool { load.thermalState == .serious || load.thermalState == .critical }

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
            state.throughput = .between(
                state.load.interfaceCounters,
                snapshot.interfaceCounters,
                interface: state.network.activeConnection?.bsdName
            )
            state.load = snapshot
            state.history.append(snapshot)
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
