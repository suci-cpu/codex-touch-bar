import AppKit

@MainActor
final class DockBarPresenter {
    var onRefresh: (@MainActor @Sendable () -> Void)?
    private let quota = DockBarPanel(name: "Codex Dock Bar · 用量")
    private let left = DockBarPanel(name: "Codex Dock Bar · 左")
    private let right = DockBarPanel(name: "Codex Dock Bar · 右")
    private var timer: Timer?
    private var layout: DockBarLayout?
    private var rows: [DockBarItem] = []
    private var quotaItem = DockBarItem.quota(nil)
    private var weeklyWindow: RateWindow?
    private var quotaClock = QuotaTimeDisplay.clock(at: .now)
    private var quotaClockDate = Date.now
    private var first = 0
    private var wheelRemainder: CGFloat = 0
    private var lastWheel = Date.distantPast

    init() {
        quota.onSelect = { [weak self] _ in self?.onRefresh?() }
        for panel in [left, right] {
            panel.onSelect = { item in
                if let url = item.url { _ = WorkspaceTaskOpener().open(url) }
            }
            panel.onScroll = { [weak self] delta in self?.scroll(delta) }
        }
    }

    func start() {
        guard timer == nil else { return }
        updateLayout()
        let timer = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateLayout() }
        }
        timer.tolerance = 0.08
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        layout = nil
        for panel in [quota, left, right] { panel.orderOut(nil) }
    }

    func show(_ status: TouchBarStatusSnapshot) {
        let model = TouchBarStatusViewModel(status: status, modelDisplay: ModelDisplayConfigurationLoader().load())
        let anchor = first > 0 && rows.indices.contains(first) ? rows[first].id : nil
        rows = zip(status.sessions, model.sessions).compactMap { session, card in
            session.isPlaceholder ? nil : DockBarItem(session: session, card: card)
        }
        if let anchor, let index = rows.firstIndex(where: { $0.id == anchor }) { first = index }
        quotaItem = .quota(status.usage)
        weeklyWindow = status.usage.flatMap { $0.secondaryAvailable ? $0.secondary : nil }
        render()
    }

    func updateQuotaClock(_ label: String, now: Date) {
        quotaClock = label
        quotaClockDate = now
        renderQuota()
    }

    private func renderQuota() {
        guard let layout else { return }
        quota.display(layout.quota, items: layout.quota.width >= 86 ? [quotaItem] : [], slots: 1)
        let fraction = weeklyWindow.map {
            QuotaTimeDisplay.remainingFraction(until: $0.resetsAt, windowMinutes: $0.windowMinutes, now: quotaClockDate)
        }
        quota.updateQuotaClock(quotaClock, remainingFraction: fraction)
    }

    func updateLayout() {
        let next = DockBarGeometry.layout(previous: layout)
        guard next != layout else { return }
        layout = next
        render()
    }

    private func scroll(_ delta: CGFloat) {
        guard let layout else { return }
        if Date.now.timeIntervalSince(lastWheel) > 0.4 { wheelRemainder = 0 }
        lastWheel = .now
        wheelRemainder += delta
        let steps = Int(wheelRemainder / 24)
        guard steps != 0 else { return }
        wheelRemainder -= CGFloat(steps) * 24
        let limit = max(0, rows.count - layout.leftCount - layout.rightCount)
        first = min(limit, max(0, first + steps))
        render()
    }

    private func render() {
        guard let layout else {
            for panel in [quota, left, right] where panel.isVisible { panel.orderOut(nil) }
            return
        }
        renderQuota()
        first = min(first, max(0, rows.count - layout.leftCount - layout.rightCount))
        let visible = rows.dropFirst(first)
        left.display(layout.left, items: Array(visible.prefix(layout.leftCount)), slots: layout.leftCount)
        right.display(layout.right, items: Array(visible.dropFirst(layout.leftCount).prefix(layout.rightCount)), slots: layout.rightCount)
    }
}

private struct DockBarItem {
    let id: String
    let title: String
    let card: SessionCardViewModel?
    let trailing: String
    let modelText: String
    let contextText: String
    let accent: NSColor
    let url: URL?
    let quotaLines: [(String, String, String)]
    let help: String

