import Foundation

/// An interface's byte counters as `getifaddrs` reports them. They are 32-bit, so they wrap.
public struct InterfaceByteCounters: Equatable, Sendable {
    public let received: UInt32
    public let sent: UInt32

    public init(received: UInt32, sent: UInt32) {
        self.received = received
        self.sent = sent
    }
}

/// Every interface's counters at one moment. Keeping all of them means a change of active
/// connection needs no warm-up.
public struct InterfaceCounterSample: Equatable, Sendable {
    /// Seconds since boot.
    public let uptime: TimeInterval
    public let interfaces: [String: InterfaceByteCounters]

    public init(uptime: TimeInterval, interfaces: [String: InterfaceByteCounters]) {
        self.uptime = uptime
        self.interfaces = interfaces
    }
}

public enum NetworkThroughput: Equatable, Sendable {
    case warmingUp
    case unavailable
    /// Bytes per second.
    case rate(receivedPerSecond: UInt64, sentPerSecond: UInt64)

    public static func between(
        _ previous: InterfaceCounterSample?,
        _ current: InterfaceCounterSample?,
        interface: String?
    ) -> NetworkThroughput {
        guard let interface, let current, let now = current.interfaces[interface] else {
            return .unavailable
        }
        guard let previous, let before = previous.interfaces[interface] else {
            return .warmingUp
        }
        let elapsed = current.uptime - previous.uptime
        guard elapsed > 0 else { return .warmingUp }

        // Wrapping subtraction handles one wrap of a 32-bit counter between samples.
        func perSecond(_ delta: UInt32) -> UInt64 {
            UInt64((Double(delta) / elapsed).rounded())
        }
        return .rate(
            receivedPerSecond: perSecond(now.received &- before.received),
            sentPerSecond: perSecond(now.sent &- before.sent)
        )
    }

    public var text: String? {
        switch self {
        case .warmingUp:
            "↓ -- ↑ --"
        case .unavailable:
            nil
        case let .rate(received, sent):
            "↓ \(Self.rateText(bytesPerSecond: received)) ↑ \(Self.rateText(bytesPerSecond: sent))"
        }
    }

    /// Decimal units, in the smallest unit whose rounded value stays below 1000.
    public static func rateText(bytesPerSecond: UInt64) -> String {
        guard bytesPerSecond >= 1_000 else { return "\(bytesPerSecond) B/s" }
        let bytes = Double(bytesPerSecond)
        let kilobytes = (bytes / 1e3).rounded()
        if kilobytes < 1_000 {
            return "\(Int(kilobytes)) KB/s"
        }
        let megabytes = (bytes / 1e5).rounded() / 10
        if megabytes < 1_000 {
            return String(format: "%.1f MB/s", megabytes)
        }
        return String(format: "%.1f GB/s", (bytes / 1e8).rounded() / 10)
    }
}
