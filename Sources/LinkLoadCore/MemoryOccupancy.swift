public enum PhysicalMemoryOccupancy {
    /// Returns physical RAM occupancy using Apple's `top` used-page formula.
    public static func reading(
        wiredPages: UInt64,
        inactivePages: UInt64,
        activePages: UInt64,
        compressorPages: UInt64,
        pageSizeBytes: UInt64,
        physicalMemoryBytes: UInt64
    ) -> LoadReading {
        guard pageSizeBytes > 0, physicalMemoryBytes > 0 else {
            return .unavailable
        }

        let (wiredAndInactive, firstAdditionOverflowed) = wiredPages
            .addingReportingOverflow(inactivePages)
        let (activeAndCompressor, secondAdditionOverflowed) = activePages
            .addingReportingOverflow(compressorPages)
        let (usedPages, finalAdditionOverflowed) = wiredAndInactive
            .addingReportingOverflow(activeAndCompressor)
        guard !firstAdditionOverflowed,
              !secondAdditionOverflowed,
              !finalAdditionOverflowed else {
            return .unavailable
        }

        let (usedBytes, multiplicationOverflowed) = usedPages
            .multipliedReportingOverflow(by: pageSizeBytes)
        guard !multiplicationOverflowed else { return .unavailable }

        let percentage = Double(usedBytes) / Double(physicalMemoryBytes) * 100
        return LoadReading.percentage(percentage)
    }
}
