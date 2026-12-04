import AppKit

@MainActor
struct StatusTrayButtonFactory {
    let iconResolver: @MainActor () -> NSImage?

    init(iconResolver: @escaping @MainActor () -> NSImage? = { StatusSymbol.makeImage() }) {
        self.iconResolver = iconResolver
    }

    func makeIcon() -> NSImage {
        let image = iconResolver() ?? StatusSymbol.makeImage()
        image.size = NSSize(width: 20, height: 20)
        return image
    }

    func make(target: AnyObject, action: Selector) -> NSButton {
        let image = makeIcon()
        let button = NSButton(image: image, target: target, action: action)
        button.title = ""
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyDown
        button.bezelStyle = .rounded
        button.toolTip = "Show \(ApplicationVersion.current.displayName)"
        return button
    }

}

/// The app icon's quota, session cards, and controls reduced to a monochrome template.
/// Transparent cutouts survive light/dark menus and the native Control Strip;
/// macOS supplies the foreground color through NSImage's template rendering.
@MainActor
enum StatusSymbol {
    static func makeImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 20), flipped: false) { _ in
            NSColor.black.set()
            let frame = NSBezierPath(
                roundedRect: NSRect(x: 1, y: 5.5, width: 18, height: 9),
                xRadius: 2.5, yRadius: 2.5
            )
            frame.lineWidth = 1.5
            frame.stroke()
            NSBezierPath(rect: NSRect(x: 3.5, y: 8, width: 3, height: 4)).fill()
            NSBezierPath(rect: NSRect(x: 8, y: 8, width: 2, height: 4)).fill()
            NSBezierPath(rect: NSRect(x: 11, y: 8, width: 2, height: 4)).fill()
            NSBezierPath(rect: NSRect(x: 14.5, y: 10.75, width: 2, height: 1.25)).fill()
            NSBezierPath(rect: NSRect(x: 14.5, y: 8, width: 2, height: 1.25)).fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}

@MainActor
final class RetainedTouchBarRestoreAction: NSObject {
    weak var touchBar: NSTouchBar?
    private let handler: @MainActor (NSTouchBar) -> Void

    init(handler: @escaping @MainActor (NSTouchBar) -> Void) {
        self.handler = handler
    }

    @objc func restore() {
        guard let touchBar else { return }
        handler(touchBar)
    }
}
