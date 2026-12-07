import AppKit

@MainActor
final class BarDisplays: UsagePresenting, ManualRefreshBinding, PresentationRestoreBinding {
    private let defaults: UserDefaults
    let hasTouchBar: Bool
    private let touch: TouchBarPresenter
    private let dock = DockBarPresenter()
    private var clockTimer: (any RefreshCancellation)?
    private var clockMinute: Date?
    private var clockOffset: Int?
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
        configureClock()
    }

    func toggleDock() {
        defaults.set(!showsDock, forKey: "showDockBar")
        if showsDock { dock.show(status); dock.start() } else { dock.stop() }
        configureClock()
    }

    func preparePersistentAccess() {
        if showsTouch { touch.preparePersistentAccess() }
        if showsDock { dock.start() }
        configureClock()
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
        updateClock(force: true)
    }
    func represent() -> Bool { showsTouch && touch.represent() }
    func hide() {
        clockTimer?.cancel()
        clockTimer = nil
        touch.hide()
        dock.stop()
    }

    private func configureClock() {
        if showsTouch || showsDock {
            updateClock(force: true)
            if clockTimer == nil {
                clockTimer = TimerRefreshScheduler().scheduleRepeating(every: 1) { [weak self] in
                    self?.updateClock()
                }
            }
        } else {
            clockTimer?.cancel()
            clockTimer = nil
        }
    }

    private func updateClock(force: Bool = false) {
        let now = Date.now
        let zone = TimeZone.autoupdatingCurrent
        let minute = Calendar.autoupdatingCurrent.dateInterval(of: .minute, for: now)?.start
        let offset = zone.secondsFromGMT(for: now)
        guard force || minute != clockMinute || offset != clockOffset else { return }
        clockMinute = minute
        clockOffset = offset
        let label = QuotaTimeDisplay.clock(at: now, timeZone: zone)
        if showsTouch { touch.updateQuotaClock(label, now: now) }
        if showsDock { dock.updateQuotaClock(label, now: now) }
    }
}
