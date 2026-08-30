import Darwin
import Dispatch
import LinkLoadCore

final class SystemLoadMonitor: @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.linkload.system-load", qos: .utility)
    private let deliver: @Sendable (TelemetryEvent) -> Void
    private var timer: DispatchSourceTimer?
    private var cpuCalculator = CPULoadCalculator()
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
        let gpu = gpuReader.read()
        let memory = memoryReader.read()
        deliver(.load(SystemLoadSnapshot(cpu: cpu, gpu: gpu, memory: memory)))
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
