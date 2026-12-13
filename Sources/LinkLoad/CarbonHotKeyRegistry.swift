import Carbon
import LinkLoadCore

private let linkLoadHotKeySignature: OSType = 0x4C4C_534E

enum WindowSnapShortcut {
    enum Modifier: String, CaseIterable, Sendable {
        case control = "Control"
        case option = "Option"
        case command = "Command"
    }

    static let keyDisplayName = "Arrow"
    static let displayDescription =
        (Modifier.allCases.map(\.rawValue) + [keyDisplayName])
            .joined(separator: " + ")
}

private extension WindowSnapShortcut.Modifier {
    var carbonFlag: UInt32 {
        switch self {
        case .control: UInt32(controlKey)
        case .option: UInt32(optionKey)
        case .command: UInt32(cmdKey)
        }
    }
}

private extension WindowSnapShortcut {
    static var carbonModifierFlags: UInt32 {
        Modifier.allCases.reduce(0) { $0 | $1.carbonFlag }
    }
}

private func linkLoadCarbonHotKeyHandler(
    _ nextHandler: EventHandlerCallRef?,
    _ event: EventRef?,
    _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event, let userData else { return OSStatus(eventNotHandledErr) }
    let eventAddress = UInt(bitPattern: event)
    let userDataAddress = UInt(bitPattern: userData)
    return MainActor.assumeIsolated {
        guard let isolatedEvent = OpaquePointer(bitPattern: eventAddress),
              let isolatedUserData = UnsafeMutableRawPointer(bitPattern: userDataAddress)
        else {
            return OSStatus(eventNotHandledErr)
        }
        return Unmanaged<CarbonHotKeyRegistry>
            .fromOpaque(isolatedUserData)
            .takeUnretainedValue()
            .handle(event: isolatedEvent)
    }
}

@MainActor
final class CarbonHotKeyRegistry {
    enum AcquireResult {
        case acquired
        case conflict
        case failed(WindowSnappingFeature.Problem)
    }

    struct Calls {
        let installHandler: (UnsafeMutableRawPointer) -> (OSStatus, EventHandlerRef?)
        let registerHotKey: (UInt32, EventHotKeyID) -> (OSStatus, EventHotKeyRef?)
        let unregisterHotKey: (EventHotKeyRef) -> OSStatus
        let removeHandler: (EventHandlerRef) -> OSStatus

        @MainActor static let live = Calls(
            installHandler: { context in
                var eventType = EventTypeSpec(
                    eventClass: OSType(kEventClassKeyboard),
                    eventKind: UInt32(kEventHotKeyPressed)
                )
                var handler: EventHandlerRef?
                let status = InstallEventHandler(
                    GetApplicationEventTarget(),
                    linkLoadCarbonHotKeyHandler,
                    1,
                    &eventType,
                    context,
                    &handler
                )
                return (status, handler)
            },
            registerHotKey: { keyCode, identifier in
                var reference: EventHotKeyRef?
                let status = RegisterEventHotKey(
                    keyCode,
                    WindowSnapShortcut.carbonModifierFlags,
                    identifier,
                    GetApplicationEventTarget(),
                    OptionBits(kEventHotKeyExclusive),
                    &reference
                )
                return (status, reference)
            },
            unregisterHotKey: { UnregisterEventHotKey($0) },
            removeHandler: { RemoveEventHandler($0) }
        )
    }

    private struct Registration {
        let command: SnapCommand
        let reference: EventHotKeyRef
    }

    private static let specifications: [(SnapCommand, UInt32, UInt32)] = [
        (.left, UInt32(kVK_LeftArrow), 1),
        (.right, UInt32(kVK_RightArrow), 2),
        (.up, UInt32(kVK_UpArrow), 3),
        (.down, UInt32(kVK_DownArrow), 4),
    ]

    private let calls: Calls
    private var handler: EventHandlerRef?
    private var registrations: [Registration] = []
    private var delivery: ((SnapCommand) -> Void)?
    private var generation: UInt64 = 0
    private var committedGeneration: UInt64?

    init(calls: Calls = .live) {
        self.calls = calls
    }

    var isAcquired: Bool {
        committedGeneration == generation
            && handler != nil
            && registrations.count == Self.specifications.count
    }

    var cleanupDebtCount: Int {
        isAcquired ? 0 : registrations.count + (handler == nil ? 0 : 1)
    }

