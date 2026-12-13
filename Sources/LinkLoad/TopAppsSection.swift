import LinkLoadCore
import SwiftUI

struct TopAppsSection: View {
    @ObservedObject var model: TopAppsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Top apps")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Picker("Top apps", selection: $model.metric) {
                    Text("CPU").tag(TopAppsMetric.cpu)
                    Text("Memory").tag(TopAppsMetric.memory)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 120)
            }

            let ranked = TopAppsCalculator.top(model.apps, by: model.metric)
            if ranked.isEmpty || (model.metric == .cpu && model.apps.allSatisfy { $0.cpuPercent == nil }) {
                Text("Measuring…")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(ranked) { app in
                    HStack(spacing: 7) {
                        Image(nsImage: model.icon(for: app))
                            .resizable()
                            .frame(width: 16, height: 16)
                            .accessibilityHidden(true)
                        Text(app.name)
                            .font(.system(size: 11))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Text(model.metric == .cpu ? app.cpuText : app.memoryText)
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
