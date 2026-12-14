import Foundation

/// One process as the app reads it from the process table.
public struct ProcessSample: Equatable, Sendable {
    public let pid: Int32
    /// Microseconds since 1970. With `pid`, it identifies a process, because PIDs are reused.
    public let startTime: UInt64
    public let executablePath: String
    /// User plus system CPU time.
    public let cpuTimeNanoseconds: UInt64
    public let residentBytes: UInt64

    public init(pid: Int32, startTime: UInt64, executablePath: String, cpuTimeNanoseconds: UInt64, residentBytes: UInt64) {
        self.pid = pid
        self.startTime = startTime
        self.executablePath = executablePath
        self.cpuTimeNanoseconds = cpuTimeNanoseconds
        self.residentBytes = residentBytes
    }
}

public enum TopAppsMetric: Equatable, Sendable {
    case cpu
    case memory
}

public struct AppUsage: Equatable, Sendable, Identifiable {
    /// The outermost .app bundle, or the executable for a process outside any app.
    public let path: String
    public let name: String
    public let isApp: Bool
    /// Share of the whole Mac, 0–100. nil until a second sample.
    public let cpuPercent: Double?
    public let residentBytes: UInt64

    public var id: String { path }

    public init(path: String, name: String, isApp: Bool, cpuPercent: Double?, residentBytes: UInt64) {
        self.path = path
        self.name = name
        self.isApp = isApp
        self.cpuPercent = cpuPercent
        self.residentBytes = residentBytes
    }

    public var cpuText: String {
        cpuPercent.map { String(format: "%.1f%%", $0) } ?? "--"
    }

    public var memoryText: String {
        Self.formatMemory(bytes: residentBytes)
    }

    /// Binary units, as Activity Monitor uses: whole MB below 1024 MB after rounding, else GB with one decimal.
    public static func formatMemory(bytes: UInt64) -> String {
        let megabytes = (Double(bytes) / 1_048_576).rounded()
        if megabytes < 1_024 {
            return "\(Int(megabytes)) MB"
        }
        return String(format: "%.1f GB", Double(bytes) / 1_073_741_824)
    }
}

public enum AppAttribution {
    /// The outermost path component ending in ".app", so helper apps inside a bundle count toward it.
    public static func appBundlePath(forExecutable path: String) -> String? {
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        guard let index = components.firstIndex(where: { $0.hasSuffix(".app") }) else { return nil }
        return components[...index].joined(separator: "/")
    }
}

public struct TopAppsCalculator: Sendable {
    private struct ProcessKey: Hashable {
        let pid: Int32
        let startTime: UInt64
    }

    private var previousTimes: [ProcessKey: UInt64] = [:]
    private var previousUptime: UInt64?
    private var previousWallClock: UInt64?

    public init() {}

    /// Every app's usage since the previous sample. CPU is a share of all logical CPUs together.
    /// `wallClockMicroseconds` is when the process table was read, on the clock of `ProcessSample.startTime`.
    public mutating func sample(
        _ processes: [ProcessSample],
        uptimeNanoseconds: UInt64,
        wallClockMicroseconds: UInt64,
        logicalCPUCount: Int,
        excludingPID: Int32
    ) -> [AppUsage] {
        var groups: [String: (bundle: String?, cpu: UInt64, resident: UInt64)] = [:]
        var times: [ProcessKey: UInt64] = [:]

        for process in processes where process.pid != excludingPID {
            let key = ProcessKey(pid: process.pid, startTime: process.startTime)
            times[key] = process.cpuTimeNanoseconds
            let delta: UInt64
            if let previous = previousTimes[key] {
                // A time that went down adds nothing.
                delta = process.cpuTimeNanoseconds >= previous ? process.cpuTimeNanoseconds - previous : 0
            } else if let previousWallClock, process.startTime > previousWallClock {
                // Started since the last sample, so all of its CPU time is new.
                delta = process.cpuTimeNanoseconds
            } else {
                // Running at the last sample but not read then, so how much is new is unknown.
                delta = 0
            }

            let bundle = AppAttribution.appBundlePath(forExecutable: process.executablePath)
            let path = bundle ?? process.executablePath
            var group = groups[path] ?? (bundle, 0, 0)
            group.cpu += delta
            group.resident += process.residentBytes
            groups[path] = group
        }

        var elapsed: UInt64?
        if let previousUptime, uptimeNanoseconds > previousUptime {
            elapsed = uptimeNanoseconds - previousUptime
        }
        previousTimes = times
        previousUptime = uptimeNanoseconds
        previousWallClock = wallClockMicroseconds

        return groups.map { path, group in
            let fileName = String(path.split(separator: "/").last ?? Substring(path))
            return AppUsage(
                path: path,
                name: group.bundle == nil ? fileName : String(fileName.dropLast(".app".count)),
                isApp: group.bundle != nil,
                cpuPercent: elapsed.map { min(100, Double(group.cpu) / (Double($0) * Double(logicalCPUCount)) * 100) },
                residentBytes: group.resident
            )
        }
    }

    /// The top apps by the metric, highest first. Ties go by name.
    public static func top(_ apps: [AppUsage], by metric: TopAppsMetric, limit: Int = 3) -> [AppUsage] {
        let sorted = apps.sorted { a, b in
            switch metric {
            case .cpu:
                // Apps not yet measured go last.
                let left = a.cpuPercent ?? -1
                let right = b.cpuPercent ?? -1
                if left != right { return left > right }
            case .memory:
                if a.residentBytes != b.residentBytes { return a.residentBytes > b.residentBytes }
            }
            return (a.name, a.path) < (b.name, b.path)
        }
        return Array(sorted.prefix(limit))
    }
}
