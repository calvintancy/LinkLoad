import AppKit
import Darwin
import Dispatch
import LinkLoadCore
import UniformTypeIdentifiers

/// The busiest apps, sampled only while the panel is open.
@MainActor
final class TopAppsModel: ObservableObject {
    @Published private(set) var apps: [AppUsage] = []
    @Published var metric: TopAppsMetric = .cpu

    private var sampler: TopAppsSampler?
    /// Changes on every start and stop, so a sample still on its way when the panel closes is dropped.
    private var session = 0
    private var icons: [String: NSImage] = [:]

    func start() {
        guard sampler == nil else { return }
        session += 1
        let session = session
        // A new sampler has a fresh calculator, so CPU warms up again on every open.
        let sampler = TopAppsSampler { [weak self] apps in
            Task { @MainActor [weak self] in
                guard let self, self.session == session else { return }
                self.apps = apps
            }
        }
        self.sampler = sampler
        sampler.start()
    }

    func stop() {
        session += 1
        sampler?.stop()
        sampler = nil
        apps = []
    }

    func icon(for app: AppUsage) -> NSImage {
        if let icon = icons[app.path] {
            return icon
        }
        let icon = app.isApp
            ? NSWorkspace.shared.icon(forFile: app.path)
            : NSWorkspace.shared.icon(for: .unixExecutable)
        icons[app.path] = icon
        return icon
    }
}

/// Reads the signed-in user's processes every 2 seconds on a utility queue.
private final class TopAppsSampler: @unchecked Sendable {
    private struct ProcessKey: Hashable {
        let pid: Int32
        let startTime: UInt64
    }

    private let queue = DispatchQueue(label: "app.linkload.top-apps", qos: .utility)
    private let deliver: @Sendable ([AppUsage]) -> Void
    private var timer: DispatchSourceTimer?
    private var calculator = TopAppsCalculator()
    /// Executable paths of live processes. A path never changes for a given PID and start time.
    private var paths: [ProcessKey: String] = [:]
    private let timebase: mach_timebase_info_data_t

    init(deliver: @escaping @Sendable ([AppUsage]) -> Void) {
        self.deliver = deliver
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        self.timebase = timebase
    }

    func start() {
        queue.async { [self] in
            guard timer == nil else { return }
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + .seconds(2), repeating: .seconds(2), leeway: .milliseconds(500))
            timer.setEventHandler { [weak self] in
                self?.sample()
            }
            self.timer = timer
            sample()
            timer.resume()
        }
    }

    func stop() {
        queue.async { [self] in
            timer?.cancel()
            timer = nil
        }
    }

    private func sample() {
        // On the clock of each process's start time, read before the table.
        let wallClock = UInt64(Date().timeIntervalSince1970 * 1_000_000)
        let processes = readProcesses()
        deliver(calculator.sample(
            processes,
            uptimeNanoseconds: DispatchTime.now().uptimeNanoseconds,
            wallClockMicroseconds: wallClock,
            logicalCPUCount: ProcessInfo.processInfo.activeProcessorCount,
            excludingPID: getpid()
        ))
    }

    private func readProcesses() -> [ProcessSample] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0 else { return [] }
        // Room for processes started between the two calls.
        var table = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride + 32)
        size = table.count * MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, 3, &table, &size, nil, 0) == 0 else { return [] }

        let uid = getuid()
        let infoSize = Int32(MemoryLayout<proc_taskinfo>.size)
        var samples: [ProcessSample] = []
        var livePaths: [ProcessKey: String] = [:]
        for entry in table.prefix(size / MemoryLayout<kinfo_proc>.stride) where entry.kp_eproc.e_ucred.cr_uid == uid {
            let pid = entry.kp_proc.p_pid
            let started = entry.kp_proc.p_un.__p_starttime
            let key = ProcessKey(pid: pid, startTime: UInt64(started.tv_sec) * 1_000_000 + UInt64(started.tv_usec))
            guard let path = paths[key] ?? Self.executablePath(of: pid) else { continue }
            livePaths[key] = path

            var info = proc_taskinfo()
            guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, infoSize) == infoSize else { continue }
            // CPU times are Mach ticks.
            let ticks = info.pti_total_user + info.pti_total_system
            samples.append(ProcessSample(
                pid: pid,
                startTime: key.startTime,
                executablePath: path,
                cpuTimeNanoseconds: ticks * UInt64(timebase.numer) / UInt64(timebase.denom),
                residentBytes: info.pti_resident_size
            ))
        }
        paths = livePaths
        return samples
    }

    private static func executablePath(of pid: Int32) -> String? {
        var buffer = [UInt8](repeating: 0, count: 4096)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(decoding: buffer.prefix(Int(length)), as: UTF8.self)
    }
}
