import Foundation

public enum AXGlobalSpace: Sendable {}

public enum AppKitGlobalSpace: Sendable {}

public struct SnapRect<Space: Sendable>: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public init?(x: Double, y: Double, width: Double, height: Double) {
        guard x.isFinite,
              y.isFinite,
              width.isFinite,
              height.isFinite,
              width > 0,
              height > 0,
              (x + width).isFinite,
              (y + height).isFinite
        else {
            return nil
        }

        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var minX: Double { x }
    public var midX: Double { x + width / 2 }
    public var maxX: Double { x + width }
    public var minY: Double { y }
    public var midY: Double { y + height / 2 }
    public var maxY: Double { y + height }
}

public struct ScreenID: Hashable, Sendable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }
}

public struct ScreenGeometry: Equatable, Sendable {
    public let id: ScreenID
    public let frame: SnapRect<AppKitGlobalSpace>
    public let visibleFrame: SnapRect<AppKitGlobalSpace>

    public init(
        id: ScreenID,
        frame: SnapRect<AppKitGlobalSpace>,
        visibleFrame: SnapRect<AppKitGlobalSpace>
    ) {
        self.id = id
        self.frame = frame
        self.visibleFrame = visibleFrame
    }
}

public struct ScreenLayoutID: Equatable, Sendable {
    fileprivate let orderedScreens: [ScreenGeometry]

    public init(orderedScreens: [ScreenGeometry]) {
        self.orderedScreens = orderedScreens
    }
}

public struct ScreenLayout: Equatable, Sendable {
    public let screens: [ScreenGeometry]
    public let id: ScreenLayoutID

    public init?(screensInNSScreenOrder screens: [ScreenGeometry]) {
        guard !screens.isEmpty else { return nil }
        self.screens = screens
        id = ScreenLayoutID(orderedScreens: screens)
    }

    public func appKitFrame(
        fromAX frame: SnapRect<AXGlobalSpace>
    ) -> SnapRect<AppKitGlobalSpace> {
        reflect(frame, around: screens[0].frame.maxY)
    }

    public func axFrame(
        fromAppKit frame: SnapRect<AppKitGlobalSpace>
    ) -> SnapRect<AXGlobalSpace> {
        reflect(frame, around: screens[0].frame.maxY)
    }

    public func destinationScreen(
        forAXWindow frame: SnapRect<AXGlobalSpace>
    ) -> ScreenGeometry {
        let appKitWindow = appKitFrame(fromAX: frame)
        var greatestArea = 0.0
        var greatestIndex: Int?

        for (index, screen) in screens.enumerated() {
            let area = intersectionArea(appKitWindow, screen.frame)
            if area > greatestArea {
                greatestArea = area
                greatestIndex = index
            }
        }

        if let greatestIndex {
            return screens[greatestIndex]
        }

        let centerX = appKitWindow.midX
        let centerY = appKitWindow.midY
        var nearestIndex = 0
        var nearestDistance = Double.infinity
        for (index, screen) in screens.enumerated() {
            let dx: Double
            if centerX < screen.frame.minX {
                dx = screen.frame.minX - centerX
            } else if centerX > screen.frame.maxX {
                dx = centerX - screen.frame.maxX
            } else {
                dx = 0
            }

            let dy: Double
            if centerY < screen.frame.minY {
                dy = screen.frame.minY - centerY
            } else if centerY > screen.frame.maxY {
                dy = centerY - screen.frame.maxY
            } else {
                dy = 0
            }

            let distance = hypot(dx, dy)
            if distance < nearestDistance {
                nearestDistance = distance
                nearestIndex = index
            }
        }
        return screens[nearestIndex]
    }

    public func target(
        for placement: SnapPlacement,
        relativeToAXWindow frame: SnapRect<AXGlobalSpace>
    ) -> SnapRect<AXGlobalSpace> {
        let visibleFrame = destinationScreen(forAXWindow: frame).visibleFrame
        let appKitTarget: SnapRect<AppKitGlobalSpace>

        switch placement {
        case .maximized:
            appKitTarget = visibleFrame
        case let .half(side):
            appKitTarget = horizontalSlice(of: visibleFrame, side: side)
        case let .quarter(side, band):
            let half = horizontalSlice(of: visibleFrame, side: side)
            let y = band == .top ? half.midY : half.minY
            appKitTarget = SnapRect(
                x: half.x,
                y: y,
                width: half.width,
                height: half.height / 2
            )!
        }
        return axFrame(fromAppKit: appKitTarget)
    }

