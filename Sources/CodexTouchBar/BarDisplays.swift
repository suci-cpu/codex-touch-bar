import AppKit

@MainActor
final class BarDisplays: UsagePresenting, ManualRefreshBinding, PresentationRestoreBinding {
    private let defaults: UserDefaults
    let hasTouchBar: Bool
    private let touch: TouchBarPresenter
    private let dock = DockBarPresenter()
    private var status = TouchBarStatusSnapshot(usage: nil, session: nil)
    var onManualRefresh: (@MainActor @Sendable () -> Void)? {
        didSet { touch.onManualRefresh = onManualRefresh; dock.onRefresh = onManualRefresh }
    }
    var onExplicitRestore: (@MainActor @Sendable () -> Void)? {
        didSet { touch.onExplicitRestore = onExplicitRestore }
    }

    init(touch: TouchBarPresenter, defaults: UserDefaults = .standard) {
        self.touch = touch
        self.defaults = defaults
        self.hasTouchBar = SystemTouchBarGeometryReader.hardwareDetected
    }

    var showsTouch: Bool { hasTouchBar && (defaults.object(forKey: "showPhysicalTouchBar") as? Bool ?? true) }
    var showsDock: Bool { defaults.object(forKey: "showDockBar") as? Bool ?? true }

    func toggleTouch() {
        guard hasTouchBar else { return }
        defaults.set(!showsTouch, forKey: "showPhysicalTouchBar")
        if showsTouch {
            touch.showStatus(status)
            touch.preparePersistentAccess()
        } else { touch.hide() }
    }

    func toggleDock() {
        defaults.set(!showsDock, forKey: "showDockBar")
        if showsDock { dock.show(status); dock.start() } else { dock.stop() }
    }

    func preparePersistentAccess() {
        if showsTouch { touch.preparePersistentAccess() }
        if showsDock { dock.start() }
    }
    func show(_ usage: UsageSnapshot) { showStatus(.init(usage: usage, session: status.session, sessions: status.sessions)) }
    func showStatus(_ value: TouchBarStatusSnapshot) {
        status = value
        if showsTouch { touch.showStatus(value) }
        if showsDock { dock.show(value) }
    }
    func showUnavailable() { showStatus(.init(usage: nil, session: nil)) }
    func markRenderedStatusStale() { showStatus(status.markingUsageStale()) }
    func restoreAfterWake() {
        if showsTouch { touch.restoreAfterWake() }
        if showsDock { dock.updateLayout() }
    }
    func represent() -> Bool { showsTouch && touch.represent() }
    func hide() { touch.hide(); dock.stop() }
}
