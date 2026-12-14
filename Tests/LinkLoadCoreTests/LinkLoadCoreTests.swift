import XCTest
@testable import LinkLoadCore

final class CPULoadTests: XCTestCase {
    func testComputesUtilizationFromTickDeltas() throws {
        let previous = CPUTicks(user: 100, system: 50, idle: 200, nice: 10)
        let current = CPUTicks(user: 120, system: 60, idle: 250, nice: 20)
        let utilization = try XCTUnwrap(CPUTicks.utilization(from: previous, to: current))
        XCTAssertEqual(utilization, 44.444_444, accuracy: 0.000_1)
    }

    func testRejectsZeroTotalAndCounterReset() {
        let ticks = CPUTicks(user: 10, system: 10, idle: 10, nice: 10)
        XCTAssertNil(CPUTicks.utilization(from: ticks, to: ticks))
        XCTAssertNil(CPUTicks.utilization(
            from: ticks,
            to: CPUTicks(user: 9, system: 10, idle: 10, nice: 10)
        ))
    }

    func testRoundsAndRecoversAfterReset() {
        var calculator = CPULoadCalculator()
        XCTAssertEqual(
            calculator.sample(.init(user: 100, system: 100, idle: 100, nice: 0)),
            .warmingUp
        )
        XCTAssertEqual(
            calculator.sample(.init(user: 2, system: 2, idle: 2, nice: 0)),
            .warmingUp
        )
        XCTAssertEqual(
            calculator.sample(.init(user: 3, system: 3, idle: 4, nice: 0)),
            .available(50)
        )
    }

    func testReportsEachCoreAndWarmsUpWhenCoreCountChanges() {
        var calculator = CPUCoreLoadCalculator()
        let idle = CPUTicks(user: 0, system: 0, idle: 100, nice: 0)
        XCTAssertEqual(calculator.sample([idle, idle]), [.warmingUp, .warmingUp])
        let busy = [
            CPUTicks(user: 75, system: 0, idle: 125, nice: 0),
            CPUTicks(user: 0, system: 10, idle: 190, nice: 0),
        ]
        XCTAssertEqual(calculator.sample(busy), [.available(75), .available(10)])
        XCTAssertEqual(calculator.sample([idle]), [.warmingUp])
    }
}

final class GPUPerformanceParserTests: XCTestCase {
    func testPrimaryValueAndRounding() {
        XCTAssertEqual(
            GPUPerformanceParser.percentage(from: ["Device Utilization %": 83.6]),
            84
        )
    }

    func testMissingMalformedAndOutOfRangeValues() {
        XCTAssertNil(GPUPerformanceParser.percentage(from: [:]))
        XCTAssertNil(GPUPerformanceParser.percentage(from: ["Device Utilization %": "busy"]))
        XCTAssertNil(GPUPerformanceParser.percentage(from: ["Device Utilization %": -1]))
        XCTAssertNil(GPUPerformanceParser.percentage(from: ["Device Utilization %": 101]))
    }

    func testUsesBusiestFallbackButPrefersPrimary() {
        XCTAssertEqual(GPUPerformanceParser.percentage(from: [
            "Renderer Utilization %": 24,
            "Tiler Utilization %": 37,
        ]), 37)
        XCTAssertEqual(GPUPerformanceParser.percentage(from: [
            "Device Utilization %": 20,
            "Renderer Utilization %": 90,
        ]), 20)
    }
}

final class PhysicalMemoryOccupancyTests: XCTestCase {
    func testUsesTopFormulaAndRounds() {
        XCTAssertEqual(
            PhysicalMemoryOccupancy.reading(
                wiredPages: 10,
                inactivePages: 20,
                activePages: 30,
                compressorPages: 5,
                pageSizeBytes: 4_096,
                physicalMemoryBytes: 409_600
            ),
            .available(65)
        )
        XCTAssertEqual(
            PhysicalMemoryOccupancy.reading(
                wiredPages: 1,
                inactivePages: 1,
                activePages: 0,
                compressorPages: 0,
                pageSizeBytes: 1,
                physicalMemoryBytes: 3
            ),
            .available(67)
        )
    }

    func testZeroOccupancyIsAvailableButInvalidSizesAreNot() {
        XCTAssertEqual(
            PhysicalMemoryOccupancy.reading(
                wiredPages: 0,
                inactivePages: 0,
                activePages: 0,
                compressorPages: 0,
                pageSizeBytes: 4_096,
                physicalMemoryBytes: 409_600
            ),
            .available(0)
        )
        XCTAssertEqual(
            PhysicalMemoryOccupancy.reading(
                wiredPages: 1,
                inactivePages: 0,
                activePages: 0,
                compressorPages: 0,
                pageSizeBytes: 0,
                physicalMemoryBytes: 1
            ),
            .unavailable
        )
        XCTAssertEqual(
            PhysicalMemoryOccupancy.reading(
                wiredPages: 1,
                inactivePages: 0,
                activePages: 0,
                compressorPages: 0,
                pageSizeBytes: 1,
                physicalMemoryBytes: 0
            ),
            .unavailable
        )
    }

    func testCheckedArithmeticAndOverCapacityClamping() {
        XCTAssertEqual(
            PhysicalMemoryOccupancy.reading(
                wiredPages: UInt64.max,
                inactivePages: 1,
                activePages: 0,
                compressorPages: 0,
                pageSizeBytes: 1,
                physicalMemoryBytes: 1
            ),
            .unavailable
        )
        XCTAssertEqual(
            PhysicalMemoryOccupancy.reading(
                wiredPages: UInt64.max,
                inactivePages: 0,
                activePages: 0,
                compressorPages: 0,
                pageSizeBytes: 2,
                physicalMemoryBytes: 1
            ),
            .unavailable
        )
        XCTAssertEqual(
            PhysicalMemoryOccupancy.reading(
                wiredPages: UInt64.max,
                inactivePages: 0,
                activePages: 0,
                compressorPages: 0,
                pageSizeBytes: 1,
                physicalMemoryBytes: 1
            ),
            .available(100)
        )
    }
}

