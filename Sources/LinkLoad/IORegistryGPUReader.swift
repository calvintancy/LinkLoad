import Foundation
import IOKit
import LinkLoadCore

final class IORegistryGPUReader {
    private var services: [io_service_t] = []
    private var consecutiveEmptyReads = 0

    deinit {
        releaseServices()
    }

    func read() -> GPULoadSnapshot {
        if services.isEmpty {
            discoverServices()
        }

        var percentages: [Int] = []
        for service in services {
            guard let value = IORegistryEntryCreateCFProperty(
                service,
                "PerformanceStatistics" as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue(),
            let statistics = value as? [String: Any],
            let percentage = GPUPerformanceParser.percentage(from: statistics)
            else {
                continue
            }
            percentages.append(percentage)
        }

        guard let busiest = percentages.max() else {
            let matchedDevices = services.count
            consecutiveEmptyReads += 1
            if consecutiveEmptyReads >= 5 {
                releaseServices()
                consecutiveEmptyReads = 0
            }
            return GPULoadSnapshot(
                reading: .unavailable,
                matchedDevices: matchedDevices,
                reportingDevices: 0
            )
        }

        consecutiveEmptyReads = 0
        return GPULoadSnapshot(
            reading: .available(busiest),
            matchedDevices: services.count,
            reportingDevices: percentages.count
        )
    }

    private func discoverServices() {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOAccelerator"),
            &iterator
        ) == KERN_SUCCESS else {
            return
        }
        defer { IOObjectRelease(iterator) }

        var service = IOIteratorNext(iterator)
        while service != 0 {
            services.append(service)
            service = IOIteratorNext(iterator)
        }
    }

    private func releaseServices() {
        for service in services {
            IOObjectRelease(service)
        }
        services.removeAll()
    }
}
