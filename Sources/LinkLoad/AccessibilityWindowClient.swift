import ApplicationServices
import Foundation
import LinkLoadCore

@MainActor
final class AccessibilityWindowClient {
    private static let postWriteAdjustmentTolerance = 8.0
    private static let enhancedUserInterfaceAttribute = "AXEnhancedUserInterface"

    struct FocusedWindow {
        fileprivate let element: AXUIElement
        let frame: SnapRect<AXGlobalSpace>
    }

    enum Trust {
        case trusted
        case required
    }

    enum FocusResult {
        case window(FocusedWindow)
        case noWindow
        case failed(WindowSnappingFeature.Problem)
    }

    enum Rollback: Equatable {
        case notNeeded
        case verified
        case failed(WindowSnappingFeature.Problem)
        case uncertain(WindowSnappingFeature.Problem)
    }

    struct WriteFailure: Equatable {
        let primary: WindowSnappingFeature.Problem
        let rollback: Rollback
        let finalFrame: SnapRect<AXGlobalSpace>?

        var presentationProblem: WindowSnappingFeature.Problem {
            switch rollback {
            case .notNeeded:
                primary
            case .verified:
                WindowSnappingFeature.Problem(
                    summary: "\(primary.summary); original frame restored",
                    diagnosticCode: primary.diagnosticCode
                )
            case let .failed(problem):
                WindowSnappingFeature.Problem(
                    summary: "\(primary.summary); rollback failed: \(problem.summary)",
                    diagnosticCode: primary.diagnosticCode ?? problem.diagnosticCode
                )
            case let .uncertain(problem):
                WindowSnappingFeature.Problem(
                    summary: "\(primary.summary); rollback is uncertain: \(problem.summary)",
                    diagnosticCode: primary.diagnosticCode ?? problem.diagnosticCode
                )
            }
        }
    }

    enum WriteResult {
        case verified(SnapRect<AXGlobalSpace>)
        case failed(WriteFailure)
    }

    func trust(prompt: Bool) -> Trust {
        let trusted: Bool
        if prompt {
            trusted = AXIsProcessTrustedWithOptions([
                "AXTrustedCheckOptionPrompt": true,
            ] as CFDictionary)
        } else {
            trusted = AXIsProcessTrusted()
        }
        return trusted ? .trusted : .required
    }

    func focusedWindow() -> FocusResult {
        guard trust(prompt: false) == .trusted else {
            return .failed(.init(summary: "Accessibility permission is required"))
        }

        let systemWide = AXUIElementCreateSystemWide()
        let applicationResult = copyElement(
            attribute: kAXFocusedApplicationAttribute as CFString,
            from: systemWide,
            absenceIsNormal: true
        )
        let application: AXUIElement
        switch applicationResult {
        case let .success(element):
            application = element
        case .absence:
            return .noWindow
        case let .failure(problem):
            return .failed(problem)
        }

        let windowResult = copyElement(
            attribute: kAXFocusedWindowAttribute as CFString,
            from: application,
            absenceIsNormal: true
        )
        let window: AXUIElement
        switch windowResult {
        case let .success(element):
            window = element
        case .absence:
            return .noWindow
        case let .failure(problem):
            return .failed(problem)
        }

        var processIdentifier: pid_t = 0
        let pidError = AXUIElementGetPid(window, &processIdentifier)
        guard pidError == .success else {
            return .failed(problem(
                summary: "Couldn't identify the focused window's application",
                error: pidError
            ))
        }
        guard processIdentifier != getpid() else { return .noWindow }

        var roleValue: CFTypeRef?
        let roleError = AXUIElementCopyAttributeValue(
            window,
            kAXRoleAttribute as CFString,
            &roleValue
        )
        guard roleError == .success else {
            return .failed(problem(
                summary: "Couldn't read the focused element's role",
                error: roleError
            ))
        }
        guard let role = roleValue as? String,
              role == kAXWindowRole as String
        else {
            return .noWindow
        }

        switch frame(of: window) {
        case let .success(frame):
            return .window(FocusedWindow(element: window, frame: frame))
        case let .failure(problem):
            return .failed(problem)
        }
    }

    func sameIdentity(_ lhs: FocusedWindow, _ rhs: FocusedWindow) -> Bool {
        CFEqual(lhs.element, rhs.element)
    }