final class NetworkReducerTests: XCTestCase {
    func testAggregateAndPrimaryAdapter() {
        let connected = NetworkAdapter(
            displayName: "Ethernet",
            bsdName: "en0",
            physicalLink: .connected,
            addresses: []
        )
        let unknown = NetworkAdapter(
            displayName: "Dock",
            bsdName: "en5",
            physicalLink: .unknown,
            addresses: []
        )
        let disconnected = NetworkAdapter(
            displayName: "Adapter",
            bsdName: "en6",
            physicalLink: .disconnected,
            addresses: []
        )

        XCTAssertEqual(NetworkSnapshot().ethernetLink, .unknown)
        XCTAssertEqual(NetworkSnapshot(ethernet: [disconnected]).ethernetLink, .disconnected)
        XCTAssertEqual(NetworkSnapshot(ethernet: [disconnected, unknown]).ethernetLink, .unknown)
        XCTAssertEqual(
            NetworkSnapshot(ethernet: [disconnected, connected, unknown]).ethernetLink,
            .connected
        )
        XCTAssertEqual(
            NetworkSnapshot(ethernet: [disconnected, connected]).primaryEthernet,
            connected
        )
    }

    func testReducerOrderAndIdempotence() {
        let adapters = [NetworkAdapter(
            displayName: "Ethernet",
            bsdName: "en0",
            physicalLink: .connected,
            addresses: ["192.0.2.1"]
        )]
        var first = TelemetryState()
        XCTAssertTrue(TelemetryReducer.reduce(&first, event: .networkAdapters(ethernet: adapters, wifi: nil, primaryInterface: nil)))
        XCTAssertTrue(TelemetryReducer.reduce(&first, event: .route(.reachable)))
        XCTAssertFalse(TelemetryReducer.reduce(&first, event: .route(.reachable)))

        var second = TelemetryState()
        TelemetryReducer.reduce(&second, event: .route(.reachable))
        TelemetryReducer.reduce(&second, event: .networkAdapters(ethernet: adapters, wifi: nil, primaryInterface: nil))
        XCTAssertEqual(first, second)
    }
}

final class NetworkSnapshotTests: XCTestCase {
    func testActiveConnectionFollowsPrimaryInterface() {
        let ethernet = adapter("en5", .ethernet, .connected), wifi = adapter("en0", .wifi, .connected)
        XCTAssertEqual(NetworkSnapshot(ethernet: [ethernet], wifi: wifi, primaryInterface: "en0").activeConnection, wifi)
        XCTAssertEqual(NetworkSnapshot(ethernet: [ethernet], wifi: wifi, primaryInterface: "en5").activeConnection, ethernet)
    }

    func testActiveConnectionFallsBackWhenPrimaryIsAnotherInterface() {
        let unplugged = adapter("en5", .ethernet, .disconnected), plugged = adapter("en5", .ethernet, .connected)
        let wifi = adapter("en0", .wifi, .connected)
        XCTAssertEqual(NetworkSnapshot(ethernet: [unplugged], wifi: wifi, primaryInterface: "utun4").activeConnection, wifi)
        XCTAssertEqual(NetworkSnapshot(ethernet: [plugged], wifi: wifi, primaryInterface: "utun4").activeConnection, plugged)
        XCTAssertNil(NetworkSnapshot(ethernet: [unplugged], wifi: adapter("en0", .wifi, .disconnected)).activeConnection)
    }

    func testThunderboltNamedEthernetIsListedWhenItIsThePrimaryInterface() {
        XCTAssertFalse(NetworkAdapter.isListedEthernet(displayName: "Thunderbolt 1", bsdName: "en1", primaryInterface: "en0"))
        XCTAssertTrue(NetworkAdapter.isListedEthernet(displayName: "Thunderbolt Ethernet Slot 1", bsdName: "en7", primaryInterface: "en7"))
        XCTAssertTrue(NetworkAdapter.isListedEthernet(displayName: "USB 10/100/1000 LAN", bsdName: "en5", primaryInterface: nil))
    }

    func testMenuIconAndConnectionDescription() {
        let cases: [(NetworkSnapshot, String, String)] = [
            (NetworkSnapshot(ethernet: [adapter("en5", .ethernet, .connected)], wifi: adapter("en0", .wifi, .connected)),
             "cable.connector", "Ethernet connected"),
            (NetworkSnapshot(ethernet: [adapter("en5", .ethernet, .disconnected)], wifi: adapter("en0", .wifi, .connected)),
             "wifi", "Wi-Fi connected"),
            (NetworkSnapshot(wifi: adapter("en0", .wifi, .disconnected)), "wifi.slash", "Not connected"),
            (NetworkSnapshot(), "cable.connector.slash", "Not connected"),
        ]
        for (network, symbol, description) in cases {
            let presentation = StatusPresentation(state: TelemetryState(network: network))
            XCTAssertEqual(presentation.networkSymbolName, symbol)
            XCTAssertEqual(presentation.connectionDescription, description)
        }
    }

    private func adapter(_ bsdName: String, _ kind: NetworkAdapterKind, _ link: PhysicalLinkState) -> NetworkAdapter {
        NetworkAdapter(kind: kind, displayName: kind.displayName, bsdName: bsdName, physicalLink: link, addresses: [])
    }
}

final class NetworkThroughputTests: XCTestCase {
    func testRateFromCounterDeltasOverElapsedTime() {
        let throughput = NetworkThroughput.between(sample(uptime: 100, ["en0": (1_000, 500)]),
                                                   sample(uptime: 102, ["en0": (25_801_000, 620_500)]), interface: "en0")
        XCTAssertEqual(throughput, .rate(receivedPerSecond: 12_900_000, sentPerSecond: 310_000))
        XCTAssertEqual(throughput.text, "↓ 12.9 MB/s ↑ 310 KB/s")
    }

