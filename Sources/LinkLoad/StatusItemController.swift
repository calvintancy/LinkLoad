import AppKit
import Combine
import LinkLoadCore
import SwiftUI

@MainActor
final class StatusItemController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let launchAtLogin: LaunchAtLoginModel
    private let windowSnapping: WindowSnappingFeature
    private var observation: AnyCancellable?
    private var renderedLinkState: PhysicalLinkState?
    private var renderedTitle: String?
    private var renderedAccessibilityValue: String?

    init(
        store: StatusStore,
        launchAtLogin: LaunchAtLoginModel,
        windowSnapping: WindowSnappingFeature
    ) {
        self.launchAtLogin = launchAtLogin
        self.windowSnapping = windowSnapping
        super.init()

        popover.behavior = .transient
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        popover.contentSize = NSSize(width: 292, height: 650)
        popover.contentViewController = NSHostingController(
            rootView: StatusDetailView(
                store: store,
                launchAtLogin: launchAtLogin,
                windowSnapping: windowSnapping
            )
        )

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.imagePosition = .imageLeading
            button.imageScaling = .scaleProportionallyDown
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.setAccessibilityLabel(StatusPresentation.accessibilityLabel)
            button.setAccessibilityHelp(StatusPresentation.accessibilityHelp)
        }

        observation = store.$state
            .removeDuplicates()
            .sink { [weak self] state in
                self?.render(state)
            }
    }

    func dispose() {
        observation = nil
        popover.close()
        NSStatusBar.system.removeStatusItem(statusItem)
    }

    private func render(_ state: TelemetryState) {
        guard let button = statusItem.button else { return }
        let presentation = StatusPresentation(state: state)

        let linkState = state.ethernet.aggregateLink
        if renderedLinkState != linkState {
            let image = NSImage(
                systemSymbolName: presentation.ethernetSymbolName,
                accessibilityDescription: "Ethernet \(linkState.displayName.lowercased())"
            ) ?? NSImage(systemSymbolName: "network", accessibilityDescription: "Ethernet")
            image?.isTemplate = true
            button.image = image
            renderedLinkState = linkState
        }

        let title = " \(presentation.title)"
        if renderedTitle != title {
            button.title = title
            renderedTitle = title
        }

        if renderedAccessibilityValue != presentation.accessibilityValue {
            button.setAccessibilityValue(presentation.accessibilityValue)
            button.toolTip = presentation.accessibilityValue
            renderedAccessibilityValue = presentation.accessibilityValue
        }
    }

    @objc
    private func togglePopover(_ sender: Any?) {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            launchAtLogin.refresh()
            windowSnapping.refresh()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }
}