    private func reflect<Source: Sendable, Destination: Sendable>(
        _ frame: SnapRect<Source>,
        around flipY: Double
    ) -> SnapRect<Destination> {
        guard let reflected = SnapRect<Destination>(
            x: frame.x,
            y: flipY - frame.maxY,
            width: frame.width,
            height: frame.height
        ) else {
            preconditionFailure("Validated screen geometry produced an invalid reflection")
        }
        return reflected
    }

    private func intersectionArea<First: Sendable, Second: Sendable>(
        _ lhs: SnapRect<First>,
        _ rhs: SnapRect<Second>
    ) -> Double {
        let width = max(0, min(lhs.maxX, rhs.maxX) - max(lhs.minX, rhs.minX))
        let height = max(0, min(lhs.maxY, rhs.maxY) - max(lhs.minY, rhs.minY))
        return width * height
    }

    private func horizontalSlice(
        of frame: SnapRect<AppKitGlobalSpace>,
        side: HorizontalSide
    ) -> SnapRect<AppKitGlobalSpace> {
        SnapRect(
            x: side == .left ? frame.minX : frame.midX,
            y: frame.minY,
            width: frame.width / 2,
            height: frame.height
        )!
    }
}

public enum SnapCommand: CaseIterable, Equatable, Hashable, Sendable {
    case left
    case right
    case up
    case down
}

public enum HorizontalSide: Equatable, Sendable {
    case left
    case right
}

public enum VerticalBand: Equatable, Sendable {
    case top
    case bottom
}

public enum SnapPlacement: Equatable, Sendable {
    case half(HorizontalSide)
    case quarter(HorizontalSide, VerticalBand)
    case maximized

    public var armedSide: HorizontalSide? {
        switch self {
        case let .half(side), let .quarter(side, _):
            side
        case .maximized:
            nil
        }
    }

    /// Where a window goes when its app keeps a size of its own, such as a fixed
    /// width or a minimum size. It sits against the screen edges this placement's
    /// target touches and is centered on an axis where the target touches both.
    public func frame(
        keepingSizeOf window: SnapRect<AXGlobalSpace>,
        in target: SnapRect<AXGlobalSpace>
    ) -> SnapRect<AXGlobalSpace> {
        let x: Double
        let y: Double
        switch self {
        case let .half(side):
            x = side == .left ? target.minX : target.maxX - window.width
            y = target.midY - window.height / 2
        case let .quarter(side, band):
            x = side == .left ? target.minX : target.maxX - window.width
            y = band == .top ? target.minY : target.maxY - window.height
        case .maximized:
            x = target.midX - window.width / 2
            y = target.midY - window.height / 2
        }
        return SnapRect(x: x, y: y, width: window.width, height: window.height)!
    }
}

public struct SnapSession: Equatable, Sendable {
    public let original: SnapRect<AXGlobalSpace>
    public let expected: SnapRect<AXGlobalSpace>
    public let placement: SnapPlacement
    public let screenLayoutID: ScreenLayoutID

    public init(
        original: SnapRect<AXGlobalSpace>,
        expected: SnapRect<AXGlobalSpace>,
        placement: SnapPlacement,
        screenLayoutID: ScreenLayoutID
    ) {
        self.original = original
        self.expected = expected
        self.placement = placement
        self.screenLayoutID = screenLayoutID
    }
}

public enum SnapNoOperation: Equatable, Sendable {
    case nothingToRestore
    case alreadyAtTarget
}

public enum SnapCommit: Equatable, Sendable {
    case track(
        original: SnapRect<AXGlobalSpace>,
        placement: SnapPlacement,
        screenLayoutID: ScreenLayoutID
    )
    case clear

    /// The placement being snapped to, or nil when restoring a saved frame.
    public var placement: SnapPlacement? {
        switch self {
        case let .track(_, placement, _):
            placement
        case .clear:
            nil
        }
    }

    public func session(
        afterVerifiedFrame verifiedFrame: SnapRect<AXGlobalSpace>
    ) -> SnapSession? {
        switch self {
        case let .track(original, placement, screenLayoutID):
            SnapSession(
                original: original,
                expected: verifiedFrame,
                placement: placement,
                screenLayoutID: screenLayoutID
            )
        case .clear:
            nil
        }
    }
}

public struct SnapFrameChange: Equatable, Sendable {
    public let expectedSource: SnapRect<AXGlobalSpace>
    public let target: SnapRect<AXGlobalSpace>
    public let commit: SnapCommit
    public let fallbackSession: SnapSession?