    func testCountersThatWrapPastUInt32MaxStillGiveTheRate() {
        XCTAssertEqual(NetworkThroughput.between(sample(uptime: 0, ["en0": (UInt32.max - 999, 0)]),
                                                 sample(uptime: 2, ["en0": (1_000, 0)]), interface: "en0"),
                       .rate(receivedPerSecond: 1_000, sentPerSecond: 0))
    }

    func testWarmsUpForANewInterfaceAndIsUnavailableWithoutOne() {
        let current = sample(uptime: 2, ["en5": (5_000, 0)])
        XCTAssertEqual(NetworkThroughput.between(nil, current, interface: "en5"), .warmingUp)
        XCTAssertEqual(NetworkThroughput.between(sample(uptime: 0, ["en0": (1, 1)]), current, interface: "en5"), .warmingUp)
        XCTAssertEqual(NetworkThroughput.between(sample(uptime: 0, [:]), current, interface: nil), .unavailable)
        XCTAssertEqual(NetworkThroughput.between(sample(uptime: 0, [:]), current, interface: "en0"), .unavailable)
        XCTAssertEqual(NetworkThroughput.warmingUp.text, "↓ -- ↑ --")
        XCTAssertNil(NetworkThroughput.unavailable.text)
    }

    func testSwitchingTheActiveConnectionUsesThatInterfacesOwnCounters() {
        let wifi = adapter("en1", .wifi, .connected)
        var state = TelemetryState(network: NetworkSnapshot(ethernet: [adapter("en0", .ethernet, .connected)], wifi: wifi, primaryInterface: "en0"))
        TelemetryReducer.reduce(&state, event: .load(SystemLoadSnapshot(interfaceCounters: sample(uptime: 10, ["en0": (9_000_000, 0), "en1": (1_000, 0)]))))
        TelemetryReducer.reduce(&state, event: .networkAdapters(ethernet: [adapter("en0", .ethernet, .disconnected)], wifi: wifi, primaryInterface: "en1"))
        TelemetryReducer.reduce(&state, event: .load(SystemLoadSnapshot(interfaceCounters: sample(uptime: 12, ["en0": (9_000_000, 0), "en1": (3_000, 0)]))))
        XCTAssertEqual(state.throughput, .rate(receivedPerSecond: 1_000, sentPerSecond: 0))
    }

    func testRateTextUsesDecimalUnits() {
        let cases: [(UInt64, String)] = [(0, "0 B/s"), (999, "999 B/s"), (1_000, "1 KB/s"), (310_000, "310 KB/s"),
            (999_499, "999 KB/s"), (999_500, "1.0 MB/s"), (12_400_000, "12.4 MB/s"), (2_340_000_000, "2.3 GB/s")]
        for (bytes, text) in cases { XCTAssertEqual(NetworkThroughput.rateText(bytesPerSecond: bytes), text) }
    }

    private func sample(uptime: TimeInterval, _ counters: [String: (UInt32, UInt32)]) -> InterfaceCounterSample {
        InterfaceCounterSample(uptime: uptime, interfaces: counters.mapValues { InterfaceByteCounters(received: $0.0, sent: $0.1) })
    }

    private func adapter(_ bsdName: String, _ kind: NetworkAdapterKind, _ link: PhysicalLinkState) -> NetworkAdapter {
        NetworkAdapter(kind: kind, displayName: kind.displayName, bsdName: bsdName, physicalLink: link, addresses: [])
    }
}

final class MemoryPressureTests: XCTestCase {
    func testKernelLevelsMapToPressure() {
        XCTAssertEqual(MemoryPressure(level: 1), .normal)
        XCTAssertEqual(MemoryPressure(level: 2), .warning)
        XCTAssertEqual(MemoryPressure(level: 4), .critical)
        XCTAssertEqual(MemoryPressure(level: 0), .unknown)
        XCTAssertEqual(MemoryPressure(level: 3), .unknown)
    }

    func testFootnoteWording() {
        XCTAssertEqual(MemoryPressure.normal.footnote, "Memory pressure: normal")
        XCTAssertEqual(MemoryPressure.warning.footnote, "Memory pressure: high")
        XCTAssertEqual(MemoryPressure.critical.footnote, "Memory pressure: critical")
        XCTAssertNil(MemoryPressure.unknown.footnote)
    }
}

final class LoadHistoryTests: XCTestCase {
    func testKeepsTheLatest150SamplesOldestFirst() {
        var history = LoadHistory()
        for value in 0 ..< 151 { history.append(SystemLoadSnapshot(cpu: .available(value % 100))) }
        XCTAssertEqual(history.cpu.count, 150)
        XCTAssertEqual(history.cpu.first, 1)
        XCTAssertEqual(history.cpu.last, 50)
    }

    func testReadingsWithoutAValueAreGaps() {
        var history = LoadHistory()
        history.append(SystemLoadSnapshot(cpu: .warmingUp, gpu: .init(reading: .unavailable), memory: .available(65)))
        XCTAssertEqual(history.cpu, [nil])
        XCTAssertEqual(history.gpu, [nil])
        XCTAssertEqual(history.memory, [65])
    }
}

final class ThermalNoticeTests: XCTestCase {
    func testOnlySeriousAndCriticalStatesMeanSlowingDown() {
        XCTAssertFalse(TelemetryState(load: SystemLoadSnapshot(thermalState: .nominal)).isSlowingDown)
        XCTAssertFalse(TelemetryState(load: SystemLoadSnapshot(thermalState: .fair)).isSlowingDown)
        XCTAssertTrue(TelemetryState(load: SystemLoadSnapshot(thermalState: .serious)).isSlowingDown)
        XCTAssertTrue(TelemetryState(load: SystemLoadSnapshot(thermalState: .critical)).isSlowingDown)
    }

    func testMenuBarAccessibilityValueMentionsSlowingDown() {
        let state = TelemetryState(
            load: SystemLoadSnapshot(cpu: .available(72), gpu: .init(reading: .available(84), matchedDevices: 1, reportingDevices: 1),
                                     thermalState: .critical),
            network: NetworkSnapshot(ethernet: [NetworkAdapter(displayName: "USB Ethernet", bsdName: "en5", physicalLink: .connected, addresses: [])]))
        XCTAssertEqual(StatusPresentation(state: state).accessibilityValue,
            "Ethernet connected; CPU 72 percent; GPU 84 percent; showing gpu 84 percent; Mac is hot and slowing down to cool off")
    }
}

