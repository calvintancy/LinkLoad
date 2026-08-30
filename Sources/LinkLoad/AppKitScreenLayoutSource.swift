import AppKit
import LinkLoadCore

@MainActor
struct AppKitScreenLayoutSource {
    func current() -> Result<ScreenLayout, WindowSnappingFeature.Problem> {
        let screens = NSScreen.screens
        guard !screens.isEmpty else {
            return .failure(.init(summary: "No display geometry is available"))
        }

        var geometries: [ScreenGeometry] = []
        geometries.reserveCapacity(screens.count)
        for (index, screen) in screens.enumerated() {
            guard let frame = snapRect(screen.frame),
                  let visibleFrame = snapRect(screen.visibleFrame)
            else {
                return .failure(.init(summary: "A display reported invalid geometry"))
            }

            let number = screen.deviceDescription[
                NSDeviceDescriptionKey("NSScreenNumber")
            ] as? NSNumber
            let identifier = number?.uint32Value ?? UInt32(index)
            geometries.append(ScreenGeometry(
                id: ScreenID(rawValue: identifier),
                frame: frame,
                visibleFrame: visibleFrame
            ))
        }

        guard let layout = ScreenLayout(screensInNSScreenOrder: geometries) else {
            return .failure(.init(summary: "No display geometry is available"))
        }
        return .success(layout)
    }

    private func snapRect(
        _ rect: NSRect
    ) -> SnapRect<AppKitGlobalSpace>? {
        SnapRect(
            x: Double(rect.origin.x),
            y: Double(rect.origin.y),
            width: Double(rect.size.width),
            height: Double(rect.size.height)
        )
    }
}
