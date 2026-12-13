public struct CPUTicks: Equatable, Sendable {
    public let user: UInt64
    public let system: UInt64
    public let idle: UInt64
    public let nice: UInt64

    public init(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64) {
        self.user = user
        self.system = system
        self.idle = idle
        self.nice = nice
    }

    public static func utilization(from previous: CPUTicks, to current: CPUTicks) -> Double? {
        guard current.user >= previous.user,
              current.system >= previous.system,
              current.idle >= previous.idle,
              current.nice >= previous.nice
        else {
            return nil
        }

        let user = current.user - previous.user
        let system = current.system - previous.system
        let idle = current.idle - previous.idle
        let nice = current.nice - previous.nice

        let (busyPart, busyOverflow) = user.addingReportingOverflow(system)
        let (busy, niceOverflow) = busyPart.addingReportingOverflow(nice)
        let (total, totalOverflow) = busy.addingReportingOverflow(idle)
        guard !busyOverflow, !niceOverflow, !totalOverflow, total > 0 else {
            return nil
        }

        return Double(busy) * 100 / Double(total)
    }
}

public struct CPULoadCalculator: Sendable {
    private var previous: CPUTicks?

    public init() {}

    public mutating func sample(_ ticks: CPUTicks) -> LoadReading {
        defer { previous = ticks }
        guard let previous else { return .warmingUp }
        guard let utilization = CPUTicks.utilization(from: previous, to: ticks) else {
            return .warmingUp
        }
        return .percentage(utilization)
    }
}

public struct CPUCoreLoadCalculator: Sendable {
    private var previous: [CPUTicks] = []

    public init() {}

    /// Load of each core since the previous sample, in the order macOS numbers the cores.
    public mutating func sample(_ cores: [CPUTicks]) -> [LoadReading] {
        defer { previous = cores }
        guard previous.count == cores.count else {
            return Array(repeating: .warmingUp, count: cores.count)
        }
        return zip(previous, cores).map { previous, current in
            CPUTicks.utilization(from: previous, to: current).map(LoadReading.percentage) ?? .warmingUp
        }
    }
}