final class TopAppsTests: XCTestCase {
    private static let chrome = "/Applications/Google Chrome.app"
    private static let chromeMain = chrome + "/Contents/MacOS/Google Chrome"
    private static let chromeHelper = chrome + "/Contents/Frameworks/Google Chrome Framework.framework/Versions/131.0.6778.86/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)"

    func testAttributesProcessesToTheOutermostApp() {
        XCTAssertEqual(AppAttribution.appBundlePath(forExecutable: Self.chromeHelper), Self.chrome)
        XCTAssertEqual(AppAttribution.appBundlePath(forExecutable: "/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder"),
                       "/System/Library/CoreServices/Finder.app")
        XCTAssertNil(AppAttribution.appBundlePath(forExecutable: "/usr/libexec/trustd"))
        XCTAssertNil(AppAttribution.appBundlePath(forExecutable: "/Users/me/my.apps/tool"))
    }

    func testGroupsHelpersUnderTheirAppAndNamesOtherProcessesByFile() {
        var calculator = TopAppsCalculator()
        let apps = calculator.sample([process(10, Self.chromeMain, cpu: 0, mib: 200), process(11, Self.chromeHelper, cpu: 0, mib: 100),
                                      process(20, "/usr/libexec/trustd", cpu: 0, mib: 10)],
                                     uptimeNanoseconds: 0, wallClockMicroseconds: 1_000_000, logicalCPUCount: 4, excludingPID: 99)
        XCTAssertEqual(apps.count, 2)
        XCTAssertEqual(apps.first { $0.path == Self.chrome },
                       AppUsage(path: Self.chrome, name: "Google Chrome", isApp: true, cpuPercent: nil, residentBytes: 300 * 1_048_576))
        XCTAssertEqual(apps.first { $0.path == "/usr/libexec/trustd" }?.name, "trustd")
    }

    func testCPUShareOfTheWholeMacStartsAtTheSecondSample() throws {
        var calculator = TopAppsCalculator()
        let first = calculator.sample([process(10, Self.chromeMain, cpu: 5_000_000_000, mib: 1), process(11, Self.chromeHelper, cpu: 1_000_000_000, mib: 1)],
                                      uptimeNanoseconds: 0, wallClockMicroseconds: 1_000_000, logicalCPUCount: 4, excludingPID: 99)
        XCTAssertNil(first.first?.cpuPercent)
        let apps = calculator.sample([process(10, Self.chromeMain, cpu: 6_000_000_000, mib: 1), process(11, Self.chromeHelper, cpu: 1_600_000_000, mib: 1)],
                                     uptimeNanoseconds: 2_000_000_000, wallClockMicroseconds: 3_000_000, logicalCPUCount: 4, excludingPID: 99)
        XCTAssertEqual(try XCTUnwrap(apps.first?.cpuPercent), 20, accuracy: 0.001)   // 1.6 s of CPU in 2 s on 4 cores
        XCTAssertEqual(apps.first?.cpuText, "20.0%")
    }

    func testLeavesOutLinkLoadAndCountsAReusedProcessIDAsANewProcess() throws {
        var calculator = TopAppsCalculator()
        let linkload = "/Applications/LinkLoad.app/Contents/MacOS/LinkLoad"
        _ = calculator.sample([process(10, Self.chromeMain, cpu: 1_000_000_000, mib: 1), process(11, Self.chromeHelper, cpu: 9_000_000_000, mib: 1, start: 100),
                               process(30, linkload, cpu: 0, mib: 1)], uptimeNanoseconds: 0, wallClockMicroseconds: 1_000_000, logicalCPUCount: 4, excludingPID: 30)
        // PID 11 exited, and a helper started since the last sample reused the PID.
        let apps = calculator.sample([process(10, Self.chromeMain, cpu: 1_800_000_000, mib: 1), process(11, Self.chromeHelper, cpu: 200_000_000, mib: 1, start: 1_500_000),
                                      process(30, linkload, cpu: 500_000_000, mib: 1)], uptimeNanoseconds: 2_000_000_000, wallClockMicroseconds: 3_000_000, logicalCPUCount: 4, excludingPID: 30)
        XCTAssertNil(apps.first { $0.name == "LinkLoad" })
        XCTAssertEqual(try XCTUnwrap(apps.first { $0.path == Self.chrome }?.cpuPercent), 12.5, accuracy: 0.001)   // PID 10's 0.8 s plus the new helper's own 0.2 s
    }

    func testCountsAProcessStartedSinceTheLastSampleInFull() throws {
        var calculator = TopAppsCalculator()
        _ = calculator.sample([process(10, Self.chromeMain, cpu: 0, mib: 1)],
                              uptimeNanoseconds: 0, wallClockMicroseconds: 1_000_000, logicalCPUCount: 4, excludingPID: 99)
        // A compiler job started after that sample. trustd was running before it but wasn't read then.
        let apps = calculator.sample([process(10, Self.chromeMain, cpu: 0, mib: 1),
                                      process(20, "/usr/bin/clang", cpu: 1_600_000_000, mib: 1, start: 1_500_000),
                                      process(30, "/usr/libexec/trustd", cpu: 5_000_000_000, mib: 1, start: 500_000)],
                                     uptimeNanoseconds: 2_000_000_000, wallClockMicroseconds: 3_000_000, logicalCPUCount: 4, excludingPID: 99)
        XCTAssertEqual(try XCTUnwrap(apps.first { $0.name == "clang" }?.cpuPercent), 20, accuracy: 0.001)
        XCTAssertEqual(apps.first { $0.name == "trustd" }?.cpuPercent, 0)
    }

