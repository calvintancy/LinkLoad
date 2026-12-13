/// The last five minutes of load readings: 150 samples at 2 seconds, oldest first.
public struct LoadHistory: Equatable, Sendable {
    public static let capacity = 150

    /// nil where the reading was warming up or unavailable.
    public private(set) var cpu: [Int?] = []
    public private(set) var gpu: [Int?] = []
    public private(set) var memory: [Int?] = []

    public init() {}

    public mutating func append(_ snapshot: SystemLoadSnapshot) {
        Self.append(snapshot.cpu.percentage, to: &cpu)
        Self.append(snapshot.gpu.reading.percentage, to: &gpu)
        Self.append(snapshot.memory.percentage, to: &memory)
    }

    private static func append(_ value: Int?, to values: inout [Int?]) {
        values.append(value)
        if values.count > capacity {
            values.removeFirst(values.count - capacity)
        }
    }
}
