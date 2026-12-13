import LinkLoadCore
import SwiftUI

struct NetworkSection: View {
    let network: NetworkSnapshot
    let throughput: NetworkThroughput
    let symbolName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Network", systemImage: symbolName)
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(network.route.displayName)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(network.route.color)
            }

            activeConnectionLine

            if let primaryEthernet = network.primaryEthernet {
                AdapterRow(adapter: primaryEthernet)
                let additionalCount = network.ethernet.count - 1
                if additionalCount > 0 {
                    Text("\(additionalCount) other Ethernet adapter\(additionalCount == 1 ? "" : "s")")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 16)
                }
            }

            if let wifi = network.wifi {
                AdapterRow(adapter: wifi)
            }

            if network.ethernet.isEmpty, network.wifi == nil {
                Text("No network adapter detected")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// The connection macOS is using now.
    private var activeConnectionLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let active = network.activeConnection {
                Text(active.kind.displayName)
                    .font(.system(size: 11, weight: .medium))
                Text(active.bsdName)
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            } else {
                Text("Not connected")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let speed = throughput.text {
                Text(speed)
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct AdapterRow: View {
    let adapter: NetworkAdapter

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

private extension RouteState {
    var color: Color {
        switch self {
        case .reachable: .green
        case .requiresConnection: .orange
        case .unreachable: .red
        case .unknown: .secondary
        }
    }
}
