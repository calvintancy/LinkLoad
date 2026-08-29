#!/usr/bin/env swift

import Darwin
import Foundation

struct ProcessUsage {
    let cpuNanoseconds: UInt64
    let packageIdleWakeups: UInt64
    let interruptWakeups: UInt64
    let instructions: UInt64
    let cycles: UInt64
    let energyNanojoules: UInt64
    let physicalFootprintBytes: UInt64

    init(_ info: rusage_info_v6) {
        cpuNanoseconds = info.ri_user_time + info.ri_system_time
        packageIdleWakeups = info.ri_pkg_idle_wkups
        interruptWakeups = info.ri_interrupt_wkups
        instructions = info.ri_instructions
        cycles = info.ri_cycles
        energyNanojoules = info.ri_energy_nj
        physicalFootprintBytes = info.ri_phys_footprint
    }
}

func usage(for processID: pid_t) throws -> ProcessUsage {
    var info = rusage_info_v6()
    let result = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
            proc_pid_rusage(processID, RUSAGE_INFO_V6, $0)
        }
    }
    guard result == 0 else {
        throw NSError(
            domain: NSPOSIXErrorDomain,
            code: Int(errno),
            userInfo: [NSLocalizedDescriptionKey: String(cString: strerror(errno))]
        )
    }
    return ProcessUsage(info)
}

func delta(_ end: UInt64, _ start: UInt64) -> UInt64 {
    end >= start ? end - start : 0
}

guard CommandLine.arguments.count == 2 || CommandLine.arguments.count == 3,
      let processID = Int32(CommandLine.arguments[1]),
      processID > 0 else {
    FileHandle.standardError.write(
        Data("usage: swift Scripts/measure-energy.swift <pid> [seconds]\n".utf8)
    )
    exit(64)
}

let duration = CommandLine.arguments.count == 3
    ? Double(CommandLine.arguments[2])
    : 20
guard let duration, duration > 0 else {
    FileHandle.standardError.write(Data("seconds must be greater than zero\n".utf8))
    exit(64)
}

do {
    let startTime = ContinuousClock.now
    let start = try usage(for: processID)
    Thread.sleep(forTimeInterval: duration)
    let end = try usage(for: processID)
    let elapsed = startTime.duration(to: .now)
    let elapsedSeconds = Double(elapsed.components.seconds)
        + Double(elapsed.components.attoseconds) / 1_000_000_000_000_000_000
    let cpuNanoseconds = delta(end.cpuNanoseconds, start.cpuNanoseconds)
    let cpuPercent = Double(cpuNanoseconds) / (elapsedSeconds * 1_000_000_000) * 100

    print("duration_s,cpu_ms,cpu_percent_one_core,package_idle_wakeups,interrupt_wakeups,instructions,cycles,energy_mj,physical_footprint_mb")
    print([
        String(format: "%.3f", elapsedSeconds),
        String(format: "%.3f", Double(cpuNanoseconds) / 1_000_000),
        String(format: "%.3f", cpuPercent),
        String(delta(end.packageIdleWakeups, start.packageIdleWakeups)),
        String(delta(end.interruptWakeups, start.interruptWakeups)),
        String(delta(end.instructions, start.instructions)),
        String(delta(end.cycles, start.cycles)),
        String(format: "%.3f", Double(delta(end.energyNanojoules, start.energyNanojoules)) / 1_000_000),
        String(format: "%.3f", Double(end.physicalFootprintBytes) / 1_048_576),
    ].joined(separator: ","))
} catch {
    FileHandle.standardError.write(Data("measurement failed: \(error.localizedDescription)\n".utf8))
    exit(1)
}