    init(session: CurrentSessionSnapshot, card: SessionCardViewModel) {
        id = card.id
        title = card.taskText
        self.card = card
        trailing = card.elapsedText ?? ""
        modelText = card.modelDetailText
        contextText = card.contextPercent.map { "\($0)%" } ?? ""
        url = card.openURL
        quotaLines = []
        accent = card.stateColor
        var lines = [title, [card.stateText, trailing].filter { !$0.isEmpty }.joined(separator: " · "), modelText]
        if !contextText.isEmpty { lines.append("上下文 " + contextText) }
        if let usage = card.cumulativeTokenHelp { lines.append(usage) }
        if let project = session.projectName { lines.append(project) }
        help = lines.joined(separator: "\n")
    }

    private init(lines: [(String, String, String)], stale: Bool) {
        id = "quota"; title = ""; card = nil; trailing = ""; modelText = ""; contextText = ""; url = nil
        quotaLines = lines
        accent = stale ? .systemOrange : .systemTeal
        let summary = stale ? "上次读取的用量 · 点击刷新" : "剩余额度与重置时间 · 点击刷新"
        help = ([summary] + lines.map { [$0.0, $0.1, $0.2].filter { !$0.isEmpty }.joined(separator: " ") })
            .joined(separator: "\n")
    }

    static func quota(_ usage: UsageSnapshot?) -> Self {
        func row(_ name: String, _ window: RateWindow?) -> (String, String, String) {
            guard let window else { return (name, "—", "") }
            let reset = QuotaTimeDisplay.resetText(for: window.resetsAt, includesDate: name == "7D")
            return (name, "\(window.remainingPercent)%", reset)
        }
        return Self(lines: [
            row("5H", usage.flatMap { $0.primaryAvailable ? $0.primary : nil }),
            row("7D", usage.flatMap { $0.secondaryAvailable ? $0.secondary : nil })
        ], stale: usage?.isStale == true)
    }
}

@MainActor
private final class DockBarPanel: NSPanel {
    private var buttons: [DockBarButton] = []
    var onSelect: ((DockBarItem) -> Void)?
    var onScroll: ((CGFloat) -> Void)?

    init(name: String) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = name
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func display(_ area: CGRect, items: [DockBarItem], slots: Int) {
        guard !items.isEmpty, slots > 0, let contentView else {
            if isVisible { orderOut(nil) }
            return
        }
        let gap = DockBarLayout.cardGap
        let width = min(DockBarLayout.maximumCardWidth, (area.width - CGFloat(slots - 1) * gap) / CGFloat(slots))
        var frame = area
        frame.size.width = CGFloat(items.count) * (width + gap) - gap
        if self.frame != frame { setFrame(frame, display: false) }
        while buttons.count > items.count { buttons.removeLast().removeFromSuperview() }
        while buttons.count < items.count {
            let button = DockBarButton(frame: .zero)
            button.target = self
            button.action = #selector(selectItem(_:))
            button.onScroll = { [weak self] delta in self?.onScroll?(delta) }
            contentView.addSubview(button)
            buttons.append(button)
        }
        for (index, item) in items.enumerated() {
            let button = buttons[index]
            button.frame = NSRect(x: CGFloat(index) * (width + gap), y: 0, width: width, height: frame.height)
            button.item = item
        }
        if !isVisible { orderFrontRegardless() }
    }
    func updateQuotaClock(_ label: String, remainingFraction: Double?) {
        buttons.first?.updateQuotaClock(label, remainingFraction: remainingFraction)
    }

    @objc private func selectItem(_ sender: DockBarButton) {
        if let item = sender.pressedItem ?? sender.item { onSelect?(item) }
    }
}

@MainActor
private final class DockBarButton: NSButton {
    private let backdrop = SessionBackdropView()
    private let foreground = DockBarForeground()
    private let dot = StatusDotView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        isBordered = false
        for view in [backdrop, foreground] {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view)
        }
        dot.translatesAutoresizingMaskIntoConstraints = true
        foreground.addSubview(dot)
    }

    required init?(coder: NSCoder) { nil }
    override func layout() {
        super.layout()
        dot.frame = CGRect(x: 7, y: foreground.bounds.height * 0.25 - 3.5, width: 7, height: 7)
    }
    override func draw(_ dirtyRect: NSRect) {}
    override func highlight(_ flag: Bool) {
        super.highlight(flag)
        foreground.highlighted = flag
        foreground.needsDisplay = true
    }

    var item: DockBarItem? {
        didSet {
            toolTip = item?.help
            setAccessibilityLabel(item?.help)
            backdrop.isHidden = item?.card == nil
            dot.isHidden = item?.card == nil
            if let card = item?.card {
                backdrop.apply(card)
                dot.apply(state: card.state, color: card.stateColor, isCompactingContext: card.isCompactingContext)
            }
            foreground.item = item
            foreground.needsDisplay = true
        }
    }
    var onScroll: ((CGFloat) -> Void)?

    func updateQuotaClock(_ label: String, remainingFraction: Double?) {
        foreground.clock = label
        foreground.remainingFraction = remainingFraction
        if let item { setAccessibilityLabel(item.help + "\n本机时间 " + label) }
        foreground.needsDisplay = true
    }

    private(set) var pressedItem: DockBarItem?
    override func mouseDown(with event: NSEvent) {
        pressedItem = item
        defer { pressedItem = nil }
        super.mouseDown(with: event)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func scrollWheel(with event: NSEvent) {
        let delta = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY
        onScroll?(-delta * (event.hasPreciseScrollingDeltas ? 1 : 24))
    }

}

