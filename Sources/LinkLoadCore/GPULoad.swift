import Foundation

public enum GPUPerformanceParser {
    public static let primaryKey = "Device Utilization %"
    public static let fallbackKeys = [
        "Renderer Utilization %",
        "Tiler Utilization %",
    ]

    public static func percentage(from statistics: [String: Any]) -> Int? {
        if let primary = validPercentage(statistics[primaryKey]) {
            return Int(primary.rounded())
        }

        let fallbacks = fallbackKeys.compactMap { validPercentage(statistics[$0]) }
        guard let maximum = fallbacks.max() else { return nil }
        return Int(maximum.rounded())
    }

    private static func validPercentage(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber else { return nil }
        let percentage = number.doubleValue
        guard percentage.isFinite, (0 ... 100).contains(percentage) else { return nil }
        return percentage
    }
}

public struct GPULoadSnapshot: Equatable, Sendable {
    public let reading: LoadReading
    public let matchedDevices: Int
    public let reportingDevices: Int

    public init(
        reading: LoadReading,
        matchedDevices: Int = 0,
        reportingDevices: Int = 0
    ) {
        self.reading = reading
        self.matchedDevices = matchedDevices
        self.reportingDevices = reportingDevices
    }

    public var coverageDescription: String {
        guard matchedDevices > 0 else { return "No supported accelerator data" }
        guard reportingDevices > 0 else { return "Accelerator data unavailable" }
        return "\(reportingDevices) of \(matchedDevices) accelerator\(matchedDevices == 1 ? "" : "s") reporting"
    }
}