    func testRanksTheTopThreeByTheChosenMetric() {
        let apps = [usage("A", cpu: 5, mib: 900), usage("B", cpu: 40, mib: 100), usage("C", cpu: nil, mib: 2_000), usage("D", cpu: 12, mib: 50)]
        XCTAssertEqual(TopAppsCalculator.top(apps, by: .cpu).map(\.name), ["B", "D", "A"])
        XCTAssertEqual(TopAppsCalculator.top(apps, by: .memory).map(\.name), ["C", "A", "B"])
    }

    func testValueText() {
        XCTAssertEqual(usage("A", cpu: nil, mib: 0).cpuText, "--")
        XCTAssertEqual(usage("A", cpu: 0.44, mib: 0).cpuText, "0.4%")
        XCTAssertEqual(AppUsage.formatMemory(bytes: 0), "0 MB")
        XCTAssertEqual(AppUsage.formatMemory(bytes: 367_001_600), "350 MB")
        XCTAssertEqual(AppUsage.formatMemory(bytes: 1_073_322_394), "1.0 GB")   // 1023.6 MB rounds up to the next unit
        XCTAssertEqual(AppUsage.formatMemory(bytes: 1_610_612_736), "1.5 GB")
    }

    private func process(_ pid: Int32, _ path: String, cpu: UInt64, mib: UInt64, start: UInt64 = 1) -> ProcessSample {
        ProcessSample(pid: pid, startTime: start, executablePath: path, cpuTimeNanoseconds: cpu, residentBytes: mib * 1_048_576)
    }

    private func usage(_ name: String, cpu: Double?, mib: UInt64) -> AppUsage {
        AppUsage(path: "/Applications/\(name).app", name: name, isApp: true, cpuPercent: cpu, residentBytes: mib * 1_048_576)
    }
}

final class SystemLoadReducerTests: XCTestCase {
    func testLoadEventUpdatesReadingsAtomicallyAndRecordsHistory() {
        let snapshot = SystemLoadSnapshot(
            cpu: .available(41),
            gpu: .init(reading: .available(63), matchedDevices: 2, reportingDevices: 1),
            memory: .available(65)
        )
        var state = TelemetryState(
            cpu: .available(10),
            gpu: .init(reading: .available(20)),
            memory: .available(30)
        )

        XCTAssertTrue(TelemetryReducer.reduce(&state, event: .load(snapshot)))
        XCTAssertEqual(state.load, snapshot)
        XCTAssertEqual(state.cpu, .available(41))
        XCTAssertEqual(
            state.gpu,
            GPULoadSnapshot(reading: .available(63), matchedDevices: 2, reportingDevices: 1)
        )
        XCTAssertEqual(state.memory, .available(65))
        XCTAssertTrue(TelemetryReducer.reduce(&state, event: .load(snapshot)))
        XCTAssertEqual(state.history.cpu, [41, 41])
    }
}

final class LaunchAgentConfigurationTests: XCTestCase {
    private let executablePath = "/Applications/LinkLoad.app/Contents/MacOS/LinkLoad"

    func testWritesExpectedPlistAtomicallyAndRoundTrips() throws {
        let temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LinkLoadLaunchAgentTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: temporaryDirectory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: temporaryDirectory) }

        let fileURL = temporaryDirectory.appendingPathComponent("app.linkload.LinkLoad.plist")
        let configuration = LaunchAgentConfiguration(executablePath: executablePath)
        try configuration.writeAtomically(to: fileURL)

        let data = try Data(contentsOf: fileURL)
        XCTAssertEqual(configuration.inspect(propertyListData: data), .current)

        let propertyList = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: data, options: [], format: nil)
                as? [String: Any]
        )
        XCTAssertEqual(propertyList["Label"] as? String, LaunchAgentConfiguration.label)
        XCTAssertEqual(propertyList["ProgramArguments"] as? [String], [executablePath])
        XCTAssertEqual(propertyList["RunAtLoad"] as? Bool, true)
        XCTAssertEqual(propertyList["ProcessType"] as? String, "Interactive")
        XCTAssertEqual(
            propertyList["AssociatedBundleIdentifiers"] as? [String],
            [LaunchAgentConfiguration.label]
        )
        XCTAssertNil(propertyList["KeepAlive"])
        XCTAssertNil(propertyList["LegacyTimers"])
    }

    func testDetectsMovedAppAndMalformedOwnedPlist() throws {
        let configuration = LaunchAgentConfiguration(executablePath: executablePath)
        let oldPath = "/Applications/Old LinkLoad.app/Contents/MacOS/LinkLoad"
        let oldData = try LaunchAgentConfiguration(executablePath: oldPath).propertyListData()
        XCTAssertEqual(
            configuration.inspect(propertyListData: oldData),
            .executableMismatch(oldPath)
        )

        var malformed = try XCTUnwrap(
            PropertyListSerialization.propertyList(
                from: configuration.propertyListData(),
                options: [],
                format: nil
            ) as? [String: Any]
        )
        malformed.removeValue(forKey: "RunAtLoad")
        let malformedData = try PropertyListSerialization.data(
            fromPropertyList: malformed,
            format: .xml,
            options: 0
        )
        XCTAssertEqual(
            configuration.inspect(propertyListData: malformedData),
            .malformed
        )
        XCTAssertEqual(
            configuration.inspect(propertyListData: Data("not a plist".utf8)),
            .malformed
        )
    }
}

final class StatusPresentationTests: XCTestCase {
    func testPanelHeightFitsTheScreenBelowTheMenuBar() {
        XCTAssertEqual(StatusPresentation.panelHeight(visibleScreenHeight: 900), 760)
        XCTAssertEqual(StatusPresentation.panelHeight(visibleScreenHeight: 768), 728)
        XCTAssertEqual(StatusPresentation.panelHeight(visibleScreenHeight: 640), 600)
    }

    func testCPUWinsTieAndGPUWinsOnlyWhenHigher() {
        XCTAssertEqual(
            StatusPresentation.dominant(cpu: .available(72), gpu: .available(72)),
            DominantLoad(resource: .cpu, reading: .available(72))
        )
        XCTAssertEqual(
            StatusPresentation.dominant(cpu: .available(72), gpu: .available(84)),
            DominantLoad(resource: .gpu, reading: .available(84))
        )
        XCTAssertEqual(
            StatusPresentation.dominant(cpu: .available(84), gpu: .available(72)),
            DominantLoad(resource: .cpu, reading: .available(84))
        )
    }

