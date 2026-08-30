import Foundation

private var failures: [String] = []

private func check(_ condition: @autoclosure () -> Bool, _ name: String) {
    if !condition() {
        failures.append(name)
    }
}

private func validatesAtomicWrite(_ configuration: LaunchAgentConfiguration) -> Bool {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("LinkLoadLaunchAgentCheck-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    do {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fileURL = directory.appendingPathComponent("app.linkload.LinkLoad.plist")
        try configuration.writeAtomically(to: fileURL)
        return configuration.inspect(propertyListData: try Data(contentsOf: fileURL)) == .current
    } catch {
        return false
    }
}

let previous = CPUTicks(user: 100, system: 50, idle: 200, nice: 10)
let current = CPUTicks(user: 120, system: 60, idle: 250, nice: 20)
check(
    abs((CPUTicks.utilization(from: previous, to: current) ?? 0) - 44.444_444) < 0.000_1,
    "CPU delta utilization"
)
check(CPUTicks.utilization(from: previous, to: previous) == nil, "CPU zero delta")

let memory = PhysicalMemoryOccupancy.reading(
    wiredPages: 10,
    inactivePages: 20,
    activePages: 30,
    compressorPages: 5,
    pageSizeBytes: 4_096,
    physicalMemoryBytes: 409_600
)
check(memory == .available(65), "RAM top-style occupancy")
check(
    PhysicalMemoryOccupancy.reading(
        wiredPages: 1,
        inactivePages: 1,
        activePages: 0,
        compressorPages: 0,
        pageSizeBytes: 1,
        physicalMemoryBytes: 3
    ) == .available(67),
    "RAM occupancy rounding"
)
check(
    PhysicalMemoryOccupancy.reading(
        wiredPages: 0,
        inactivePages: 0,
        activePages: 0,
        compressorPages: 0,
        pageSizeBytes: 4_096,
        physicalMemoryBytes: 409_600
    ) == .available(0),
    "Measured zero RAM remains available"
)
check(
    PhysicalMemoryOccupancy.reading(
        wiredPages: 1,
        inactivePages: 0,
        activePages: 0,
        compressorPages: 0,
        pageSizeBytes: 0,
        physicalMemoryBytes: 1
    ) == .unavailable
        && PhysicalMemoryOccupancy.reading(
            wiredPages: 1,
            inactivePages: 0,
            activePages: 0,
            compressorPages: 0,
            pageSizeBytes: 1,
            physicalMemoryBytes: 0
        ) == .unavailable,
    "Invalid RAM sizes are unavailable"
)
check(
    PhysicalMemoryOccupancy.reading(
        wiredPages: UInt64.max,
        inactivePages: 1,
        activePages: 0,
        compressorPages: 0,
        pageSizeBytes: 1,
        physicalMemoryBytes: 1
    ) == .unavailable
        && PhysicalMemoryOccupancy.reading(
            wiredPages: UInt64.max,
            inactivePages: 0,
            activePages: 0,
            compressorPages: 0,
            pageSizeBytes: 2,
            physicalMemoryBytes: 1
        ) == .unavailable,
    "RAM arithmetic overflow is unavailable"
)
check(
    PhysicalMemoryOccupancy.reading(
        wiredPages: UInt64.max,
        inactivePages: 0,
        activePages: 0,
        compressorPages: 0,
        pageSizeBytes: 1,
        physicalMemoryBytes: 1
    ) == .available(100),
    "Over-capacity RAM clamps safely"
)
check(
    StatusPresentation.dominant(cpu: .available(72), gpu: .available(72)).resource == .cpu,
    "CPU wins equal tie"
)
check(
    StatusPresentation.dominant(cpu: .available(72), gpu: .available(84)).resource == .gpu,
    "GPU wins when higher"
)
check(
    StatusPresentation.dominant(cpu: .available(3), gpu: .unavailable).reading == .available(3),
    "Unavailable GPU is not zero"
)
check(
    GPUPerformanceParser.percentage(from: [
        "Renderer Utilization %": 24,
        "Tiler Utilization %": 37,
    ]) == 37,
    "GPU fallback parsing"
)
check(
    EthernetSnapshot(adapters: [
        .init(displayName: "Ethernet", bsdName: "en0", physicalLink: .connected, addresses: [])
    ]).aggregateLink == .connected,
    "Ethernet aggregation"
)

let load = SystemLoadSnapshot(
    cpu: .available(41),
    gpu: .init(reading: .available(63), matchedDevices: 2, reportingDevices: 1),
    memory: memory
)
var telemetry = TelemetryState(
    cpu: .available(10),
    gpu: .init(reading: .available(20)),
    memory: .available(30)
)
check(TelemetryReducer.reduce(&telemetry, event: .load(load)), "Atomic load event changes state")
check(telemetry.load == load, "Atomic load event updates CPU, GPU, and RAM together")
check(telemetry.memory == memory, "RAM state projection")
check(!TelemetryReducer.reduce(&telemetry, event: .load(load)), "Atomic load event is idempotent")
check(
    StatusPresentation(state: TelemetryState(
        cpu: .available(10),
        gpu: .init(reading: .available(20)),
        memory: .available(100)
    )).title == "G 20%",
    "RAM never becomes the menu title"
)

let launchAgent = LaunchAgentConfiguration(
    executablePath: "/Applications/LinkLoad.app/Contents/MacOS/LinkLoad"
)
let launchAgentData = (try? launchAgent.propertyListData()) ?? Data()
let launchAgentPlist = (try? PropertyListSerialization.propertyList(
    from: launchAgentData,
    options: [],
    format: nil
)) as? [String: Any]
check(launchAgent.inspect(propertyListData: launchAgentData) == .current, "LaunchAgent plist round trip")
check(
    launchAgentPlist?["Label"] as? String == LaunchAgentConfiguration.label
        && launchAgentPlist?["ProgramArguments"] as? [String] == [launchAgent.executablePath]
        && launchAgentPlist?["RunAtLoad"] as? Bool == true
        && launchAgentPlist?["ProcessType"] as? String == "Interactive"
        && launchAgentPlist?["AssociatedBundleIdentifiers"] as? [String]
            == [LaunchAgentConfiguration.label],
    "LaunchAgent required keys"
)
check(
    launchAgentPlist?["KeepAlive"] == nil && launchAgentPlist?["LegacyTimers"] == nil,
    "LaunchAgent omits energy-expensive scheduling keys"
)
let oldLaunchAgentData = (try? LaunchAgentConfiguration(
    executablePath: "/Applications/Old LinkLoad.app/Contents/MacOS/LinkLoad"
).propertyListData()) ?? Data()
check(
    launchAgent.inspect(propertyListData: oldLaunchAgentData)
        == .executableMismatch("/Applications/Old LinkLoad.app/Contents/MacOS/LinkLoad"),
    "LaunchAgent detects moved app"
)
check(validatesAtomicWrite(launchAgent), "LaunchAgent atomic temporary-file write")

if failures.isEmpty {
    print("LinkLoad core checks passed (23 checks)")
} else {
    for failure in failures {
        print("FAIL: \(failure)")
    }
    exit(1)
}