@MainActor
private final class DockBarForeground: NSView {
    var item: DockBarItem?
    var highlighted = false
    var clock = ""
    var remainingFraction: Double?
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let item else { return }
        let background = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 7, yRadius: 7)
        if item.card == nil || highlighted {
            (highlighted ? NSColor.white.withAlphaComponent(0.12)
                         : NSColor(calibratedWhite: 0.085, alpha: 0.91)).setFill()
            background.fill()
        }
        NSColor.white.withAlphaComponent(0.22).setStroke()
        background.stroke()
        let h = bounds.height / 2
        let firstY: CGFloat = 0
        let secondY = h
        func text(_ value: String, _ x: CGFloat, _ row: CGFloat, _ width: CGFloat, _ font: NSFont,
                  _ color: NSColor, right: Bool = false) {
            guard width > 0, !value.isEmpty else { return }
            let style = NSMutableParagraphStyle()
            style.alignment = right ? .right : .left
            style.lineBreakMode = .byTruncatingTail
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: style]
            let height = ceil((value as NSString).size(withAttributes: attributes).height)
            (value as NSString).draw(in: NSRect(x: x, y: row + (h - height) / 2, width: width, height: height + 1), withAttributes: attributes)
        }
        let name = NSFont.systemFont(ofSize: 11, weight: .semibold)
        let small = NSFont.systemFont(ofSize: 10)
        let digits = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium)
        let muted = NSColor(calibratedWhite: 0.82, alpha: 1)
        let w = bounds.width
        if !item.quotaLines.isEmpty {
            for (i, line) in item.quotaLines.enumerated() {
                let y = i == 0 ? firstY : secondY
                text(line.0, 8, y, 21, digits, item.accent)
                text(line.1, 29, y, 34, name, .white)
                if i == 1 { text(clock, 64, y, w - 71, digits, muted, right: true) }
            }
            if let remainingFraction, remainingFraction > 0 {
                QuotaResetTrack.fill(in: bounds.insetBy(dx: 8, dy: 0), fraction: remainingFraction)
            }
            return
        }
        guard let card = item.card else { return }
        let elapsed = item.trailing.isEmpty ? 0 : ceil((item.trailing as NSString).size(withAttributes: [.font: digits]).width) + 5
        let stateFont = NSFont.monospacedSystemFont(ofSize: 9, weight: .semibold)
        let stateWidth = ceil((card.stateText as NSString).size(withAttributes: [.font: stateFont]).width)
        let titleX = 17 + stateWidth + 4
        text(card.stateText, 17, firstY, stateWidth, stateFont, item.accent)
        text(item.title, titleX, firstY, w - titleX - 7 - elapsed, name, .white)
        text(item.trailing, w - 7 - elapsed, firstY, elapsed, digits, muted, right: true)
        let percentWidth = ceil((item.contextText as NSString).size(withAttributes: [.font: digits]).width)
        let tokens = card.cumulativeTokenText ?? ""
        let tokenFont = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium)
        let tokenWidth = ceil((tokens as NSString).size(withAttributes: [.font: tokenFont]).width)
        let tokenX = w - 7 - tokenWidth
        let detailsEnd = tokenWidth > 0 ? tokenX - 5 : w - 7
        let percentX = detailsEnd - percentWidth
        let modelEnd = percentWidth > 0 ? percentX - 4 : detailsEnd
        text(item.modelText, 8, secondY, modelEnd - 8, small, muted)
        text(item.contextText, percentX, secondY, percentWidth, digits, muted, right: true)
        text(tokens, tokenX, secondY, tokenWidth, tokenFont, muted, right: true)
    }
}
