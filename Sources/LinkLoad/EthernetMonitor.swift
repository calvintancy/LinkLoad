import Dispatch
import Foundation
import LinkLoadCore
import Network
import SystemConfiguration

private func dynamicStoreDidChange(
    _ store: SCDynamicStore?,
    _ changedKeys: CFArray,
    _ info: UnsafeMutableRawPointer?
) {
    guard let info else { return }
    Unmanaged<EthernetMonitor>.fromOpaque(info).takeUnretainedValue().emitAdapters()
}

final class EthernetMonitor: @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.linkload.ethernet", qos: .utility)
    private let deliver: @Sendable (TelemetryEvent) -> Void
    private var dynamicStore: SCDynamicStore?
    private var pathMonitor: NWPathMonitor?
    private var running = false

    init(deliver: @escaping @Sendable (TelemetryEvent) -> Void) {
        self.deliver = deliver
    }

    func start() {
        queue.async { [weak self] in
            guard let self, !self.running else { return }
            self.running = true
            self.installDynamicStore()
            self.installPathMonitor()
            self.emitAdapters()
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self, self.running else { return }
            self.running = false
            self.pathMonitor?.cancel()
            self.pathMonitor = nil
            if let dynamicStore = self.dynamicStore {
                SCDynamicStoreSetDispatchQueue(dynamicStore, nil)
            }
            self.dynamicStore = nil
        }
    }

    fileprivate func emitAdapters() {
        guard running else { return }
        deliver(.ethernetAdapters(readAdapters()))
    }

    private func installDynamicStore() {
        var context = SCDynamicStoreContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )
        guard let store = SCDynamicStoreCreate(
            kCFAllocatorDefault,
            "app.linkload.ethernet" as CFString,
            dynamicStoreDidChange,
            &context
        ) else {
            return
        }

        let patterns = [
            "State:/Network/Interface/.*/Link",
            "State:/Network/Interface/.*/IPv4",
            "State:/Network/Interface/.*/IPv6",
        ] as CFArray
        guard SCDynamicStoreSetNotificationKeys(store, nil, patterns),
              SCDynamicStoreSetDispatchQueue(store, queue)
        else {
            return
        }
        dynamicStore = store
    }

    private func installPathMonitor() {
        let monitor = NWPathMonitor(requiredInterfaceType: .wiredEthernet)
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let route: WiredRouteState
            switch path.status {
            case .satisfied:
                route = .reachable
            case .requiresConnection:
                route = .requiresConnection
            case .unsatisfied:
                route = .unreachable
            @unknown default:
                route = .unknown
            }
            self.deliver(.wiredRoute(route))
            self.emitAdapters()
        }
        pathMonitor = monitor
        monitor.start(queue: queue)
    }

    private func readAdapters() -> [EthernetAdapter] {
        guard let interfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] else {
            return []
        }

        return interfaces.compactMap { interface in
            guard let interfaceType = SCNetworkInterfaceGetInterfaceType(interface),
                  interfaceType as String == kSCNetworkInterfaceTypeEthernet as String,
                  let bsdValue = SCNetworkInterfaceGetBSDName(interface)
            else {
                return nil
            }

            let bsdName = bsdValue as String
            let displayName = (SCNetworkInterfaceGetLocalizedDisplayName(interface) as String?) ?? "Ethernet"
            guard !displayName.localizedCaseInsensitiveContains("Thunderbolt") else {
                return nil
            }
            return EthernetAdapter(
                displayName: displayName,
                bsdName: bsdName,
                physicalLink: physicalLink(for: bsdName),
                addresses: addresses(for: bsdName)
            )
        }
        .sorted { lhs, rhs in
            if lhs.physicalLink != rhs.physicalLink {
                return linkRank(lhs.physicalLink) < linkRank(rhs.physicalLink)
            }
            return lhs.bsdName.localizedStandardCompare(rhs.bsdName) == .orderedAscending
        }
    }

    private func physicalLink(for bsdName: String) -> PhysicalLinkState {
        guard let dynamicStore,
              let dictionary = SCDynamicStoreCopyValue(
                dynamicStore,
                "State:/Network/Interface/\(bsdName)/Link" as CFString
              ) as? [String: Any],
              let active = dictionary[kSCPropNetLinkActive as String] as? Bool
        else {
            return .unknown
        }
        return active ? .connected : .disconnected
    }

    private func addresses(for bsdName: String) -> [String] {
        guard let dynamicStore else { return [] }
        var values: [String] = []
        for family in ["IPv4", "IPv6"] {
            guard let dictionary = SCDynamicStoreCopyValue(
                dynamicStore,
                "State:/Network/Interface/\(bsdName)/\(family)" as CFString
            ) as? [String: Any],
            let addresses = dictionary["Addresses"] as? [String]
            else {
                continue
            }
            values.append(contentsOf: addresses)
        }
        return Array(Set(values)).sorted()
    }

    private func linkRank(_ state: PhysicalLinkState) -> Int {
        switch state {
        case .connected: 0
        case .unknown: 1
        case .disconnected: 2
        }
    }
}
