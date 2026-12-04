import AppKit
import QuartzCore
import XCTest
@testable import CodexTouchBar

@MainActor
final class SessionAppearanceTests: XCTestCase {
    private func card(effort: String, fast: Bool) -> SessionCardViewModel {
        let session = CurrentSessionSnapshot(sessionID: "fixture", usedTokens: 10, contextWindow: 100,
            model: "gpt-6.2-sol", effort: effort, serviceTier: fast ? "priority" : nil, observedAt: .now)
        return TouchBarStatusViewModel(status: .init(usage: nil, session: session)).sessions[0]
    }

    func testFlowTracksServiceTierIndependentlyOfPalette() throws {
        let view = SessionBackdropView(frame: NSRect(x: 0, y: 0, width: 175, height: 32))
        let base = try XCTUnwrap(view.layer?.sublayers?.first as? CAGradientLayer)
        let highlight = try XCTUnwrap(view.layer?.sublayers?.last as? CAGradientLayer)
        var blue: CGColor?
        for effort in ["high", "ultra"] {
            for fast in [false, true, false] {
                view.apply(card(effort: effort, fast: fast))
                view.layout()
                let firstColor = try XCTUnwrap((base.colors as? [CGColor])?.first)
                if effort == "high" { blue = firstColor }
                else { XCTAssertNotEqual(blue, firstColor) }
                let shouldMove = fast && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                XCTAssertEqual(highlight.animation(forKey: "fast-flow") != nil, shouldMove)
                XCTAssertEqual(highlight.isHidden, !shouldMove)
            }
        }
    }

    func testStatusRefreshPreservesMotionAndTerminalStatesStopIt() throws {
        let dot = StatusDotView()
        let layer = try XCTUnwrap(dot.layer?.sublayers?.first)
        dot.apply(state: .working, color: .systemGreen, isCompactingContext: false)
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            XCTAssertNotNil(layer.animation(forKey: "codex-working"))
            let sentinel = CABasicAnimation(keyPath: "opacity")
            sentinel.duration = 2
            layer.add(sentinel, forKey: "continuity-probe")
            dot.apply(state: .working, color: .systemGreen, isCompactingContext: false)
            XCTAssertNotNil(layer.animation(forKey: "continuity-probe"))
        }
        for state in [SessionExecutionState.error, .idle] {
            dot.apply(state: state, color: .systemRed, isCompactingContext: false)
            XCTAssertNil(layer.animationKeys())
        }
    }
}