    func acquire(deliver: @escaping (SnapCommand) -> Void) -> AcquireResult {
        if isAcquired {
            self.delivery = deliver
            return .acquired
        }

        disableDelivery()
        if !registrations.isEmpty || handler != nil,
           let cleanupProblem = cleanResources() {
            return .failed(cleanupProblem)
        }

        generation &+= 1
        let attemptedGeneration = generation
        let context = Unmanaged.passUnretained(self).toOpaque()
        let (handlerStatus, newHandler) = calls.installHandler(context)
        guard handlerStatus == noErr, let newHandler else {
            if let newHandler {
                handler = newHandler
                let cleanupProblem = cleanResources()
                return .failed(combine(
                    primary: problem(
                        summary: "Couldn't install the shortcut handler",
                        status: handlerStatus
                    ),
                    cleanup: cleanupProblem
                ))
            }
            return .failed(problem(
                summary: handlerStatus == noErr
                    ? "The shortcut handler returned no resource"
                    : "Couldn't install the shortcut handler",
                status: handlerStatus == noErr ? nil : handlerStatus
            ))
        }

        handler = newHandler
        for (command, keyCode, identifier) in Self.specifications {
            let hotKeyID = EventHotKeyID(
                signature: linkLoadHotKeySignature,
                id: identifier
            )
            let (status, reference) = calls.registerHotKey(keyCode, hotKeyID)
            guard status == noErr, let reference else {
                if let reference {
                    registrations.append(Registration(command: command, reference: reference))
                }
                let primary: WindowSnappingFeature.Problem
                if status == eventHotKeyExistsErr {
                    primary = problem(
                        summary: "The fixed shortcut is already in use",
                        status: status
                    )
                } else {
                    primary = problem(
                        summary: status == noErr
                            ? "Shortcut registration returned no resource"
                            : "Couldn't register the fixed shortcut",
                        status: status == noErr ? nil : status
                    )
                }
                let cleanupProblem = cleanResources()
                if let cleanupProblem {
                    return .failed(combine(primary: primary, cleanup: cleanupProblem))
                }
                return status == eventHotKeyExistsErr ? .conflict : .failed(primary)
            }
            registrations.append(Registration(command: command, reference: reference))
        }

        guard registrations.count == Self.specifications.count else {
            let primary = WindowSnappingFeature.Problem(
                summary: "The shortcut set was incomplete"
            )
            return .failed(combine(primary: primary, cleanup: cleanResources()))
        }

        self.delivery = deliver
        committedGeneration = attemptedGeneration
        return .acquired
    }

    @discardableResult
    func release() -> WindowSnappingFeature.Problem? {
        disableDelivery()
        return cleanResources()
    }

    fileprivate func handle(event: EventRef) -> OSStatus {
        guard GetEventClass(event) == kEventClassKeyboard,
              GetEventKind(event) == kEventHotKeyPressed
        else {
            return OSStatus(eventNotHandledErr)
        }

        var identifier = EventHotKeyID()
        let status = GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &identifier
        )
        guard status == noErr,
              identifier.signature == linkLoadHotKeySignature,
              let command = Self.command(for: identifier.id)
        else {
            return OSStatus(eventNotHandledErr)
        }

        guard isAcquired, let delivery else {
            return noErr
        }
        delivery(command)
        return noErr
    }

    private static func command(for identifier: UInt32) -> SnapCommand? {
        specifications.first(where: { $0.2 == identifier })?.0
    }

    private func disableDelivery() {
        generation &+= 1
        committedGeneration = nil
        delivery = nil
    }

    private func cleanResources() -> WindowSnappingFeature.Problem? {
        var retained: [Registration] = []
        var firstFailure: OSStatus?
        for registration in registrations.reversed() {
            let status = calls.unregisterHotKey(registration.reference)
            if status != noErr {
                retained.append(registration)
                firstFailure = firstFailure ?? status
            }
        }
        registrations = retained.reversed()

        if registrations.isEmpty, let handler {
            let status = calls.removeHandler(handler)
            if status == noErr {
                self.handler = nil
            } else {
                firstFailure = firstFailure ?? status
            }
        }

        guard let firstFailure else { return nil }
        return problem(
            summary: "Couldn't release all shortcut resources",
            status: firstFailure
        )
    }

    private func problem(
        summary: String,
        status: OSStatus?
    ) -> WindowSnappingFeature.Problem {
        WindowSnappingFeature.Problem(
            summary: summary,
            diagnosticCode: status
        )
    }

    private func combine(
        primary: WindowSnappingFeature.Problem,
        cleanup: WindowSnappingFeature.Problem?
    ) -> WindowSnappingFeature.Problem {
        guard let cleanup else { return primary }
        return WindowSnappingFeature.Problem(
            summary: "\(primary.summary); \(cleanup.summary.lowercased())",
            diagnosticCode: primary.diagnosticCode ?? cleanup.diagnosticCode
        )
    }
}
