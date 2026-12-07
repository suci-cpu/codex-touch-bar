import AppKit

@MainActor
enum QuotaResetTrack {
    static func fill(in rect: CGRect, fraction: Double) {
        NSColor(srgbRed: 1, green: 105.0 / 255, blue: 180.0 / 255, alpha: 1).setFill()
        NSBezierPath(rect: CGRect(x: rect.minX, y: rect.midY - 1,
                                  width: rect.width * fraction, height: 2)).fill()
    }
}
