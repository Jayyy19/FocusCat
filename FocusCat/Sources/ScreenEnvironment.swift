import AppKit
import CoreGraphics

struct SurfaceLedge {
    let minX: CGFloat
    let maxX: CGFloat
    let y: CGFloat
    let isDockOrFloor: Bool
}

final class ScreenEnvironment {
    static let shared = ScreenEnvironment()
    private init() {}

    func screen(containing point: NSPoint) -> NSScreen {
        for s in NSScreen.screens {
            if s.frame.contains(point) {
                return s
            }
        }
        return NSScreen.main ?? NSScreen.screens.first!
    }

    /// Returns the floor/taskbar (Dock) Y coordinate in AppKit screen coordinates for the given screen.
    func dockFloorY(for screen: NSScreen) -> CGFloat {
        // When the Dock is at the bottom, visibleFrame.minY sits right on top of the Dock.
        // If Dock is auto-hidden or on left/right, visibleFrame.minY == frame.minY.
        return screen.visibleFrame.minY
    }

    /// Returns a cozy spot on the Dock/taskbar for sleeping.
    func preferredDockSleepSpot(for screen: NSScreen, petSize: CGFloat) -> NSPoint {
        let vis = screen.visibleFrame
        let floorY = dockFloorY(for: screen)
        // Pick a comfortable spot near the middle-right or middle-left of the Dock area
        let minX = vis.minX + petSize * 0.6
        let maxX = vis.maxX - petSize * 0.6
        let x = CGFloat.random(in: min(minX, maxX)...max(minX, maxX))
        return NSPoint(x: x, y: floorY)
    }

    func walkableBounds(for screen: NSScreen, petSize: CGFloat) -> (minX: CGFloat, maxX: CGFloat, minY: CGFloat, maxY: CGFloat) {
        let vis = screen.visibleFrame
        let half = petSize * 0.35
        return (
            minX: vis.minX + half,
            maxX: vis.maxX - half,
            minY: vis.minY,
            maxY: vis.maxY - petSize * 0.85
        )
    }

    /// Discovers top edges of visible normal application windows on the primary/current screen.
    func windowTopLedges(on screen: NSScreen, petSize: CGFloat) -> [SurfaceLedge] {
        guard let primary = NSScreen.screens.first else { return [] }
        let primaryHeight = primary.frame.maxY

        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }

        let myPID = ProcessInfo.processInfo.processIdentifier
        let vis = screen.visibleFrame
        var ledges: [SurfaceLedge] = []

        for win in list {
            guard let layer = win[kCGWindowLayer as String] as? Int, layer == 0 else { continue }
            if let pid = win[kCGWindowOwnerPID as String] as? Int32, pid == myPID { continue }
            guard let boundsDict = win[kCGWindowBounds as String] as? NSDictionary,
                  let cgRect = CGRect(dictionaryRepresentation: boundsDict) else { continue }

            // Ignore tiny utility/menu windows
            if cgRect.width < petSize * 1.4 || cgRect.height < 80 { continue }

            // Convert CG top-left origin to AppKit bottom-left origin
            let appKitTopY = primaryHeight - cgRect.minY
            let appKitX = cgRect.minX
            let appKitMaxX = cgRect.maxX

            // Must be within visible screen and leave enough headroom for the cat
            if appKitTopY > vis.minY + 40 && appKitTopY < vis.maxY - petSize * 0.75 &&
               appKitMaxX > vis.minX + petSize && appKitX < vis.maxX - petSize {
                ledges.append(SurfaceLedge(
                    minX: max(vis.minX + petSize * 0.4, appKitX + petSize * 0.4),
                    maxX: min(vis.maxX - petSize * 0.4, appKitMaxX - petSize * 0.4),
                    y: appKitTopY,
                    isDockOrFloor: false
                ))
            }
        }
        return ledges
    }
}