    func setFrame(
        _ target: SnapRect<AXGlobalSpace>,
        placement: SnapPlacement?,
        expectedSource: SnapRect<AXGlobalSpace>,
        of stillFocusedWindow: FocusedWindow
    ) -> WriteResult {
        let resolved: FocusedWindow
        switch focusedWindow() {
        case let .window(window):
            resolved = window
        case .noWindow:
            return unchangedFailure(
                .init(summary: "The focused window changed before snapping"),
                finalFrame: nil
            )
        case let .failed(problem):
            return unchangedFailure(problem, finalFrame: nil)
        }

        guard sameIdentity(resolved, stillFocusedWindow) else {
            return unchangedFailure(
                .init(summary: "The focused window changed before snapping"),
                finalFrame: nil
            )
        }
        guard WindowSnapEngine.framesMatch(resolved.frame, expectedSource) else {
            return unchangedFailure(
                .init(summary: "The window frame changed before snapping"),
                finalFrame: resolved.frame
            )
        }

        if let problem = settableProblem(
            attribute: kAXPositionAttribute as CFString,
            name: "position",
            element: resolved.element
        ) {
            return unchangedFailure(problem, finalFrame: resolved.frame)
        }
        if let problem = settableProblem(
            attribute: kAXSizeAttribute as CFString,
            name: "size",
            element: resolved.element
        ) {
            return unchangedFailure(problem, finalFrame: resolved.frame)
        }

        let suspendedApplication = suspendEnhancedUserInterface(of: resolved.element)
        defer {
            if let suspendedApplication {
                AXUIElementSetAttributeValue(
                    suspendedApplication,
                    Self.enhancedUserInterfaceAttribute as CFString,
                    kCFBooleanTrue
                )
            }
        }

        if let primary = apply(target, to: resolved.element, stopAfterFailure: true) {
            return failedAfterMutation(
                primary: primary,
                original: expectedSource,
                element: resolved.element
            )
        }

        // Some apps keep a size of their own, such as the fixed width of System
        // Settings or a minimum size. Keep that size and move the window against
        // the target's screen edges; undo the move only if the app also refuses
        // that position. A restore has no placement and must land exactly.
        var expected = target
        var readBack = frame(of: resolved.element)
        if let placement,
           case let .success(actual) = readBack,
           abs(actual.width - target.width) > Self.postWriteAdjustmentTolerance
           || abs(actual.height - target.height) > Self.postWriteAdjustmentTolerance {
            expected = placement.frame(keepingSizeOf: actual, in: target)
            if let primary = setPosition(expected, on: resolved.element) {
                return failedAfterMutation(
                    primary: primary,
                    original: expectedSource,
                    element: resolved.element
                )
            }
            readBack = frame(of: resolved.element)
        }

        switch readBack {
        case let .success(actual) where WindowSnapEngine.framesMatch(
            actual,
            expected,
            tolerance: Self.postWriteAdjustmentTolerance
        ):
            return .verified(actual)
        case .success:
            return failedAfterMutation(
                primary: .init(summary: "The application adjusted the requested frame"),
                original: expectedSource,
                element: resolved.element
            )
        case let .failure(problem):
            return failedAfterMutation(
                primary: problem,
                original: expectedSource,
                element: resolved.element
            )
        }
    }

    private enum ElementCopyResult {
        case success(AXUIElement)
        case absence
        case failure(WindowSnappingFeature.Problem)
    }

