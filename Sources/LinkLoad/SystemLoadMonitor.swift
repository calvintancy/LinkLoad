import Darwin
import Dispatch
import Foundation
import LinkLoadCore

final class SystemLoadMonitor: @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.linkload.system-load", qos: .utility)
    private let deliver: @Sendable (TelemetryEvent) -> Void
    private var timer: DispatchSourceTimer?
    private var cpuCalculator = CPULoadCalculator()
    private var coreCalculator = CPUCoreLoadCalculator()
    private let gpuReader = IORegistryGPUReader()
    private let memoryReader = HostMemoryReader()

    init(deliver: @escaping @Sendable (TelemetryEvent) -> Void) {
        self.deliver = deliver
    }

    func start() {
        queue.async { [weak self] in
            guard let self, self.timer == nil else { return }

            let timer = DispatchSource.makeTimerSource(queue: self.queue)
            timer.schedule(
                deadline: .now() + .seconds(1),
                repeating: .seconds(2),
                leeway: .milliseconds(500)
            )
            timer.setEventHandler { [weak self] in
                self?.sample()
            }
            self.timer = timer
            self.sample()
            timer.resume()
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.timer?.cancel()
            self?.timer = nil
        }
    }

    private func sample() {
        let cpu: LoadReading
        if let ticks = Self.readCPUTicks() {
            cpu = cpuCalculator.sample(ticks)
        } else {
            cpu = .unavailable
        }
        let cpuCores = Self.readCoreTicks().map { coreCalculator.sample($0) } ?? []
        let gpu = gpuReader.read()
        let memory = memoryReader.read()
        deliver(.load(SystemLoadSnapshot(
            cpu: cpu,
            cpuCores: cpuCores,
            gpu: gpu,
            memory: memory,
            memoryPressure: Self.readMemoryPressure(),
            thermalState: ProcessInfo.processInfo.thermalState,
            interfaceCounters: Self.readInterfaceCounters()
        )))
    }

    private static func readMemoryPressure() -> MemoryPressure {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else {
            return .unknown
        }
        return MemoryPressure(level: level)
    }

    /// Byte counters of every network interface, from the link-level entries of `getifaddrs`.
    private static func readInterfaceCounters() -> InterfaceCounterSample? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }

        var interfaces: [String: InterfaceByteCounters] = [:]
        var cursor = list
        while let entry = cursor {
            if entry.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK),
               let data = entry.pointee.ifa_data?.assumingMemoryBound(to: if_data.self).pointee {
                interfaces[String(cString: entry.pointee.ifa_name)] = InterfaceByteCounters(
                    received: data.ifi_ibytes,
                    sent: data.ifi_obytes
                )
            }
            cursor = entry.pointee.ifa_next
        }
        return InterfaceCounterSample(uptime: ProcessInfo.processInfo.systemUptime, interfaces: interfaces)
    }

    private static func readCoreTicks() -> [CPUTicks]? {
        var processorCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &processorCount,
            &info,
            &infoCount
        ) == KERN_SUCCESS, let info else { return nil }
        defer {
            vm_deallocate(
                mach_task_self_,
                vm_address_t(bitPattern: info),
                vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride)
            )
        }

        return (0 ..< Int(processorCount)).map { core in
            let base = core * Int(CPU_STATE_MAX)
            func ticks(_ state: Int32) -> UInt64 {
                UInt64(UInt32(bitPattern: info[base + Int(state)]))
            }
            return CPUTicks(
                user: ticks(CPU_STATE_USER),
                system: ticks(CPU_STATE_SYSTEM),
                idle: ticks(CPU_STATE_IDLE),
                nice: ticks(CPU_STATE_NICE)
            )
        }
    }

    private static func readCPUTicks() -> CPUTicks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(
            MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride
        )

        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        return CPUTicks(
            user: UInt64(info.cpu_ticks.0),
            system: UInt64(info.cpu_ticks.1),
            idle: UInt64(info.cpu_ticks.2),
            nice: UInt64(info.cpu_ticks.3)
        )
    }
}
