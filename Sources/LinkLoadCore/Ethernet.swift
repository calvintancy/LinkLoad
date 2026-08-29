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

public enum WiredRouteState: Equatable, Sendable {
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

public struct EthernetAdapter: Equatable, Sendable, Identifiable {
    public var id: String { bsdName }

    public let displayName: String
    public let bsdName: String
    public let physicalLink: PhysicalLinkState
    public let addresses: [String]

    public init(
        displayName: String,
        bsdName: String,
        physicalLink: PhysicalLinkState,
        addresses: [String]
    ) {
        self.displayName = displayName
        self.bsdName = bsdName
        self.physicalLink = physicalLink
        self.addresses = addresses
    }
}

public struct EthernetSnapshot: Equatable, Sendable {
    public let adapters: [EthernetAdapter]
    public let route: WiredRouteState

    public init(adapters: [EthernetAdapter] = [], route: WiredRouteState = .unknown) {
        self.adapters = adapters
        self.route = route
    }

    public var aggregateLink: PhysicalLinkState {
        if adapters.contains(where: { $0.physicalLink == .connected }) {
            return .connected
        }
        if adapters.isEmpty || adapters.contains(where: { $0.physicalLink == .unknown }) {
            return .unknown
        }
        return .disconnected
    }

    public var primaryAdapter: EthernetAdapter? {
        adapters.first(where: { $0.physicalLink == .connected }) ?? adapters.first
    }
}