    private func copyElement(
        attribute: CFString,
        from element: AXUIElement,
        absenceIsNormal: Bool
    ) -> ElementCopyResult {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, attribute, &value)
        if absenceIsNormal,
           error == .noValue || error == .attributeUnsupported {
            return .absence
        }
        guard error == .success else {
            return .failure(problem(
                summary: "Couldn't resolve the focused window",
                error: error
            ))
        }
        guard let value,
              CFGetTypeID(value) == AXUIElementGetTypeID()
        else {
            return .failure(.init(summary: "Accessibility returned an unexpected element type"))
        }
        return .success(unsafeDowncast(value, to: AXUIElement.self))
    }

    private func frame(
        of element: AXUIElement
    ) -> Result<SnapRect<AXGlobalSpace>, WindowSnappingFeature.Problem> {
        var positionValue: CFTypeRef?
        let positionError = AXUIElementCopyAttributeValue(
            element,
            kAXPositionAttribute as CFString,
            &positionValue
        )
        guard positionError == .success else {
            return .failure(problem(
                summary: "Couldn't read the window position",
                error: positionError
            ))
        }

        var sizeValue: CFTypeRef?
        let sizeError = AXUIElementCopyAttributeValue(
            element,
            kAXSizeAttribute as CFString,
            &sizeValue
        )
        guard sizeError == .success else {
            return .failure(problem(
                summary: "Couldn't read the window size",
                error: sizeError
            ))
        }

        guard let positionValue,
              CFGetTypeID(positionValue) == AXValueGetTypeID(),
              let sizeValue,
              CFGetTypeID(sizeValue) == AXValueGetTypeID()
        else {
            return .failure(.init(summary: "Accessibility returned invalid frame values"))
        }

        let positionAXValue = unsafeDowncast(positionValue, to: AXValue.self)
        let sizeAXValue = unsafeDowncast(sizeValue, to: AXValue.self)
        guard AXValueGetType(positionAXValue) == .cgPoint,
              AXValueGetType(sizeAXValue) == .cgSize
        else {
            return .failure(.init(summary: "Accessibility returned invalid frame value types"))
        }

        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionAXValue, .cgPoint, &position),
              AXValueGetValue(sizeAXValue, .cgSize, &size),
              let result = SnapRect<AXGlobalSpace>(
                  x: Double(position.x),
                  y: Double(position.y),
                  width: Double(size.width),
                  height: Double(size.height)
              )
        else {
            return .failure(.init(summary: "The focused window reported invalid geometry"))
        }
        return .success(result)
    }

    private func settableProblem(
        attribute: CFString,
        name: String,
        element: AXUIElement
    ) -> WindowSnappingFeature.Problem? {
        var settable = DarwinBoolean(false)
        let error = AXUIElementIsAttributeSettable(element, attribute, &settable)
        guard error == .success else {
            return problem(
                summary: "Couldn't check whether the window \(name) can change",
                error: error
            )
        }
        guard settable.boolValue else {
            return .init(summary: "The focused window's \(name) cannot be changed")
        }
        return nil
    }

    // Assistive tools and automation agents turn on AXEnhancedUserInterface,
    // which makes AppKit animate Accessibility frame writes. Back-to-back
    // writes then collide and the read-back sees an in-between frame, so it is
    // turned off for the write and back on afterwards. Setting it reports
    // kAXErrorNotImplemented even when the change takes effect.
    private func suspendEnhancedUserInterface(of window: AXUIElement) -> AXUIElement? {
        var processIdentifier: pid_t = 0
        guard AXUIElementGetPid(window, &processIdentifier) == .success else { return nil }
        let application = AXUIElementCreateApplication(processIdentifier)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            application,
            Self.enhancedUserInterfaceAttribute as CFString,
            &value
        ) == .success,
            value as? Bool == true
        else {
            return nil
        }
        AXUIElementSetAttributeValue(
            application,
            Self.enhancedUserInterfaceAttribute as CFString,
            kCFBooleanFalse
        )
        return application
    }

    private func apply(
        _ frame: SnapRect<AXGlobalSpace>,
        to element: AXUIElement,
        stopAfterFailure: Bool
    ) -> WindowSnappingFeature.Problem? {
        // Size first and last, as yabai does and Rectangle does by default. Moving
        // first can push a wide window past the screen edge, and Terminal then
        // sizes it wrongly.
        let operations: [() -> WindowSnappingFeature.Problem?] = [
            { self.setSize(frame, on: element) },
            { self.setPosition(frame, on: element) },
            { self.setSize(frame, on: element) },
        ]
        var firstFailure: WindowSnappingFeature.Problem?
        for operation in operations {
            if let problem = operation() {
                firstFailure = firstFailure ?? problem
                if stopAfterFailure { break }
            }
        }
        return firstFailure
    }

    private func setPosition(
        _ frame: SnapRect<AXGlobalSpace>,
        on element: AXUIElement
    ) -> WindowSnappingFeature.Problem? {
        var point = CGPoint(x: frame.x, y: frame.y)
        guard let value = AXValueCreate(.cgPoint, &point) else {
            return .init(summary: "Couldn't encode the requested window position")
        }
        let error = AXUIElementSetAttributeValue(
            element,
            kAXPositionAttribute as CFString,
            value
        )
        guard error == .success else {
            return problem(summary: "Couldn't set the window position", error: error)
        }
        return nil
    }

    private func setSize(
        _ frame: SnapRect<AXGlobalSpace>,
        on element: AXUIElement
    ) -> WindowSnappingFeature.Problem? {
        var size = CGSize(width: frame.width, height: frame.height)
        guard let value = AXValueCreate(.cgSize, &size) else {
            return .init(summary: "Couldn't encode the requested window size")
        }
        let error = AXUIElementSetAttributeValue(
            element,
            kAXSizeAttribute as CFString,
            value
        )
        guard error == .success else {
            return problem(summary: "Couldn't set the window size", error: error)
        }
        return nil
    }

    private func failedAfterMutation(
        primary: WindowSnappingFeature.Problem,
        original: SnapRect<AXGlobalSpace>,
        element: AXUIElement
    ) -> WriteResult {
        let rollbackWriteProblem = apply(original, to: element, stopAfterFailure: false)
        switch frame(of: element) {
        case let .success(finalFrame) where WindowSnapEngine.framesMatch(finalFrame, original):
            return .failed(WriteFailure(
                primary: primary,
                rollback: .verified,
                finalFrame: finalFrame
            ))
        case let .success(finalFrame):
            let rollbackProblem = rollbackWriteProblem ?? .init(
                summary: "The original frame was not restored"
            )
            return .failed(WriteFailure(
                primary: primary,
                rollback: .failed(rollbackProblem),
                finalFrame: finalFrame
            ))
        case let .failure(readProblem):
            let rollbackProblem = rollbackWriteProblem ?? readProblem
            return .failed(WriteFailure(
                primary: primary,
                rollback: .uncertain(rollbackProblem),
                finalFrame: nil
            ))
        }
    }

    private func unchangedFailure(
        _ problem: WindowSnappingFeature.Problem,
        finalFrame: SnapRect<AXGlobalSpace>?
    ) -> WriteResult {
        .failed(WriteFailure(
            primary: problem,
            rollback: .notNeeded,
            finalFrame: finalFrame
        ))
    }

    private func problem(
        summary: String,
        error: AXError
    ) -> WindowSnappingFeature.Problem {
        WindowSnappingFeature.Problem(
            summary: summary,
            diagnosticCode: error.rawValue
        )
    }
}
