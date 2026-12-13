/// macOS memory pressure, from the `kern.memorystatus_vm_pressure_level` sysctl.
public enum MemoryPressure: Equatable, Sendable {
    case normal
    case warning
    case critical
    case unknown

    /// The kernel reports 1 for normal, 2 for warning and 4 for critical.
    public init(level: Int32) {
        switch level {
        case 1: self = .normal
        case 2: self = .warning
        case 4: self = .critical
        default: self = .unknown
        }
    }

    public var footnote: String? {
        switch self {
        case .normal: "Memory pressure: normal"
        case .warning: "Memory pressure: high"
        case .critical: "Memory pressure: critical"
        case .unknown: nil
        }
    }
}
