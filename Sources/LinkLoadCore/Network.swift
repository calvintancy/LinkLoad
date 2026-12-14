import Foundation

public enum PhysicalLinkState: Equatable, Sendable {
    case connected
    case disconnected
    case unknown

    public var displayName: String {
        switch self {
        case .connected: "Connected"
        case .disconnected: "Disconnected"
        case .unknown: "Unknown"
        }
    }
}

public enum RouteState: Equatable, Sendable {
    case reachable
    case requiresConnection
    case unreachable
    case unknown

    public var displayName: String {
        switch self {
        case .reachable: "Reachable"
        case .requiresConnection: "Connection required"
        case .unreachable: "Not reachable"
        case .unknown: "Checking"
        }
    }
}

public enum NetworkAdapterKind: Equatable, Sendable {
    case ethernet
    case wifi

    public var displayName: String {
        switch self {
        case .ethernet: "Ethernet"
        case .wifi: "Wi-Fi"
        }
    }
}

public struct NetworkAdapter: Equatable, Sendable, Identifiable {
    public var id: String { bsdName }

    public let kind: NetworkAdapterKind
    public let displayName: String
    public let bsdName: String
    public let physicalLink: PhysicalLinkState
    public let addresses: [String]

    public init(
        kind: NetworkAdapterKind = .ethernet,
        displayName: String,
        bsdName: String,
        physicalLink: PhysicalLinkState,
        addresses: [String]
    ) {
        self.kind = kind
        self.displayName = displayName
        self.bsdName = bsdName
        self.physicalLink = physicalLink
        self.addresses = addresses
    }
}

public struct NetworkSnapshot: Equatable, Sendable {
    public var ethernet: [NetworkAdapter]
    public var wifi: NetworkAdapter?
    /// The interface macOS routes through, from `State:/Network/Global/IPv4` (else IPv6).
    public var primaryInterface: String?
    public var route: RouteState

    public init(
        ethernet: [NetworkAdapter] = [],
        wifi: NetworkAdapter? = nil,
        primaryInterface: String? = nil,
        route: RouteState = .unknown
    ) {
        self.ethernet = ethernet
        self.wifi = wifi
        self.primaryInterface = primaryInterface
        self.route = route
    }

    public var ethernetLink: PhysicalLinkState {
        if ethernet.contains(where: { $0.physicalLink == .connected }) {
            return .connected
        }
        if ethernet.isEmpty || ethernet.contains(where: { $0.physicalLink == .unknown }) {
            return .unknown
        }
        return .disconnected
    }

    public var primaryEthernet: NetworkAdapter? {
        ethernet.first(where: { $0.physicalLink == .connected }) ?? ethernet.first
    }

    /// The adapter macOS is using now. When the primary interface is something else, such as a
    /// VPN tunnel, this is the connected Ethernet or Wi-Fi adapter that carries it.
    public var activeConnection: NetworkAdapter? {
        if let primaryInterface,
           let primary = (ethernet + [wifi].compactMap { $0 }).first(where: { $0.bsdName == primaryInterface }) {
            return primary
        }
        if let connected = ethernet.first(where: { $0.physicalLink == .connected }) {
            return connected
        }
        return wifi?.physicalLink == .connected ? wifi : nil
    }
}

public extension NetworkAdapter {
    /// Thunderbolt Bridge's ports are Ethernet-type interfaces too, so names containing "Thunderbolt" are
    /// left out, unless macOS routes through the interface, as it does through a Thunderbolt dock's Ethernet.
    static func isListedEthernet(displayName: String, bsdName: String, primaryInterface: String?) -> Bool {
        bsdName == primaryInterface || !displayName.localizedCaseInsensitiveContains("Thunderbolt")
    }
}
