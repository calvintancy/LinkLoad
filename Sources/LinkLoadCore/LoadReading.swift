import Foundation

public enum LoadReading: Equatable, Sendable {
    case warmingUp
    case unavailable
    case available(Int)

    public static func percentage(_ value: Double) -> LoadReading {
        guard value.isFinite else { return .unavailable }
        let clamped = min(100, max(0, value))
        return .available(Int(clamped.rounded()))
    }

    public var percentage: Int? {
        guard case let .available(value) = self else { return nil }
        return value
    }

    public var shortValue: String {
        switch self {
        case .warmingUp:
            return "--%"
        case .unavailable:
            return "N/A"
        case let .available(value):
            return "\(value)%"
        }
    }

    public func accessibilityDescription(resource: String) -> String {
        switch self {
        case .warmingUp:
            return "\(resource) warming up"
        case .unavailable:
            return "\(resource) unavailable"
        case let .available(value):
            return "\(resource) \(value) percent"
        }
    }
}

public enum LoadResource: String, Equatable, Sendable {
    case cpu = "C"
    case gpu = "G"

    public var fullName: String {
        switch self {
        case .cpu: "CPU"
        case .gpu: "GPU"
        }
    }
}

public struct DominantLoad: Equatable, Sendable {
    public let resource: LoadResource
    public let reading: LoadReading

    public init(resource: LoadResource, reading: LoadReading) {
        self.resource = resource
        self.reading = reading
    }

    public var title: String {
        "\(resource.rawValue) \(reading.shortValue)"
    }
}