    func testUnavailableGPUIsNotTreatedAsZero() {
        XCTAssertEqual(
            StatusPresentation.dominant(cpu: .available(3), gpu: .unavailable),
            DominantLoad(resource: .cpu, reading: .available(3))
        )
    }

    func testWarmingStatesPreferAvailableDataThenCPU() {
        XCTAssertEqual(
            StatusPresentation.dominant(cpu: .warmingUp, gpu: .available(10)),
            DominantLoad(resource: .gpu, reading: .available(10))
        )
        XCTAssertEqual(
            StatusPresentation.dominant(cpu: .available(10), gpu: .warmingUp),
            DominantLoad(resource: .cpu, reading: .available(10))
        )
        XCTAssertEqual(
            StatusPresentation.dominant(cpu: .warmingUp, gpu: .warmingUp),
            DominantLoad(resource: .cpu, reading: .warmingUp)
        )
    }

    func testFullRAMDoesNotAffectMenuTitle() {
        let presentation = StatusPresentation(state: TelemetryState(
            cpu: .available(10),
            gpu: .init(reading: .available(20)),
            memory: .available(100)
        ))

        XCTAssertEqual(presentation.title, "G 20%")
        XCTAssertEqual(
            presentation.dominantLoad,
            DominantLoad(resource: .gpu, reading: .available(20))
        )
    }

    func testExactMenuAndAccessibilityStrings() {
        let state = TelemetryState(
            cpu: .available(72),
            gpu: .init(reading: .available(84), matchedDevices: 1, reportingDevices: 1),
            network: .init(
                ethernet: [.init(
                    displayName: "USB Ethernet",
                    bsdName: "en5",
                    physicalLink: .connected,
                    addresses: ["192.0.2.4"]
                )],
                route: .reachable
            )
        )
        let presentation = StatusPresentation(state: state)
        XCTAssertEqual(presentation.title, "G 84%")
        XCTAssertEqual(presentation.networkSymbolName, "cable.connector")
        XCTAssertEqual(StatusPresentation.accessibilityLabel, "LinkLoad status")
        XCTAssertEqual(
            presentation.accessibilityValue,
            "Ethernet connected; CPU 72 percent; GPU 84 percent; showing gpu 84 percent"
        )
        XCTAssertEqual(
            StatusPresentation.accessibilityHelp,
            "Shows the network connection and the higher of CPU and GPU load. Click for details."
        )
    }
}

final class WindowSnappingGeometryTests: XCTestCase {
    func testRectValidationAndEdges() throws {
        XCTAssertNil(SnapRect<AXGlobalSpace>(x: 0, y: 0, width: 0, height: 10))
        XCTAssertNil(SnapRect<AXGlobalSpace>(x: .infinity, y: 0, width: 10, height: 10))

        let rect = try XCTUnwrap(SnapRect<AXGlobalSpace>(
            x: -12.5,
            y: 8,
            width: 101,
            height: 40
        ))
        XCTAssertEqual(rect.minX, -12.5)
        XCTAssertEqual(rect.midX, 38)
        XCTAssertEqual(rect.maxX, 88.5)
        XCTAssertEqual(rect.maxY, 48)
    }

    func testGlobalCoordinateRoundTripWithNegativeAndVerticalOrigins() throws {
        let layout = try XCTUnwrap(ScreenLayout(screensInNSScreenOrder: [
            screen(id: 1, frame: rect(0, 0, 1920, 1080), visible: rect(0, 0, 1871, 1050)),
            screen(id: 2, frame: rect(-1600, 1080, 1600, 900), visible: rect(-1600, 1080, 1600, 875)),
            screen(id: 3, frame: rect(1920, -700, 1280, 720), visible: rect(1920, -680, 1280, 700)),
        ]))
        let appKit: SnapRect<AppKitGlobalSpace> = rect(-1450.5, 1200.25, 700.5, 500.25)
        let ax = layout.axFrame(fromAppKit: appKit)

        XCTAssertEqual(ax, rect(-1450.5, -620.5, 700.5, 500.25))
        XCTAssertEqual(layout.appKitFrame(fromAX: ax), appKit)
    }

    func testOddVisibleWidthUsesFractionalHalvesAndVisibleFrame() throws {
        let layout = try XCTUnwrap(ScreenLayout(screensInNSScreenOrder: [
            screen(id: 1, frame: rect(0, 0, 1920, 1080), visible: rect(0, 0, 1871, 1050)),
        ]))
        let window: SnapRect<AXGlobalSpace> = rect(200, 200, 800, 600)

        XCTAssertEqual(
            layout.target(for: .half(.left), relativeToAXWindow: window),
            rect(0, 30, 935.5, 1050)
        )
        XCTAssertEqual(
            layout.target(for: .half(.right), relativeToAXWindow: window),
            rect(935.5, 30, 935.5, 1050)
        )
        XCTAssertEqual(
            layout.target(for: .quarter(.right, .top), relativeToAXWindow: window),
            rect(935.5, 30, 935.5, 525)
        )
        XCTAssertEqual(
            layout.target(for: .quarter(.right, .bottom), relativeToAXWindow: window),
            rect(935.5, 555, 935.5, 525)
        )
        XCTAssertEqual(
            layout.target(for: .maximized, relativeToAXWindow: window),
            rect(0, 30, 1871, 1050)
        )
    }

