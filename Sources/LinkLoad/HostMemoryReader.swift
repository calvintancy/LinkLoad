import Darwin
import Foundation
import LinkLoadCore

struct HostMemoryReader {
    private let pageSizeBytes: UInt64?
    private let physicalMemoryBytes: UInt64

    init() {
        physicalMemoryBytes = ProcessInfo.processInfo.physicalMemory

        var pageSize: vm_size_t = 0
        let result = host_page_size(mach_host_self(), &pageSize)
        pageSizeBytes = result == KERN_SUCCESS && pageSize > 0
            ? UInt64(pageSize)
            : nil
    }

    func read() -> LoadReading {
        var statistics = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        let result = withUnsafeMutablePointer(to: &statistics) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, rebound, &count)
            }
        }

        guard result == KERN_SUCCESS, let pageSizeBytes else { return .unavailable }
        return PhysicalMemoryOccupancy.reading(
            wiredPages: UInt64(statistics.wire_count),
            inactivePages: UInt64(statistics.inactive_count),
            activePages: UInt64(statistics.active_count),
            compressorPages: UInt64(statistics.compressor_page_count),
            pageSizeBytes: pageSizeBytes,
            physicalMemoryBytes: physicalMemoryBytes
        )
    }
}
