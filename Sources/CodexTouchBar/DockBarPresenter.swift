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
        render()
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
        quota.display(layout.quota, items: layout.quota.width >= 86 ? [quotaItem] : [], slots: 1)
        first = min(first, max(0, rows.count - layout.leftCount - layout.rightCount))
        let visible = rows.dropFirst(first)
        left.display(layout.left, items: Array(visible.prefix(layout.leftCount)), slots: layout.leftCount)
        right.display(layout.right, items: Array(visible.dropFirst(layout.leftCount).prefix(layout.rightCount)), slots: layout.rightCount)
    }
}

private struct DockBarItem {
    let id: String
    let title: String
    let stateLabel: String
    let trailing: String
    let detail: String
    let tokens: String
    let accent: NSColor
    let url: URL?
    let quotaLines: [(String, String, String)]
    let help: String

    init(session: CurrentSessionSnapshot, card: SessionCardViewModel) {
        id = card.id
        title = card.taskText
        if card.isCompactingContext { stateLabel = "压缩" }
        else {
            stateLabel = switch card.state {
            case .working: "运行"
            case .waiting: "等待"
            case .error: "错误"
            case .idle: "空闲"
            case .syncing: "同步"
            case .unknown: "—"
            }
        }
        trailing = card.elapsedText ?? ""
        var fields: [String] = []
        if session.providerID != "codex" { fields.append(session.providerID) }
        if session.hostKind == .ssh { fields.append("SSH " + (session.hostName ?? "远程")) }
        else if session.isRemote { fields.append(session.hostName ?? "远程") }
        else { fields.append("本机") }
        if let model = card.modelEffortText { fields.append(model) }
        if card.isFastMode { fields.append("Fast") }
        detail = fields.joined(separator: " · ")
        if let percent = card.contextPercent {
            tokens = "\(Self.count(session.usedTokens))/\(Self.count(session.contextWindow)) · \(percent)%"
        } else { tokens = "" }
        url = card.openURL
        quotaLines = []
        accent = card.isCompactingContext ? .systemOrange : statusColor(card.state)
        var lines = [title, [card.stateText, trailing].filter { !$0.isEmpty }.joined(separator: " · "), detail]
        if let project = session.projectName { lines.append(project) }
        if !tokens.isEmpty { lines.append("上下文  \(session.usedTokens) / \(session.contextWindow) tokens") }
        help = lines.joined(separator: "\n")
    }

    private static func count(_ n: Int) -> String {
        if n < 1000 { return String(n) }
        if n >= 1_000_000 {
            return (Double(n) / 1_000_000).formatted(.number.precision(.fractionLength(0...2))) + "M"
        }
        let precision = n >= 100_000 ? 0 : 1
        return (Double(n) / 1000).formatted(.number.precision(.fractionLength(0...precision))) + "k"
    }

    private init(lines: [(String, String, String)], stale: Bool) {
        id = "quota"; title = ""; stateLabel = ""; trailing = ""; detail = ""; tokens = ""; url = nil
        quotaLines = lines
        accent = stale ? .systemOrange : .systemTeal
        help = stale ? "上次读取的用量 · 点击刷新" : "剩余额度与重置时间 · 点击刷新"
    }

    static func quota(_ usage: UsageSnapshot?) -> Self {
        func row(_ name: String, _ window: RateWindow?) -> (String, String, String) {
            guard let window else { return (name, "—", "") }
            let format = name == "5H" ? "HHmm" : "MdHHmm"
            let formatter = DateFormatter()
            formatter.setLocalizedDateFormatFromTemplate(format)
            return (name, "\(window.remainingPercent)%", formatter.string(from: window.resetsAt))
        }
        return Self(lines: [
            row("5H", usage.flatMap { $0.primaryAvailable ? $0.primary : nil }),
            row("7D", usage.flatMap { $0.secondaryAvailable ? $0.secondary : nil })
        ], stale: usage?.isStale == true)
    }
}

private func statusColor(_ state: SessionExecutionState) -> NSColor {
    switch state {
    case .working: .systemGreen
    case .waiting: .systemYellow
    case .syncing: .systemBlue
    case .error: .systemRed
    case .idle, .unknown: .lightGray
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
        let gap: CGFloat = 4
        let width = (area.width - CGFloat(slots - 1) * gap) / CGFloat(slots)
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
    @objc private func selectItem(_ sender: DockBarButton) {
        if let item = sender.pressedItem ?? sender.item { onSelect?(item) }
    }
}

@MainActor
private final class DockBarButton: NSButton {
    var item: DockBarItem? {
        didSet {
            toolTip = item?.help
            setAccessibilityLabel(item?.help)
            needsDisplay = true
        }
    }
    var onScroll: ((CGFloat) -> Void)?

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

    override func draw(_ dirtyRect: NSRect) {
        guard let item else { return }
        let background = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 7, yRadius: 7)
        NSColor(calibratedWhite: isHighlighted ? 0.22 : 0.085, alpha: 0.91).setFill()
        background.fill()
        NSColor.white.withAlphaComponent(0.22).setStroke()
        background.stroke()
        let h = bounds.height / 2
        // NSButton is flipped: row zero is at the top.
        let firstY = isFlipped ? 0 : h
        let secondY = isFlipped ? h : 0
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
                text(line.1, 32, y, 36, name, .white)
                text(line.2, 70, y, w - 77, digits, muted, right: true)
            }
            return
        }
        let cy = firstY + h / 2
        item.accent.setFill()
        NSBezierPath(ovalIn: NSRect(x: 8, y: cy - 3, width: 6, height: 6)).fill()
        let elapsed = item.trailing.isEmpty ? 0 : ceil((item.trailing as NSString).size(withAttributes: [.font: digits]).width) + 5
        text(item.stateLabel, 18, firstY, 25, small, item.accent)
        text(item.title, 45, firstY, w - 52 - elapsed, name, .white)
        text(item.trailing, w - 7 - elapsed, firstY, elapsed, digits, muted, right: true)
        let tokens = item.tokens.isEmpty ? 0 : ceil((item.tokens as NSString).size(withAttributes: [.font: digits]).width) + 5
        text(item.detail, 8, secondY, w - 15 - tokens, small, muted)
        text(item.tokens, w - 7 - tokens, secondY, tokens, digits, .white, right: true)
    }
}
