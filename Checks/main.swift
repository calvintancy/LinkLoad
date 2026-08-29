import Foundation

private var failures: [String] = []

private func check(_ condition: @autoclosure () -> Bool, _ name: String) {
    if !condition() {
        failures.append(name)
    }
}

let previous = CPUTicks(user: 100, system: 50, idle: 200, nice: 10)
let current = CPUTicks(user: 120, system: 60, idle: 250, nice: 20)
check(
    abs((CPUTicks.utilization(from: previous, to: current) ?? 0) - 44.444_444) < 0.000_1,
    "CPU delta utilization"
)
check(CPUTicks.utilization(from: previous, to: previous) == nil, "CPU zero delta")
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

if failures.isEmpty {
    print("LinkLoad core checks passed (7 checks)")
} else {
    for failure in failures {
        print("FAIL: \(failure)")
    }
    exit(1)
}