    func testScreenSelectionUsesIntersectionNearestFallbackAndStableTies() throws {
        let first = screen(id: 1, frame: rect(0, 0, 1000, 800), visible: rect(0, 0, 1000, 780))
        let second = screen(id: 2, frame: rect(-1000, 0, 1000, 800), visible: rect(-1000, 0, 1000, 780))
        let layout = try XCTUnwrap(ScreenLayout(screensInNSScreenOrder: [first, second]))

        let mostlySecond = layout.axFrame(fromAppKit: rect(-800, 100, 900, 500))
        XCTAssertEqual(layout.destinationScreen(forAXWindow: mostlySecond).id, second.id)

        let equalTie = layout.axFrame(fromAppKit: rect(-100, 100, 200, 500))
        XCTAssertEqual(layout.destinationScreen(forAXWindow: equalTie).id, first.id)

        let offscreenNearSecond = layout.axFrame(fromAppKit: rect(-1700, 100, 100, 100))
        XCTAssertEqual(layout.destinationScreen(forAXWindow: offscreenNearSecond).id, second.id)
    }

    func testExactOrderedLayoutIdentityIncludesVisibleFrame() throws {
        let first = screen(id: 1, frame: rect(0, 0, 1000, 800), visible: rect(0, 0, 1000, 780))
        let changed = screen(id: 1, frame: rect(0, 0, 1000, 800), visible: rect(0, 0, 980, 780))
        let a = try XCTUnwrap(ScreenLayout(screensInNSScreenOrder: [first]))
        let b = try XCTUnwrap(ScreenLayout(screensInNSScreenOrder: [changed]))
        XCTAssertNotEqual(a.id, b.id)
    }

    private func screen(
        id: UInt32,
        frame: SnapRect<AppKitGlobalSpace>,
        visible: SnapRect<AppKitGlobalSpace>
    ) -> ScreenGeometry {
        ScreenGeometry(id: ScreenID(rawValue: id), frame: frame, visibleFrame: visible)
    }

    private func rect<Space: Sendable>(
        _ x: Double,
        _ y: Double,
        _ width: Double,
        _ height: Double
    ) -> SnapRect<Space> {
        SnapRect(x: x, y: y, width: width, height: height)!
    }
}

final class WindowSnapEngineTests: XCTestCase {
    func testFullLeftTopBottomRestoreChain() throws {
        let layout = try makeLayout()
        let original: SnapRect<AXGlobalSpace> = rect(240, 180, 700, 500)

        let left = try frameChange(.left, current: original, session: nil, layout: layout)
        XCTAssertEqual(left.target, layout.target(for: .half(.left), relativeToAXWindow: original))
        let leftSession = try XCTUnwrap(left.commit.session(afterVerifiedFrame: left.target))
        XCTAssertEqual(leftSession.original, original)
        XCTAssertEqual(leftSession.placement, .half(.left))

        let top = try frameChange(.up, current: left.target, session: leftSession, layout: layout)
        let topSession = try XCTUnwrap(top.commit.session(afterVerifiedFrame: top.target))
        XCTAssertEqual(topSession.original, original)
        XCTAssertEqual(topSession.placement, .quarter(.left, .top))

        let bottom = try frameChange(.down, current: top.target, session: topSession, layout: layout)
        let bottomSession = try XCTUnwrap(bottom.commit.session(afterVerifiedFrame: bottom.target))
        XCTAssertEqual(bottomSession.placement, .quarter(.left, .bottom))

        let restore = try frameChange(
            .down,
            current: bottom.target,
            session: bottomSession,
            layout: layout
        )
        XCTAssertEqual(restore.target, original)
        XCTAssertNil(restore.commit.session(afterVerifiedFrame: original))
    }

    func testSideSwitchPreservesOriginalAndRearmsChosenSide() throws {
        let layout = try makeLayout()
        let original: SnapRect<AXGlobalSpace> = rect(200, 200, 640, 480)
        let left = try frameChange(.left, current: original, session: nil, layout: layout)
        let leftSession = try XCTUnwrap(left.commit.session(afterVerifiedFrame: left.target))
        let right = try frameChange(
            .right,
            current: left.target,
            session: leftSession,
            layout: layout
        )
        let rightSession = try XCTUnwrap(right.commit.session(afterVerifiedFrame: right.target))

        XCTAssertEqual(rightSession.original, original)
        XCTAssertEqual(rightSession.placement, .half(.right))
        XCTAssertEqual(right.target, layout.target(for: .half(.right), relativeToAXWindow: left.target))
    }

    func testWindowThatKeepsItsOwnSizeSitsAgainstTheTargetsScreenEdges() throws {
        let layout = try makeLayout()
        let window: SnapRect<AXGlobalSpace> = rect(572, 166, 723, 689)
        func placed(_ placement: SnapPlacement) -> SnapRect<AXGlobalSpace> {
            placement.frame(
                keepingSizeOf: window,
                in: layout.target(for: placement, relativeToAXWindow: window)
            )
        }

        XCTAssertEqual(placed(.half(.left)), rect(0, 210.5, 723, 689))
        XCTAssertEqual(placed(.half(.right)), rect(1148, 210.5, 723, 689))
        XCTAssertEqual(placed(.quarter(.left, .top)), rect(0, 30, 723, 689))
        XCTAssertEqual(placed(.quarter(.right, .bottom)), rect(1148, 391, 723, 689))
        XCTAssertEqual(placed(.maximized), rect(574, 210.5, 723, 689))

        let left = try frameChange(.left, current: window, session: nil, layout: layout)
        XCTAssertEqual(left.commit.placement, .half(.left))
        XCTAssertNil(SnapCommit.clear.placement)
    }

    func testUpMaximizesAndDownRestores() throws {
        let layout = try makeLayout()
        let original: SnapRect<AXGlobalSpace> = rect(300, 140, 900, 600)
        let maximize = try frameChange(.up, current: original, session: nil, layout: layout)
        let session = try XCTUnwrap(maximize.commit.session(afterVerifiedFrame: maximize.target))
        XCTAssertEqual(session.placement, .maximized)

        let restore = try frameChange(.down, current: maximize.target, session: session, layout: layout)
        XCTAssertEqual(restore.target, original)
        XCTAssertEqual(restore.commit, .clear)
    }

