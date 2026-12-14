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

private func frameChange(_ decision: SnapDecision) -> SnapFrameChange? {
    guard case let .setFrame(change) = decision else { return nil }
    return change
}

let previous = CPUTicks(user: 100, system: 50, idle: 200, nice: 10)
let current = CPUTicks(user: 120, system: 60, idle: 250, nice: 20)
check(
    abs((CPUTicks.utilization(from: previous, to: current) ?? 0) - 44.444_444) < 0.000_1,
    "CPU delta utilization"
)
check(CPUTicks.utilization(from: previous, to: previous) == nil, "CPU zero delta")

var coreCalculator = CPUCoreLoadCalculator()
let idleCore = CPUTicks(user: 0, system: 0, idle: 100, nice: 0)
check(coreCalculator.sample([idleCore, idleCore]) == [.warmingUp, .warmingUp], "CPU per-core warm-up")
check(
    coreCalculator.sample([
        CPUTicks(user: 75, system: 0, idle: 125, nice: 0),
        CPUTicks(user: 0, system: 10, idle: 190, nice: 0),
    ]) == [.available(75), .available(10)],
    "CPU per-core utilization"
)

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
    NetworkSnapshot(ethernet: [
        .init(displayName: "Ethernet", bsdName: "en0", physicalLink: .connected, addresses: [])
    ]).ethernetLink == .connected,
    "Ethernet aggregation"
)
let checkWiFi = NetworkAdapter(kind: .wifi, displayName: "Wi-Fi", bsdName: "en0", physicalLink: .connected, addresses: [])
check(
    StatusPresentation(state: TelemetryState(network: NetworkSnapshot(wifi: checkWiFi))).networkSymbolName == "wifi",
    "Wi-Fi only Mac shows the Wi-Fi icon"
)
check(
    NetworkSnapshot(wifi: checkWiFi, primaryInterface: "utun4").activeConnection?.bsdName == "en0",
    "VPN primary falls back to the physical connection"
)
check(
    NetworkThroughput.between(
        InterfaceCounterSample(uptime: 0, interfaces: ["en0": .init(received: UInt32.max - 999, sent: 0)]),
        InterfaceCounterSample(uptime: 2, interfaces: ["en0": .init(received: 1_000, sent: 0)]),
        interface: "en0"
    ) == .rate(receivedPerSecond: 1_000, sentPerSecond: 0),
    "Speed survives a 32-bit counter wrap"
)
check(NetworkThroughput.rateText(bytesPerSecond: 12_400_000) == "12.4 MB/s", "Speed text uses decimal units")
check(MemoryPressure(level: 2).footnote == "Memory pressure: high", "Pressure level 2 reads as high")
check(TelemetryState(load: SystemLoadSnapshot(thermalState: .serious)).isSlowingDown, "Serious thermal state means slowing down")
check(
    AppAttribution.appBundlePath(
        forExecutable: "/Applications/Google Chrome.app/Contents/Frameworks/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper"
    ) == "/Applications/Google Chrome.app",
    "Helpers count toward the outermost app"
)
var checkTopApps = TopAppsCalculator()
let checkAppPath = "/Applications/A.app/Contents/MacOS/A"
_ = checkTopApps.sample(
    [ProcessSample(pid: 10, startTime: 1, executablePath: checkAppPath, cpuTimeNanoseconds: 0, residentBytes: 0)],
    uptimeNanoseconds: 0, wallClockMicroseconds: 1_000_000, logicalCPUCount: 4, excludingPID: 99
)
let checkShares = checkTopApps.sample(
    [ProcessSample(pid: 10, startTime: 1, executablePath: checkAppPath, cpuTimeNanoseconds: 1_600_000_000, residentBytes: 0)],
    uptimeNanoseconds: 2_000_000_000, wallClockMicroseconds: 3_000_000, logicalCPUCount: 4, excludingPID: 99
)
check(abs((checkShares.first?.cpuPercent ?? 0) - 20) < 0.001, "Top apps CPU is a share of the whole Mac")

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
check(
    TelemetryReducer.reduce(&telemetry, event: .load(load)) && telemetry.history.cpu.count == 2,
    "A repeated load event is still recorded in history"
)
var checkHistory = LoadHistory()
for _ in 0 ..< 151 { checkHistory.append(load) }
check(checkHistory.cpu.count == 150, "History keeps 150 samples")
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

