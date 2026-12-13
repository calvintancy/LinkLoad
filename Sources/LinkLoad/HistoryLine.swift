import SwiftUI

/// Load history with the newest sample at the right edge. A missing reading breaks the line.
/// Filled, each run of readings becomes an area down to the baseline; unfilled, just its top edge.
struct HistoryLine: Shape {
    let values: [Int?]
    let capacity: Int
    var filled = true

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard capacity > 1 else { return path }
        let step = rect.width / CGFloat(capacity - 1)
        let firstSlot = capacity - values.count
        var run: [CGPoint] = []

        func finishRun() {
            defer { run = [] }
            guard run.count >= 2, let first = run.first, let last = run.last else { return }
            if filled {
                path.move(to: CGPoint(x: first.x, y: rect.maxY))
                run.forEach { path.addLine(to: $0) }
                path.addLine(to: CGPoint(x: last.x, y: rect.maxY))
                path.closeSubpath()
            } else {
                path.addLines(run)
            }
        }

        for (index, value) in values.enumerated() {
            guard let value else {
                finishRun()
                continue
            }
            let x = rect.minX + CGFloat(firstSlot + index) * step
            let y = rect.maxY - rect.height * CGFloat(min(100, max(0, value))) / 100
            run.append(CGPoint(x: x, y: y))
        }
        finishRun()
        return path
    }
}