    func testDownWithoutValidSessionIsNoOperation() throws {
        let layout = try makeLayout()
        let original: SnapRect<AXGlobalSpace> = rect(300, 140, 900, 600)
        XCTAssertEqual(
            WindowSnapEngine.decide(
                command: .down,
                currentFrame: original,
                sessionWindowMatchesFocusedWindow: false,
                session: nil,
                screens: layout
            ),
            .noOperation(session: nil, reason: .nothingToRestore)
        )
    }

    func testRepeatedTopIsNoOperationAndKeepsArmedSession() throws {
        let layout = try makeLayout()
        let original: SnapRect<AXGlobalSpace> = rect(300, 140, 900, 600)
        let left = try frameChange(.left, current: original, session: nil, layout: layout)
        let leftSession = try XCTUnwrap(left.commit.session(afterVerifiedFrame: left.target))
        let top = try frameChange(.up, current: left.target, session: leftSession, layout: layout)
        let topSession = try XCTUnwrap(top.commit.session(afterVerifiedFrame: top.target))

        XCTAssertEqual(
            WindowSnapEngine.decide(
                command: .up,
                currentFrame: top.target,
                sessionWindowMatchesFocusedWindow: true,
                session: topSession,
                screens: layout
            ),
            .noOperation(session: topSession, reason: .alreadyAtTarget)
        )
    }

    func testFocusFrameAndLayoutChangesInvalidateBeforeCommand() throws {
        let layout = try makeLayout()
        let original: SnapRect<AXGlobalSpace> = rect(300, 140, 900, 600)
        let maximize = try frameChange(.up, current: original, session: nil, layout: layout)
        let session = try XCTUnwrap(maximize.commit.session(afterVerifiedFrame: maximize.target))

        let focusChanged = WindowSnapEngine.decide(
            command: .down,
            currentFrame: maximize.target,
            sessionWindowMatchesFocusedWindow: false,
            session: session,
            screens: layout
        )
        XCTAssertEqual(focusChanged, .noOperation(session: nil, reason: .nothingToRestore))

        let manuallyChanged: SnapRect<AXGlobalSpace> = rect(
            maximize.target.x + 2,
            maximize.target.y,
            maximize.target.width,
            maximize.target.height
        )
        XCTAssertEqual(
            WindowSnapEngine.decide(
                command: .down,
                currentFrame: manuallyChanged,
                sessionWindowMatchesFocusedWindow: true,
                session: session,
                screens: layout
            ),
            .noOperation(session: nil, reason: .nothingToRestore)
        )

        let changedLayout = try XCTUnwrap(ScreenLayout(screensInNSScreenOrder: [
            screen(id: 1, frame: rect(0, 0, 1920, 1080), visible: rect(0, 0, 1800, 1050)),
        ]))
        XCTAssertEqual(
            WindowSnapEngine.decide(
                command: .down,
                currentFrame: maximize.target,
                sessionWindowMatchesFocusedWindow: true,
                session: session,
                screens: changedLayout
            ),
            .noOperation(session: nil, reason: .nothingToRestore)
        )
    }

    func testFrameToleranceComparesAllEdgesAndRejectsInvalidTolerance() {
        let frame: SnapRect<AXGlobalSpace> = rect(10, 20, 100, 200)
        XCTAssertTrue(WindowSnapEngine.framesMatch(frame, rect(11, 21, 99, 199)))
        XCTAssertFalse(WindowSnapEngine.framesMatch(frame, rect(11.01, 20, 100, 200)))
        XCTAssertFalse(WindowSnapEngine.framesMatch(frame, frame, tolerance: -1))
        XCTAssertFalse(WindowSnapEngine.framesMatch(frame, frame, tolerance: .infinity))
    }

    func testFailedWriteRetainsOnlyVerifiedFallback() throws {
        let layout = try makeLayout()
        let original: SnapRect<AXGlobalSpace> = rect(300, 140, 900, 600)
        let left = try frameChange(.left, current: original, session: nil, layout: layout)
        let session = try XCTUnwrap(left.commit.session(afterVerifiedFrame: left.target))

        XCTAssertEqual(
            WindowSnapEngine.sessionAfterFailedWrite(
                fallback: session,
                verifiedFinalFrame: rect(
                    session.expected.x + 1,
                    session.expected.y,
                    session.expected.width - 1,
                    session.expected.height
                )
            )?.original,
            original
        )
        XCTAssertNil(WindowSnapEngine.sessionAfterFailedWrite(
            fallback: session,
            verifiedFinalFrame: rect(
                session.expected.x + 2,
                session.expected.y,
                session.expected.width,
                session.expected.height
            )
        ))
        XCTAssertNil(WindowSnapEngine.sessionAfterFailedWrite(
            fallback: session,
            verifiedFinalFrame: nil
        ))
    }

    private func makeLayout() throws -> ScreenLayout {
        try XCTUnwrap(ScreenLayout(screensInNSScreenOrder: [
            screen(id: 1, frame: rect(0, 0, 1920, 1080), visible: rect(0, 0, 1871, 1050)),
        ]))
    }

    private func frameChange(
        _ command: SnapCommand,
        current: SnapRect<AXGlobalSpace>,
        session: SnapSession?,
        layout: ScreenLayout
    ) throws -> SnapFrameChange {
        let decision = WindowSnapEngine.decide(
            command: command,
            currentFrame: current,
            sessionWindowMatchesFocusedWindow: session != nil,
            session: session,
            screens: layout
        )
        guard case let .setFrame(change) = decision else {
            XCTFail("Expected a frame change, got \(decision)")
            throw TestError.unexpectedDecision
        }
        return change
    }

    private func screen(
        id: UInt32,
        frame: SnapRect<AppKitGlobalSpace>,
        visible: SnapRect<AppKitGlobalSpace>
    ) -> ScreenGeometry {
        ScreenGeometry(id: ScreenID(rawValue: id), frame: frame, visibleFrame: visible)
    }

    private func rect<Space: Sendable>(
        _ x: Double,
        _ y: Double,
        _ width: Double,
        _ height: Double
    ) -> SnapRect<Space> {
        SnapRect(x: x, y: y, width: width, height: height)!
    }

    private enum TestError: Error {
        case unexpectedDecision
    }
}