let snapScreen = ScreenGeometry(
    id: ScreenID(rawValue: 1),
    frame: SnapRect<AppKitGlobalSpace>(x: 0, y: 0, width: 1_920, height: 1_080)!,
    visibleFrame: SnapRect<AppKitGlobalSpace>(x: 0, y: 0, width: 1_871, height: 1_050)!
)
let snapLayout = ScreenLayout(screensInNSScreenOrder: [snapScreen])!
let originalWindow = SnapRect<AXGlobalSpace>(x: 240, y: 180, width: 700, height: 500)!
check(
    snapLayout.target(for: .half(.left), relativeToAXWindow: originalWindow)
        == SnapRect<AXGlobalSpace>(x: 0, y: 30, width: 935.5, height: 1_050)!,
    "Odd-width left half preserves fractional points"
)
check(
    snapLayout.target(for: .quarter(.right, .bottom), relativeToAXWindow: originalWindow)
        == SnapRect<AXGlobalSpace>(x: 935.5, y: 555, width: 935.5, height: 525)!,
    "Bottom-right quarter uses the visible frame"
)
let converted = snapLayout.axFrame(fromAppKit: SnapRect<AppKitGlobalSpace>(
    x: -200,
    y: 1_200,
    width: 100,
    height: 50
)!)
check(
    converted == SnapRect<AXGlobalSpace>(x: -200, y: -170, width: 100, height: 50)!
        && snapLayout.appKitFrame(fromAX: converted)
            == SnapRect<AppKitGlobalSpace>(x: -200, y: 1_200, width: 100, height: 50)!,
    "AX and AppKit global conversion round trips"
)
check(
    WindowSnapEngine.decide(
        command: .down,
        currentFrame: originalWindow,
        sessionWindowMatchesFocusedWindow: false,
        session: nil,
        screens: snapLayout
    ) == .noOperation(session: nil, reason: .nothingToRestore),
    "Down without a snap session is a no-op"
)

let leftChange = frameChange(WindowSnapEngine.decide(
    command: .left,
    currentFrame: originalWindow,
    sessionWindowMatchesFocusedWindow: false,
    session: nil,
    screens: snapLayout
))
let leftSession = leftChange.flatMap {
    $0.commit.session(afterVerifiedFrame: $0.target)
}
check(leftSession?.original == originalWindow, "First snap captures the original frame")
let topChange = leftChange.flatMap { left in
    leftSession.flatMap { session in
        frameChange(WindowSnapEngine.decide(
            command: .up,
            currentFrame: left.target,
            sessionWindowMatchesFocusedWindow: true,
            session: session,
            screens: snapLayout
        ))
    }
}
let topSession = topChange.flatMap { $0.commit.session(afterVerifiedFrame: $0.target) }
check(topSession?.placement == .quarter(.left, .top), "Left then Up selects the top-left quarter")
let bottomChange = topChange.flatMap { top in
    topSession.flatMap { session in
        frameChange(WindowSnapEngine.decide(
            command: .down,
            currentFrame: top.target,
            sessionWindowMatchesFocusedWindow: true,
            session: session,
            screens: snapLayout
        ))
    }
}
let bottomSession = bottomChange.flatMap { $0.commit.session(afterVerifiedFrame: $0.target) }
check(
    bottomSession?.placement == .quarter(.left, .bottom),
    "Top quarter then Down selects the bottom quarter"
)
let restoreChange = bottomChange.flatMap { bottom in
    bottomSession.flatMap { session in
        frameChange(WindowSnapEngine.decide(
            command: .down,
            currentFrame: bottom.target,
            sessionWindowMatchesFocusedWindow: true,
            session: session,
            screens: snapLayout
        ))
    }
}
check(
    restoreChange?.target == originalWindow
        && restoreChange?.commit.session(afterVerifiedFrame: originalWindow) == nil,
    "Second Down restores and clears the chain"
)
check(
    WindowSnapEngine.framesMatch(
        originalWindow,
        SnapRect<AXGlobalSpace>(x: 241, y: 181, width: 699, height: 499)!
    ) && !WindowSnapEngine.framesMatch(
        originalWindow,
        SnapRect<AXGlobalSpace>(x: 242, y: 180, width: 700, height: 500)!
    ),
    "Snap frame comparison uses a one-point edge tolerance"
)
let changedVisibleScreen = ScreenGeometry(
    id: ScreenID(rawValue: 1),
    frame: snapScreen.frame,
    visibleFrame: SnapRect<AppKitGlobalSpace>(x: 0, y: 0, width: 1_800, height: 1_050)!
)
check(
    ScreenLayout(screensInNSScreenOrder: [changedVisibleScreen])!.id != snapLayout.id,
    "Visible-frame changes alter exact screen layout identity"
)

let fixedWidthWindow = SnapRect<AXGlobalSpace>(x: 572, y: 166, width: 723, height: 1_050)!
check(
    SnapPlacement.half(.right).frame(
        keepingSizeOf: fixedWidthWindow,
        in: snapLayout.target(for: .half(.right), relativeToAXWindow: fixedWidthWindow)
    ) == SnapRect<AXGlobalSpace>(x: 1_148, y: 30, width: 723, height: 1_050)!
        && SnapPlacement.maximized.frame(
            keepingSizeOf: fixedWidthWindow,
            in: snapLayout.target(for: .maximized, relativeToAXWindow: fixedWidthWindow)
        ) == SnapRect<AXGlobalSpace>(x: 574, y: 30, width: 723, height: 1_050)!,
    "A window that keeps its own size sits against the target's screen edges"
)

if failures.isEmpty {
    print("LinkLoad core checks passed (45 checks)")
} else {
    for failure in failures {
        print("FAIL: \(failure)")
    }
    exit(1)
}
