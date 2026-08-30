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

final class EthernetReducerTests: XCTestCase {
    func testAggregateAndPrimaryAdapter() {
        let connected = EthernetAdapter(
            displayName: "Ethernet",
            bsdName: "en0",
            physicalLink: .connected,
            addresses: []
        )
        let unknown = EthernetAdapter(
            displayName: "Dock",
            bsdName: "en5",
            physicalLink: .unknown,
            addresses: []
        )
        let disconnected = EthernetAdapter(
            displayName: "Adapter",
            bsdName: "en6",
            physicalLink: .disconnected,
            addresses: []
        )

        XCTAssertEqual(EthernetSnapshot().aggregateLink, .unknown)
        XCTAssertEqual(EthernetSnapshot(adapters: [disconnected]).aggregateLink, .disconnected)
        XCTAssertEqual(EthernetSnapshot(adapters: [disconnected, unknown]).aggregateLink, .unknown)
        XCTAssertEqual(
            EthernetSnapshot(adapters: [disconnected, connected, unknown]).aggregateLink,
            .connected
        )
        XCTAssertEqual(
            EthernetSnapshot(adapters: [disconnected, connected]).primaryAdapter,
            connected
        )
    }

    func testReducerOrderAndIdempotence() {
        let adapters = [EthernetAdapter(
            displayName: "Ethernet",
            bsdName: "en0",
            physicalLink: .connected,
            addresses: ["192.0.2.1"]
        )]
        var first = TelemetryState()
        XCTAssertTrue(TelemetryReducer.reduce(&first, event: .ethernetAdapters(adapters)))
        XCTAssertTrue(TelemetryReducer.reduce(&first, event: .wiredRoute(.reachable)))
        XCTAssertFalse(TelemetryReducer.reduce(&first, event: .wiredRoute(.reachable)))

        var second = TelemetryState()
        TelemetryReducer.reduce(&second, event: .wiredRoute(.reachable))
        TelemetryReducer.reduce(&second, event: .ethernetAdapters(adapters))
        XCTAssertEqual(first, second)
    }
}

final class SystemLoadReducerTests: XCTestCase {
    func testLoadEventUpdatesCPUAndGPURAMAtomicallyAndIsIdempotent() {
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
        XCTAssertFalse(TelemetryReducer.reduce(&state, event: .load(snapshot)))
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
            ethernet: .init(
                adapters: [.init(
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
        XCTAssertEqual(presentation.ethernetSymbolName, "cable.connector")
        XCTAssertEqual(StatusPresentation.accessibilityLabel, "LinkLoad status")
        XCTAssertEqual(
            presentation.accessibilityValue,
            "Ethernet connected; CPU 72 percent; GPU 84 percent; showing gpu 84 percent"
        )
        XCTAssertEqual(
            StatusPresentation.accessibilityHelp,
            "Shows wired Ethernet state and the higher of CPU and GPU load. Click for details."
        )
    }
}
