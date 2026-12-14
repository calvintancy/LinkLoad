import AppKit
import LinkLoadCore
import SwiftUI

struct StatusDetailView: View {
    @ObservedObject var store: StatusStore
    @ObservedObject var launchAtLogin: LaunchAtLoginModel
    @ObservedObject var windowSnapping: WindowSnappingFeature
    let topApps: TopAppsModel
    /// Set to fit the screen each time the panel opens. The content scrolls.
    var height = StatusPresentation.preferredPanelHeight

    private var presentation: StatusPresentation {
        StatusPresentation(state: store.state)
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 16) {
                header
                if store.state.isSlowingDown {
                    slowingDownNotice
                }
                loadSection
                Divider()
                TopAppsSection(model: topApps)
                Divider()
                NetworkSection(
                    network: store.state.network,
                    throughput: store.state.throughput,
                    symbolName: presentation.networkSymbolName
                )
                Divider()
                windowSnappingSection
                Divider()
                launchAtLoginSection
                Divider()
                footer
            }
            .padding(16)
        }
        .frame(width: 292, height: height)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var header: some View {
        HStack(spacing: 9) {
            Image(systemName: "waveform.path.ecg")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 1) {
                Text("LinkLoad")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                Text("SYSTEM PULSE")
                    .font(.system(size: 9, weight: .medium))
                    .tracking(1.2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Circle()
                .fill(store.state.network.activeConnection?.physicalLink == .connected ? Color.green : Color.secondary)
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)
        }
    }

    private var slowingDownNotice: some View {
        Label(StatusPresentation.slowingDownNotice, systemImage: "thermometer")
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.orange)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var loadSection: some View {
        VStack(spacing: 13) {
            LoadRow(
                name: "CPU",
                reading: store.state.cpu,
                isLeader: presentation.dominantLoad.resource == .cpu,
                tint: .orange,
                cores: store.state.cpuCores,
                history: store.state.history.cpu
            )
            LoadRow(
                name: "GPU",
                reading: store.state.gpu.reading,
                isLeader: presentation.dominantLoad.resource == .gpu,
                tint: .blue,
                footnote: store.state.gpu.reading == .unavailable
                    ? store.state.gpu.coverageDescription
                    : nil,
                history: store.state.history.gpu
            )
            LoadRow(
                name: "RAM",
                reading: store.state.memory,
                isLeader: false,
                tint: store.state.memoryPressure.tint,
                footnote: store.state.memoryPressure.footnote,
                displaysTintWhenNotLeader: true,
                history: store.state.history.memory
            )
        }
    }

    private var launchAtLoginSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Launch at Login")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Picker(
                    "Launch at Login",
                    selection: Binding<Bool?>(
                        get: { launchAtLogin.state.selection },
                        set: { selection in
                            if let selection {
                                launchAtLogin.setEnabled(selection)
                            }
                        }
                    )
                ) {
                    if launchAtLogin.state.selection == nil {
                        Text("!")
                            .accessibilityLabel("Needs attention")
                            .tag(Optional<Bool>.none)
                    }
                    Text("Off").tag(Optional(false))
                    Text("On").tag(Optional(true))
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: launchAtLogin.state.selection == nil ? 116 : 92)
                .disabled(!launchAtLogin.state.canChange)
            }

            Text(launchAtLogin.state.statusDescription)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(2)

            if let errorMessage = launchAtLogin.state.errorMessage {
                Text("Couldn't update: \(errorMessage)")
                    .font(.system(size: 10))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var windowSnappingSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Window Snapping")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Picker(
                    "Window Snapping",
                    selection: Binding(
                        get: { windowSnapping.state.isEnabled },
                        set: { enabled in
                            windowSnapping.setEnabled(enabled)
                        }
                    )
                ) {
                    Text("Off").tag(false)
                    Text("On").tag(true)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 92)
            }

            Text(windowSnapping.state.statusDescription)
                .font(.system(size: 10))
                .foregroundStyle(windowSnapping.state.availability == .active ? Color.green : .secondary)

            Text(WindowSnappingFeature.shortcutDescription)
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(.tertiary)

            if windowSnapping.state.isEnabled,
               windowSnapping.state.permission == .required {
                Text("Grant access in Privacy & Security > Accessibility.")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Grant Access") {
                    windowSnapping.requestAccessibility()
                }
                .font(.system(size: 10, weight: .medium))
            }

            if windowSnapping.state.canRetryShortcuts {
                Button("Retry") {
                    windowSnapping.refresh()
                }
                .font(.system(size: 10, weight: .medium))
            }

            if let problem = windowSnapping.state.shortcutFailure {
                Text(problem.diagnosticDescription)
                    .font(.system(size: 9))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let problem = windowSnapping.state.lastActionFailure {
                Text("Last action: \(problem.diagnosticDescription)")
                    .font(.system(size: 9))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var footer: some View {
        HStack {
            Text("2-second load refresh")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
            Spacer()
            Button("Quit LinkLoad") {
                NSApplication.shared.terminate(nil)
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .medium))
        }
    }
}