    public init(
        expectedSource: SnapRect<AXGlobalSpace>,
        target: SnapRect<AXGlobalSpace>,
        commit: SnapCommit,
        fallbackSession: SnapSession?
    ) {
        self.expectedSource = expectedSource
        self.target = target
        self.commit = commit
        self.fallbackSession = fallbackSession
    }
}

public enum SnapDecision: Equatable, Sendable {
    case noOperation(session: SnapSession?, reason: SnapNoOperation)
    case setFrame(SnapFrameChange)
}

public enum WindowSnapEngine {
    public static let frameTolerance = 1.0

    public static func framesMatch(
        _ lhs: SnapRect<AXGlobalSpace>,
        _ rhs: SnapRect<AXGlobalSpace>,
        tolerance: Double = frameTolerance
    ) -> Bool {
        guard tolerance.isFinite, tolerance >= 0 else { return false }
        return abs(lhs.minX - rhs.minX) <= tolerance
            && abs(lhs.minY - rhs.minY) <= tolerance
            && abs(lhs.maxX - rhs.maxX) <= tolerance
            && abs(lhs.maxY - rhs.maxY) <= tolerance
    }

    public static func decide(
        command: SnapCommand,
        currentFrame: SnapRect<AXGlobalSpace>,
        sessionWindowMatchesFocusedWindow: Bool,
        session: SnapSession?,
        screens: ScreenLayout
    ) -> SnapDecision {
        let validSession: SnapSession?
        if let session,
           sessionWindowMatchesFocusedWindow,
           session.screenLayoutID == screens.id,
           framesMatch(session.expected, currentFrame) {
            validSession = session
        } else {
            validSession = nil
        }

        switch command {
        case .left:
            return placementDecision(
                .half(.left),
                currentFrame: currentFrame,
                session: validSession,
                screens: screens
            )
        case .right:
            return placementDecision(
                .half(.right),
                currentFrame: currentFrame,
                session: validSession,
                screens: screens
            )
        case .up:
            let placement: SnapPlacement
            if let side = validSession?.placement.armedSide {
                placement = .quarter(side, .top)
            } else {
                placement = .maximized
            }
            return placementDecision(
                placement,
                currentFrame: currentFrame,
                session: validSession,
                screens: screens
            )
        case .down:
            guard let validSession else {
                return .noOperation(session: nil, reason: .nothingToRestore)
            }

            switch validSession.placement {
            case let .half(side), let .quarter(side, .top):
                return placementDecision(
                    .quarter(side, .bottom),
                    currentFrame: currentFrame,
                    session: validSession,
                    screens: screens
                )
            case .quarter(_, .bottom), .maximized:
                return frameDecision(
                    target: validSession.original,
                    currentFrame: currentFrame,
                    commit: .clear,
                    fallbackSession: validSession
                )
            }
        }
    }

    public static func sessionAfterFailedWrite(
        fallback: SnapSession?,
        verifiedFinalFrame: SnapRect<AXGlobalSpace>?
    ) -> SnapSession? {
        guard let fallback,
              let verifiedFinalFrame,
              framesMatch(fallback.expected, verifiedFinalFrame)
        else {
            return nil
        }
        return SnapSession(
            original: fallback.original,
            expected: verifiedFinalFrame,
            placement: fallback.placement,
            screenLayoutID: fallback.screenLayoutID
        )
    }

    private static func placementDecision(
        _ placement: SnapPlacement,
        currentFrame: SnapRect<AXGlobalSpace>,
        session: SnapSession?,
        screens: ScreenLayout
    ) -> SnapDecision {
        let original = session?.original ?? currentFrame
        let target = screens.target(for: placement, relativeToAXWindow: currentFrame)
        let commit = SnapCommit.track(
            original: original,
            placement: placement,
            screenLayoutID: screens.id
        )
        return frameDecision(
            target: target,
            currentFrame: currentFrame,
            commit: commit,
            fallbackSession: session
        )
    }

    private static func frameDecision(
        target: SnapRect<AXGlobalSpace>,
        currentFrame: SnapRect<AXGlobalSpace>,
        commit: SnapCommit,
        fallbackSession: SnapSession?
    ) -> SnapDecision {
        if framesMatch(target, currentFrame) {
            return .noOperation(
                session: commit.session(afterVerifiedFrame: currentFrame),
                reason: .alreadyAtTarget
            )
        }
        return .setFrame(SnapFrameChange(
            expectedSource: currentFrame,
            target: target,
            commit: commit,
            fallbackSession: fallbackSession
        ))
    }
}
