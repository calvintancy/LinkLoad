import AppKit
import Combine
import LinkLoadCore
import SwiftUI

@MainActor
final class StatusItemController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private var observation: AnyCancellable?

    init(store: StatusStore) {
        super.init()

        popover.behavior = .transient
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        popover.contentSize = NSSize(width: 292, height: 390)
        popover.contentViewController = NSHostingController(rootView: StatusDetailView(store: store))

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.imagePosition = .imageLeading
            button.imageScaling = .scaleProportionallyDown
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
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

        let image = NSImage(
            systemSymbolName: presentation.ethernetSymbolName,
            accessibilityDescription: "Ethernet \(state.ethernet.aggregateLink.displayName.lowercased())"
        ) ?? NSImage(systemSymbolName: "network", accessibilityDescription: "Ethernet")
        image?.isTemplate = true

        button.image = image
        button.title = " \(presentation.title)"
        button.setAccessibilityLabel(StatusPresentation.accessibilityLabel)
        button.setAccessibilityValue(presentation.accessibilityValue)
        button.setAccessibilityHelp(StatusPresentation.accessibilityHelp)
        button.toolTip = presentation.accessibilityValue
    }

    @objc
    private func togglePopover(_ sender: Any?) {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }
}
