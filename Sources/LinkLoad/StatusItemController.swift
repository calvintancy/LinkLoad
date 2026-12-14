import AppKit
import Combine
import LinkLoadCore
import SwiftUI

@MainActor
final class StatusItemController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let hostingController: NSHostingController<StatusDetailView>
    private let launchAtLogin: LaunchAtLoginModel
    private let windowSnapping: WindowSnappingFeature
    private let topApps: TopAppsModel
    private var observation: AnyCancellable?
    private var renderedSymbolName: String?
    private var renderedTitle: String?
    private var renderedAccessibilityValue: String?

    init(
        store: StatusStore,
        launchAtLogin: LaunchAtLoginModel,
        windowSnapping: WindowSnappingFeature,
        topApps: TopAppsModel
    ) {
        self.launchAtLogin = launchAtLogin
        self.windowSnapping = windowSnapping
        self.topApps = topApps
        hostingController = NSHostingController(
            rootView: StatusDetailView(
                store: store,
                launchAtLogin: launchAtLogin,
                windowSnapping: windowSnapping,
                topApps: topApps
            )
        )
        super.init()

        popover.behavior = .transient
        popover.delegate = self
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        popover.contentSize = NSSize(width: 292, height: StatusPresentation.preferredPanelHeight)
        popover.contentViewController = hostingController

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

        if renderedSymbolName != presentation.networkSymbolName {
            let image = NSImage(
                systemSymbolName: presentation.networkSymbolName,
                accessibilityDescription: presentation.connectionDescription
            ) ?? NSImage(systemSymbolName: "network", accessibilityDescription: presentation.connectionDescription)
            image?.isTemplate = true
            button.image = image
            renderedSymbolName = presentation.networkSymbolName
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

    /// Shortens the panel on a short screen, so its top doesn't go off screen.
    private func fitPanel(to screen: NSScreen?) {
        let height = screen.map { StatusPresentation.panelHeight(visibleScreenHeight: $0.visibleFrame.height) }
            ?? StatusPresentation.preferredPanelHeight
        var view = hostingController.rootView
        view.height = height
        hostingController.rootView = view
        popover.contentSize = NSSize(width: 292, height: height)
    }

    @objc
    private func togglePopover(_ sender: Any?) {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            launchAtLogin.refresh()
            windowSnapping.refresh()
            fitPanel(to: button.window?.screen ?? NSScreen.main)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }
}

extension StatusItemController: NSPopoverDelegate {
    func popoverWillShow(_ notification: Notification) {
        topApps.start()
    }

    /// Also runs when the panel closes because the user clicked elsewhere.
    func popoverDidClose(_ notification: Notification) {
        topApps.stop()
    }
}
