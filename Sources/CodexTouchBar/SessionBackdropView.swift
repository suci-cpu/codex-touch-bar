import AppKit
import QuartzCore

/// The palette represents reasoning effort; movement represents the Fast tier.
/// Status changes and time updates must not restart the flow.
@MainActor
final class SessionBackdropView: NSView {
    private enum Palette { case neutral, blue, ultra }
    private let base = CAGradientLayer()
    private let highlight = CAGradientLayer()
    private var palette: Palette?
    private var flowing = false
    private var animationWidth: CGFloat = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.masksToBounds = true
        for gradient in [base, highlight] {
            gradient.startPoint = CGPoint(x: 0, y: 0.5)
            gradient.endPoint = CGPoint(x: 1, y: 0.5)
            layer?.addSublayer(gradient)
        }
        highlight.isHidden = true
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func apply(_ card: SessionCardViewModel) {
        let effort = card.effort?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let next: Palette = effort == "ultra" ? .ultra :
            (card.modelID != nil || effort != nil || card.isFastMode ? .blue : .neutral)
        let motion = card.isFastMode && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard next != palette || motion != flowing else { return }
        palette = next
        flowing = motion
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let colors: [UInt32]
        let light: UInt32
        switch next {
        case .neutral: colors = [0x171B23, 0x20252E]; light = 0xA5B8D2
        case .blue: colors = [0x122949, 0x224774, 0x173450]; light = 0x67B8FF
        case .ultra: colors = [0x333C79, 0x583D95, 0x3D2868]; light = 0xC597FF
        }
        base.colors = colors.map { Self.color($0, alpha: 1) }
        highlight.colors = [0, 0.14, 0.40, 0.14, 0].map { Self.color(light, alpha: $0) }
        highlight.isHidden = !motion
        if !motion { highlight.removeAnimation(forKey: "fast-flow") }
        CATransaction.commit()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        base.frame = bounds
        highlight.frame = bounds
        if flowing, bounds.width > 0,
           animationWidth != bounds.width || highlight.animation(forKey: "fast-flow") == nil {
            let flow = CABasicAnimation(keyPath: "transform.translation.x")
            flow.fromValue = -bounds.width
            flow.toValue = bounds.width
            flow.duration = 2.8
            flow.repeatCount = .infinity
            flow.timingFunction = CAMediaTimingFunction(name: .linear)
            highlight.add(flow, forKey: "fast-flow")
            animationWidth = bounds.width
        }
        CATransaction.commit()
    }

    private static func color(_ rgb: UInt32, alpha: CGFloat) -> CGColor {
        NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                blue: CGFloat(rgb & 255) / 255, alpha: alpha).cgColor
    }
}