private struct LoadRow: View {
    let name: String
    let reading: LoadReading
    let isLeader: Bool
    let tint: Color
    var footnote: String?
    var displaysTintWhenNotLeader = false
    var cores: [LoadReading] = []
    var history: [Int?] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(name)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isLeader ? .primary : .secondary)
                if isLeader {
                    Text("HIGHEST")
                        .font(.system(size: 8, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(tint)
                }
                Spacer()
                Text(reading.shortValue)
                    .font(.system(size: 17, weight: .semibold, design: .monospaced))
                    .contentTransition(.numericText())
            }

            progress

            historyStrip

            if let footnote {
                Text(footnote)
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    @ViewBuilder
    private var progress: some View {
        if !cores.isEmpty {
            coreSquares
        } else if let percentage = reading.percentage {
            // Drawn, not a ProgressView: the panel is never the key window, so macOS draws a
            // ProgressView grey and ignores its tint.
            GeometryReader { proxy in
                Capsule()
                    .fill(Color.secondary.opacity(0.12))
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(progressTint)
                            .frame(width: proxy.size.width * CGFloat(percentage) / 100)
                    }
            }
            .frame(height: 6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityValue(reading.accessibilityDescription(resource: name))
        } else {
            Capsule()
                .fill(Color.secondary.opacity(0.08))
                .overlay {
                    Capsule()
                        .stroke(
                            progressTint.opacity(0.7),
                            style: StrokeStyle(lineWidth: 1, dash: [3, 3])
                        )
                }
                .frame(height: 4)
                .accessibilityLabel(name)
                .accessibilityValue(reading.accessibilityDescription(resource: name))
        }
    }

    /// The last five minutes, faint, in the row's own colour.
    private var historyStrip: some View {
        ZStack {
            HistoryLine(values: history, capacity: LoadHistory.capacity)
                .fill(tint.opacity(0.18))
            HistoryLine(values: history, capacity: LoadHistory.capacity, filled: false)
                .stroke(tint.opacity(0.5), lineWidth: 1)
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }

    private var progressTint: Color {
        isLeader || displaysTintWhenNotLeader ? tint : .secondary.opacity(0.55)
    }

    private var coreSquares: some View {
        HStack(spacing: 3) {
            ForEach(cores.indices, id: \.self) { index in
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.secondary.opacity(0.12))
                    .overlay {
                        Rectangle()
                            .fill(progressTint)
                            .scaleEffect(
                                x: 1,
                                y: CGFloat(cores[index].percentage ?? 0) / 100,
                                anchor: .bottom
                            )
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 3))
            }
        }
        .frame(height: 16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name) cores")
        .accessibilityValue(cores.map(\.shortValue).joined(separator: ", "))
    }
}

private extension MemoryPressure {
    var tint: Color {
        switch self {
        case .normal: .green
        // A darker yellow than the system one, so the bar stays readable on a light background.
        case .warning: Color(red: 0.85, green: 0.65, blue: 0.0)
        case .critical: .red
        case .unknown: .purple
        }
    }
}
