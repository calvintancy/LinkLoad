import AppKit
import LinkLoadCore
import SwiftUI

struct StatusDetailView: View {
    @ObservedObject var store: StatusStore
    @ObservedObject var launchAtLogin: LaunchAtLoginModel
    @ObservedObject var windowSnapping: WindowSnappingFeature

    private var presentation: StatusPresentation {
        StatusPresentation(state: store.state)
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 16) {
                header
                loadSection
                Divider()
                ethernetSection
                Divider()
                windowSnappingSection
                Divider()
                launchAtLoginSection
                Divider()
                footer
            }
            .padding(16)
        }
        .frame(width: 292, height: 650)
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
                .fill(store.state.ethernet.aggregateLink == .connected ? Color.green : Color.secondary)
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)
        }
    }

    private var loadSection: some View {
        VStack(spacing: 13) {
            LoadRow(
                name: "CPU",
                reading: store.state.cpu,
                isLeader: presentation.dominantLoad.resource == .cpu,
                tint: .orange,
                cores: store.state.cpuCores
            )
            LoadRow(
                name: "GPU",
                reading: store.state.gpu.reading,
                isLeader: presentation.dominantLoad.resource == .gpu,
                tint: .blue,
                footnote: store.state.gpu.reading == .unavailable
                    ? store.state.gpu.coverageDescription
                    : nil
            )
            LoadRow(
                name: "RAM",
                reading: store.state.memory,
                isLeader: false,
                tint: .purple,
                displaysTintWhenNotLeader: true
            )
        }
    }

    private var ethernetSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Ethernet", systemImage: presentation.ethernetSymbolName)
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(store.state.ethernet.route.displayName)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(routeColor)
            }

            if let primaryAdapter = store.state.ethernet.primaryAdapter {
                AdapterRow(adapter: primaryAdapter)
                let additionalCount = store.state.ethernet.adapters.count - 1
                if additionalCount > 0 {
                    Text("\(additionalCount) other Ethernet adapter\(additionalCount == 1 ? "" : "s")")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 16)
                }
            } else {
                Text("No Ethernet adapter detected")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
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

    private var routeColor: Color {
        switch store.state.ethernet.route {
        case .reachable: .green
        case .requiresConnection: .orange
        case .unreachable: .red
        case .unknown: .secondary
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
            ProgressView(value: Double(percentage), total: 100)
                .progressViewStyle(.linear)
                .tint(progressTint)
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

private struct AdapterRow: View {
    let adapter: EthernetAdapter

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: adapter.physicalLink == .connected ? "circle.fill" : "circle")
                .font(.system(size: 7))
                .foregroundStyle(adapter.physicalLink == .connected ? Color.green : Color.secondary)
                .padding(.top, 4)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(adapter.displayName)
                        .lineLimit(1)
                    Spacer()
                    Text(adapter.bsdName)
                        .foregroundStyle(.tertiary)
                }
                .font(.system(size: 11, weight: .medium))

                Text(adapter.addresses.isEmpty ? adapter.physicalLink.displayName : adapter.addresses.joined(separator: "  ·  "))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(adapter.displayName), \(adapter.bsdName), \(adapter.physicalLink.displayName)")
    }
}
