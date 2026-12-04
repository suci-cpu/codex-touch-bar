import AppKit
import ApplicationServices

struct DockBarLayout: Equatable {
    static let cardGap: CGFloat = 4
    static let maximumCardWidth: CGFloat = 180
    private static let minimumCardWidth: CGFloat = 132

    let dock: CGRect
    let quota: CGRect
    let left: CGRect
    let right: CGRect
    let leftCount: Int
    let rightCount: Int

    static func make(screen: CGRect, dock: CGRect, hovering previous: Self? = nil) -> Self? {
        guard screen.contains(CGPoint(x: dock.midX, y: dock.midY)),
              dock.width > dock.height, dock.height >= 12,
              dock.minY < screen.minY + 18 else { return nil }
        let inset: CGFloat = 8
        let leftWidth = max(0, dock.minX - screen.minX - 2 * inset)
        let rightWidth = max(0, screen.maxX - dock.maxX - 2 * inset)
        let height = min(44, max(28, dock.maxY - screen.minY - 4))
        let y = screen.minY + 2
        let quotaWidth = min(144, leftWidth)
        let quota = CGRect(x: screen.minX + inset, y: y, width: quotaWidth, height: height)
        let left = CGRect(x: quota.maxX + 5, y: y, width: max(0, leftWidth - quotaWidth - 5), height: height)
        let right = CGRect(x: dock.maxX + inset, y: y, width: rightWidth, height: height)
        func visibleSlots(_ width: CGFloat, previousCount: Int?) -> Int {
            let capacity = Int((width + cardGap) / (minimumCardWidth + cardGap))
            // Keep the same cards under the pointer while the Dock magnifies,
            // dropping a slot only when it can no longer fit at readable width.
            if let previousCount, previousCount > 0 { return min(previousCount, capacity) }
            let compact = Int(ceil((width + cardGap) / (maximumCardWidth + cardGap)))
            return min(compact, capacity)
        }
        return Self(dock: dock, quota: quota, left: left, right: right,
                    leftCount: min(3, visibleSlots(left.width, previousCount: previous?.leftCount)),
                    rightCount: visibleSlots(right.width, previousCount: previous?.rightCount))
    }
}

@MainActor
enum DockBarGeometry {
    // CoreDock uses global top-left coordinates and reports the Dock background
    // across processes. Resolve the optional symbol at runtime for OS compatibility.
    private typealias ReadRect = @convention(c) (UnsafeMutablePointer<CGRect>) -> Void
    private static let readRect: ReadRect? = {
        guard let lib = dlopen("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_LAZY),
              let symbol = dlsym(lib, "CoreDockGetRect") else { return nil }
        return unsafeBitCast(symbol, to: ReadRect.self)
    }()

    static func layout(previous: DockBarLayout?) -> DockBarLayout? {
        let screens = NSScreen.screens
        guard let primary = screens.first else { return nil }
        var rect = CGRect.null
        readRect?(&rect)
        if rect.isNull || rect.isEmpty { rect = accessibilityFrame() ?? .null }
        guard !rect.isNull, rect.width.isFinite, rect.height.isFinite else { return nil }
        let dock = CGRect(x: rect.minX, y: primary.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
        guard let screen = screens.first(where: { $0.frame.contains(CGPoint(x: dock.midX, y: dock.midY)) }),
              !NSApp.currentSystemPresentationOptions.contains(.hideDock) else { return nil }
        // A fully hidden Dock can retain its last bounds. On an unreserved
        // bottom edge show the panels only while the Dock is revealed.
        if screen.visibleFrame.minY - screen.frame.minY < 3,
           !dock.contains(NSEvent.mouseLocation) { return nil }
        if NSApp.currentSystemPresentationOptions.contains(.fullScreen),
           screen.visibleFrame.minY - screen.frame.minY < 3 { return nil }
        let hover = previous.flatMap { old in
            old.dock.intersects(dock) && dock.insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation) ? old : nil
        }
        return DockBarLayout.make(screen: screen.frame, dock: dock, hovering: hover)
    }

    private static func accessibilityFrame() -> CGRect? {
        guard AXIsProcessTrusted(), let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
            var result: CFTypeRef?
            return AXUIElementCopyAttributeValue(element, key as CFString, &result) == .success ? result : nil
        }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        guard let children = attribute(app, kAXChildrenAttribute) as? [AXUIElement],
              let list = children.first(where: { attribute($0, kAXRoleAttribute) as? String == "AXList" }),
              let pos = attribute(list, kAXPositionAttribute), let size = attribute(list, kAXSizeAttribute),
              CFGetTypeID(pos) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero, extent = CGSize.zero
        guard AXValueGetValue(pos as! AXValue, .cgPoint, &origin),
              AXValueGetValue(size as! AXValue, .cgSize, &extent) else { return nil }
        return CGRect(origin: origin, size: extent)
    }
}
