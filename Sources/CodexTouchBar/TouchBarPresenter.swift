import AgentStatusCore
import AppKit
import QuartzCore

struct SystemModalPresentationPlan: Equatable {
    let selectorName: String
    let usesPlacement: Bool
    let systemTrayIdentifier: NSTouchBarItem.Identifier?

    static let controlStripPreserving = SystemModalPresentationPlan(
        selectorName: "presentSystemModalTouchBar:systemTrayItemIdentifier:",
        usesPlacement: false,
        systemTrayIdentifier: NSTouchBarItem.Identifier("io.github.suci-cpu.CodexTouchBar.controlStrip")
    )
}

enum TouchBarLayout {
    static let primaryIdentifier = NSTouchBarItem.Identifier("com.codex.touchbar.primary")
    static let secondaryIdentifier = NSTouchBarItem.Identifier("com.codex.touchbar.secondary")
    static let sessionIdentifier = NSTouchBarItem.Identifier("com.codex.touchbar.sessions-v2")
    static let brightnessIdentifier = NSTouchBarItem.Identifier("io.github.suci-cpu.CodexTouchBar.brightness")
    static let volumeIdentifier = NSTouchBarItem.Identifier("io.github.suci-cpu.CodexTouchBar.volume")
    static let systemControlWidth: CGFloat = 48
    static let systemSliderWidth: CGFloat = 220
    static let rateWidth: CGFloat = 145
    static let compactCardWidth: CGFloat = 112
    static let sessionMinimumWidth: CGFloat = 188
    // A scrubber slot includes 8pt of horizontal card chrome, leaving a
    // 180pt readable content surface at the narrowest supported viewport.
    static let sessionCardMinimumWidth: CGFloat = 180
    static let maximumVisibleSessionCards = 4
    static let maximumFullWidthSessionCards = 6
    // Baseline measured on a 1004pt Touch Bar with two compact Control Strip
    // controls and only the 7D quota. It consumes the previously unused center
    // span so three readable task cards remain visible at once.
    static let sessionPreferredWidth: CGFloat = 607
    static let compactControlStripItemWidth: CGFloat = 44
    static let compactControlStripBaselineWidth: CGFloat = 160
    // AppKit measures fittingSize at fittingSizeCompression (50). A stronger
    // preference becomes the item's admission minimum and can evict every task.
    static let sessionPreferredPriority = NSLayoutConstraint.Priority(
        NSLayoutConstraint.Priority.fittingSizeCompression.rawValue - 1
    )
    static let mainItemIdentifiers = metricItemIdentifiers(primaryAvailable: true)

    static func trailingItems(
        fullWidth: Bool, systemSlider: NSTouchBarItem.Identifier? = nil
    ) -> [NSTouchBarItem.Identifier] {
        guard fullWidth else { return [.otherItemsProxy] }
        var identifiers: [NSTouchBarItem.Identifier] = [.flexibleSpace]
        if let systemSlider { identifiers.append(systemSlider) }
        return identifiers + [brightnessIdentifier, volumeIdentifier]
    }

    static func metricItemIdentifiers(
        primaryAvailable: Bool, fullWidth: Bool = false,
        systemSlider: NSTouchBarItem.Identifier? = nil
    ) -> [NSTouchBarItem.Identifier] {
        var identifiers: [NSTouchBarItem.Identifier] = []
        if primaryAvailable { identifiers.append(primaryIdentifier) }
        identifiers.append(secondaryIdentifier)
        // Session cards own their model/effort information. The scrubber receives
        // the largest safe width and yields lower-value quota items when necessary.
        identifiers.append(sessionIdentifier)
        return identifiers + trailingItems(fullWidth: fullWidth, systemSlider: systemSlider)
    }

    static func sessionWidth(
        primaryAvailable: Bool,
        geometry: TouchBarGeometry = .compactBaseline,
        fullWidth: Bool = false,
        showsSystemSlider: Bool = false
    ) -> CGFloat {
        if fullWidth {
            let quotaWidth = compactCardWidth * (primaryAvailable ? 2 : 1)
            // Leave room for AppKit's item gaps, margins, and flexible space.
            let sliderWidth = showsSystemSlider ? systemSliderWidth : 0
            return max(compactCardWidth, geometry.screenWidth - quotaWidth - 2 * systemControlWidth - sliderWidth - 44)
        }
        let physicalWidthDelta = geometry.screenWidth
            - TouchBarGeometry.compactBaseline.screenWidth
        let compactItemDelta = CGFloat(
            geometry.compactControlStripItemCount
                - TouchBarGeometry.compactBaseline.compactControlStripItemCount
        ) * compactControlStripItemWidth
        let hiddenControlStripGain = geometry.controlStripVisible
            ? 0
            : compactControlStripBaselineWidth + compactItemDelta
        let primaryQuotaCost = primaryAvailable ? rateWidth : 0
        let proposed = sessionPreferredWidth
            + physicalWidthDelta
            - compactItemDelta
            + hiddenControlStripGain
            - primaryQuotaCost
        return max(sessionMinimumWidth, proposed)
    }

    static func visibleSessionCardCount(
        sessionWidth: CGFloat, sessionCount: Int, compact: Bool = false
    ) -> Int {
        guard sessionCount > 0 else { return 1 }
        let minimum = compact ? compactCardWidth : sessionMinimumWidth
        let limit = compact ? maximumFullWidthSessionCards : maximumVisibleSessionCards
        let capacity = max(1, Int(floor(sessionWidth / minimum)))
        return min(sessionCount, limit, capacity)
    }
}

enum ApprovalTouchBarStyle {
    static let questionFontSize: CGFloat = 14
    static let actionFontSize: CGFloat = 13
    static let actionMinimumWidth: CGFloat = 96
}

enum TouchBarItemColor: Equatable {
    case green
    case yellow
    case red
    case neutral

    var systemColor: NSColor {
        switch self {
        case .green: .systemGreen
        case .yellow: .systemYellow
        case .red: .systemRed
        case .neutral: .secondaryLabelColor
        }
    }
}

struct RateMetricViewModel: Equatable {
    let label: String
    let resetText: String
    let percentText: String
    let progress: Double
    let color: TouchBarItemColor
    let isStale: Bool
}

struct SessionCardViewModel: Equatable {
    let id: String
    let threadID: String?
    let openURL: URL?
    let taskText: String
    let modelID: String?
    let effort: String?
    var modelEffortText: String?
    let isFastMode: Bool
    let elapsedText: String?
    let isCurrentElapsedTime: Bool
    let contextPercent: Int?
    let contextProgress: Double?
    let cumulativeTokens: Int?
    let isCompactingContext: Bool
    let state: SessionExecutionState
    let stateText: String
}

extension SessionCardViewModel {
    var cumulativeTokenText: String? { cumulativeTokens.map(CumulativeTokenDisplay.compact) }

    var cumulativeTokenHelp: String? {
        cumulativeTokens.map { "累计 \($0.formatted()) tokens" }
    }

    var modelDetailText: String {
        [modelEffortText, isFastMode ? "Fast" : nil].compactMap { $0 }.joined(separator: " · ")
    }

    var stateColor: NSColor {
        if isCompactingContext { return .systemOrange }
        return switch state {
        case .working: .systemGreen
        case .syncing: .systemBlue
        case .waiting: .systemYellow
        case .error: .systemRed
        case .idle: NSColor(srgbRed: 0.58, green: 0.58, blue: 0.58, alpha: 1)
        case .unknown: NSColor(white: 0.48, alpha: 1)
        }
    }
}

struct TouchBarStatusViewModel {
    let primary: RateMetricViewModel
    let secondary: RateMetricViewModel
    let sessions: [SessionCardViewModel]

    init(
        status: TouchBarStatusSnapshot,
        locale: Locale = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent,
        now: Date = .now,
        modelDisplay: ModelDisplayConfiguration = ModelDisplayConfigurationLoader.bundledConfiguration
    ) {
        primary = Self.rateMetric(
            window: status.usage.flatMap { $0.primaryAvailable ? $0.primary : nil },
            label: "5H",
            includesDate: true,
            now: now,
            isStale: status.usage?.isStale == true,
            availabilityKnown: status.usage != nil,
            locale: locale,
            timeZone: timeZone
        )
        secondary = Self.rateMetric(
            window: status.usage.flatMap { $0.secondaryAvailable ? $0.secondary : nil },
            label: "7D",
            includesDate: true,
            now: now,
            isStale: status.usage?.isStale == true,
            availabilityKnown: status.usage != nil,
            locale: locale,
            timeZone: timeZone
        )
        let formatter = ModelDisplayFormatter(configuration: modelDisplay)
        sessions = (status.sessions.isEmpty ? [Self.placeholderSession] : status.sessions)
            .map { Self.sessionCard($0, now: now, formatter: formatter) }
    }

    static func contextPercent(used: Int, window: Int) -> Int? {
        guard window > 0, used >= 0 else { return nil }
        return Int((Double(min(used, window)) / Double(window) * 100).rounded())
    }

    private static func sessionCard(
        _ session: CurrentSessionSnapshot,
        now: Date,
        formatter: ModelDisplayFormatter
    ) -> SessionCardViewModel {
        let title = session.title?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        let projectName = session.projectName?
            .trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        // A task title is the primary identity, with the project as a fallback.
        let taskText = title ?? projectName ?? "Task"
        let percent = contextPercent(used: session.usedTokens, window: session.contextWindow)
        let stateText: String
        if session.isCompactingContext {
            stateText = "COMPACT"
        } else {
            stateText = switch session.executionState {
            case .working: "RUN"
            case .syncing: "SYNC"
            case .waiting: "WAIT"
            case .error: "ERR"
            case .idle: "IDLE"
            case .unknown: "—"
            }
        }
        return SessionCardViewModel(
            id: session.identity.map {
                "\($0.providerID)|\($0.hostID)|\($0.threadID)"
            } ?? session.sessionID,
            threadID: session.threadID,
            openURL: session.openURL ?? (
                session.providerID == "codex"
                    ? session.threadID.flatMap(CodexTaskDeepLink.url(threadID:))
                    : nil
            ),
            taskText: taskText,
            modelID: session.model,
            effort: session.effort,
            modelEffortText: formatter.modelAndEffort(
                model: session.model, effort: session.effort, providerID: session.providerID
            ),
            isFastMode: session.isFastMode,
            elapsedText: elapsedText(for: session, now: now),
            isCurrentElapsedTime: session.executionState.tracksElapsedTime && session.activeSince != nil,
            contextPercent: percent,
            contextProgress: percent.map { Double($0) / 100 },
            cumulativeTokens: session.cumulativeTokens,
            isCompactingContext: session.isCompactingContext,
            state: session.executionState,
            stateText: stateText
        )
    }

    private static func elapsedText(
        for session: CurrentSessionSnapshot,
        now: Date
    ) -> String? {
        let elapsed: TimeInterval?
        if session.executionState.tracksElapsedTime, let start = session.activeSince {
            elapsed = max(0, now.timeIntervalSince(start))
        } else {
            elapsed = session.lastTurnDuration
        }
        guard let elapsed, let seconds = Int(exactly: elapsed.rounded(.down)) else { return nil }
        if seconds < 60 { return "\(seconds)s" }
        if seconds < 3_600 { return "\(seconds / 60)m\(seconds % 60)s" }
        return "\(seconds / 3_600)h\((seconds % 3_600) / 60)m"
    }

    private static var placeholderSession: CurrentSessionSnapshot {
        .init(
            sessionID: "placeholder",
            usedTokens: 0,
            contextWindow: 0,
            model: nil,
            effort: nil,
            observedAt: .distantPast
        )
    }

    private static func rateMetric(
        window: RateWindow?,
        label: String,
        includesDate: Bool,
        now: Date,
        isStale: Bool,
        availabilityKnown: Bool,
        locale: Locale,
        timeZone: TimeZone
    ) -> RateMetricViewModel {
        guard let window else {
            return RateMetricViewModel(
                label: label,
                resetText: availabilityKnown ? "not included" : "reset --",
                percentText: availabilityKnown ? "N/A" : "--",
                progress: 0,
                color: availabilityKnown ? .neutral : .red,
                isStale: false
            )
        }
        let reset = QuotaTimeDisplay.resetText(for: window.resetsAt, includesDate: includesDate,
                                         now: now, locale: locale, timeZone: timeZone)
        let remaining = window.remainingPercent
        return RateMetricViewModel(
            label: label,
            resetText: reset,
            percentText: "\(remaining)%",
            progress: Double(remaining) / 100,
            color: color(for: remaining),
            isStale: isStale
        )
    }

    private static func color(for remaining: Int) -> TouchBarItemColor {
        if remaining > 50 { return .green }
        if remaining >= 20 { return .yellow }
        return .red
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

@MainActor
protocol TouchBarBridging: AnyObject {
    var onRestore: (@MainActor @Sendable () -> Void)? { get set }
    func preparePersistentAccess(_ touchBar: NSTouchBar) -> Bool
    func activatePersistentAccess(_ touchBar: NSTouchBar) -> Bool
    func present(_ touchBar: NSTouchBar) -> Bool
    func resetAndRepresent(_ touchBar: NSTouchBar) -> Bool
    func dismissOwnTouchBar()
}

extension TouchBarBridging {
    func resetAndRepresent(_ touchBar: NSTouchBar) -> Bool { false }

    /// Call only during an explicit user action. Never defer recovery: system
    /// dismissal has no reliable callback, and the user may already have closed it.
    func presentOnUserRequest(_ touchBar: NSTouchBar) -> Bool {
        activatePersistentAccess(touchBar) || resetAndRepresent(touchBar)
    }
}

@MainActor
final class TouchBarPresenter: NSObject, UsagePresenting, ManualRefreshBinding,
    PresentationRestoreBinding, NSTouchBarDelegate {
    private static let primaryIdentifier = TouchBarLayout.primaryIdentifier
    private static let secondaryIdentifier = TouchBarLayout.secondaryIdentifier
    private static let sessionIdentifier = TouchBarLayout.sessionIdentifier
    private static let approvalQuestion = NSTouchBarItem.Identifier("approval.question")
    private static let approvalApprove = NSTouchBarItem.Identifier("approval.approve")
    private static let approvalReject = NSTouchBarItem.Identifier("approval.reject")
    private static let approvalChanges = NSTouchBarItem.Identifier("approval.changes")

    private let touchBar = NSTouchBar()
    private let bridge: any TouchBarBridging
    private let taskOpener: any TaskOpening
    private let logger: (String) -> Void
    private let geometryReader: any TouchBarGeometryReading
    private let showsPrimaryQuota: Bool
    private let fullWidth: Bool
    private let modelDisplayConfiguration: @MainActor () -> ModelDisplayConfiguration
    private var didLogPresentationUnavailable = false
    private var statusModel = TouchBarStatusViewModel(status: .init(usage: nil, session: nil))
    private var renderedStatus = TouchBarStatusSnapshot(usage: nil, session: nil)
    private var activeSessionID: String?
    private var quotaClock = QuotaTimeDisplay.clock(at: .now)
    private var quotaClockDate = Date.now
    private var rateViews: [NSTouchBarItem.Identifier: RateMetricView] = [:]
    private var sessionScrubber: SessionScrubberView?
    private var textWidthConstraints: [NSTouchBarItem.Identifier: NSLayoutConstraint] = [:]
    private var activeSystemLevel: SystemLevel?
    private var systemSliderItems: [SystemLevel: SystemLevelSliderItem] = [:]
    private var approval: ConversationApproval?
    private var approvalAction: ((ConversationApprovalAction) -> Void)?
    private var approvalButtons: [String: NSButton] = [:]
    private var approvalLabel: NSTextField?
    private var approvalSending = false

    var onManualRefresh: (@MainActor @Sendable () -> Void)?
    var onExplicitRestore: (@MainActor @Sendable () -> Void)?

    var displayedItemIdentifiers: [NSTouchBarItem.Identifier] {
        touchBar.defaultItemIdentifiers
    }

    func showApproval(
        _ approval: ConversationApproval,
        action: @escaping (ConversationApprovalAction) -> Void
    ) {
        if self.approval?.id != approval.id {
            approvalSending = false
            for (rawAction, button) in approvalButtons {
                if let action = ConversationApprovalAction(rawValue: rawAction) {
                    button.title = approvalTitle(for: action)
                }
                button.isEnabled = true
            }
        }
        self.approval = approval
        approvalLabel?.stringValue = approval.question
        approvalAction = action
        updateMetricComposition()
    }

    private func approvalTitle(for action: ConversationApprovalAction) -> String {
        switch action {
        case .approve: "✓ อนุมัติ"
        case .reject: "✕ ไม่อนุมัติ"
        case .requestChanges: "✎ ขอแก้ไข"
        }
    }

    func setApprovalSending(_ sending: Bool, result: String? = nil) {
        approvalSending = sending
        approvalButtons.values.forEach { $0.isEnabled = !sending }
        if let result { approvalButtons[ConversationApprovalAction.approve.rawValue]?.title = result }
    }

    func restoreMetrics() {
        approval = nil
        approvalAction = nil
        approvalSending = false
        updateMetricComposition()
    }

    override convenience init() {
        self.init(
            bridge: SystemModalTouchBarBridge(fullWidth: true),
            taskOpener: WorkspaceTaskOpener(),
            geometryReader: SystemTouchBarGeometryReader(),
            showsPrimaryQuota: !UserDefaults.standard.bool(forKey: "hideFiveHourQuota"),
            fullWidth: true,
            logger: { NSLog("%@", $0) }
        )
    }

    init(
        bridge: any TouchBarBridging,
        taskOpener: any TaskOpening = UnavailableTaskOpener(),
        geometryReader: any TouchBarGeometryReading = SystemTouchBarGeometryReader(),
        showsPrimaryQuota: Bool = true,
        fullWidth: Bool = false,
        modelDisplayConfiguration: @escaping @MainActor () -> ModelDisplayConfiguration = {
            ModelDisplayConfigurationLoader().load()
        },
        logger: @escaping (String) -> Void
    ) {
        self.bridge = bridge
        self.taskOpener = taskOpener
        self.geometryReader = geometryReader
        self.showsPrimaryQuota = showsPrimaryQuota
        self.fullWidth = fullWidth
        self.modelDisplayConfiguration = modelDisplayConfiguration
        self.logger = logger
        super.init()
        bridge.onRestore = { [weak self] in self?.handleControlStripRestore() }
        touchBar.delegate = self
        touchBar.defaultItemIdentifiers = TouchBarLayout.metricItemIdentifiers(
            primaryAvailable: showsPrimaryQuota, fullWidth: fullWidth
        )
    }

    func preparePersistentAccess() {
        let succeeded = fullWidth
            ? bridge.activatePersistentAccess(touchBar)
            : bridge.preparePersistentAccess(touchBar)
        recordPresentation(
            succeeded,
            failureMessage: "Could not set up \(ApplicationVersion.current.displayName) on this Mac or macOS version."
        )
    }

    func restoreAfterWake() {
        if fullWidth { _ = represent() }
    }

    func show(_ snapshot: UsageSnapshot) {
        showStatus(.init(usage: snapshot, session: nil))
    }

    func showStatus(_ status: TouchBarStatusSnapshot) {
        renderedStatus = status
        statusModel = TouchBarStatusViewModel(status: status, modelDisplay: modelDisplayConfiguration())
        if !statusModel.sessions.contains(where: { $0.id == activeSessionID }) {
            activeSessionID = statusModel.sessions.first?.id
        }
        updateMetricComposition()
        refreshViews()
    }

    func showUnavailable() {
        renderedStatus = .init(usage: nil, session: nil)
        statusModel = TouchBarStatusViewModel(status: renderedStatus, modelDisplay: modelDisplayConfiguration())
        activeSessionID = nil
        updateMetricComposition()
        refreshViews()
    }

    func markRenderedStatusStale() {
        renderedStatus = renderedStatus.markingUsageStale()
        statusModel = TouchBarStatusViewModel(status: renderedStatus, modelDisplay: modelDisplayConfiguration())
        refreshViews()
    }

    func represent() -> Bool {
        recordPresentation(
            bridge.presentOnUserRequest(touchBar),
            failureMessage: "\(ApplicationVersion.current.displayName) restoration is unavailable on this Mac or macOS version."
        )
    }

    func hide() {
        bridge.dismissOwnTouchBar()
    }

    @discardableResult
    private func recordPresentation(_ succeeded: Bool, failureMessage: String) -> Bool {
        if succeeded {
            didLogPresentationUnavailable = false
        } else if !didLogPresentationUnavailable {
            didLogPresentationUnavailable = true
            logger(failureMessage)
        }
        return succeeded
    }

    func touchBar(
        _ touchBar: NSTouchBar,
        makeItemForIdentifier identifier: NSTouchBarItem.Identifier
    ) -> NSTouchBarItem? {
        if identifier == .otherItemsProxy { return nil }
        if let control = SystemLevel.allCases.first(where: { $0.buttonIdentifier == identifier }) {
            return makeSystemLevelButton(control)
        }
        if let control = SystemLevel.allCases.first(where: { $0.sliderIdentifier == identifier }) {
            let item = systemSliderItems[control] ?? control.makeSlider()
            systemSliderItems[control] = item
            item.refreshLevel()
            return item
        }
        let item = NSCustomTouchBarItem(identifier: identifier)
        if identifier == Self.approvalQuestion {
            let label = NSTextField(labelWithString: approval?.question ?? "Codex ขออนุมัติ")
            label.lineBreakMode = .byTruncatingTail
            label.font = .systemFont(
                ofSize: ApprovalTouchBarStyle.questionFontSize,
                weight: .semibold
            )
            label.widthAnchor.constraint(equalToConstant: 250).isActive = true
            approvalLabel = label
            item.view = label
            return item
        }
        if let action = approvalAction(for: identifier) {
            let button = makePickerButton(title: approvalTitle(for: action))
            button.isEnabled = !approvalSending
            button.font = .systemFont(
                ofSize: ApprovalTouchBarStyle.actionFontSize,
                weight: .bold
            )
            button.widthAnchor.constraint(
                greaterThanOrEqualToConstant: ApprovalTouchBarStyle.actionMinimumWidth
            ).isActive = true
            button.identifier = NSUserInterfaceItemIdentifier(action.rawValue)
            button.target = self
            button.action = #selector(handleApprovalAction(_:))
            approvalButtons[action.rawValue] = button
            item.view = button
            return item
        }
        if identifier == Self.primaryIdentifier || identifier == Self.secondaryIdentifier {
            let view = RateMetricView(compact: fullWidth)
            view.onTap = { [weak self] in self?.onManualRefresh?() }
            view.translatesAutoresizingMaskIntoConstraints = false
            view.widthAnchor.constraint(equalToConstant: fullWidth
                ? TouchBarLayout.compactCardWidth : TouchBarLayout.rateWidth).isActive = true
            rateViews[identifier] = view
            item.visibilityPriority = identifier == Self.secondaryIdentifier ? .high : .low
            item.view = view
            view.apply(identifier == Self.primaryIdentifier ? statusModel.primary : statusModel.secondary)
            updateQuotaViews()
            return item
        }
        if identifier == Self.sessionIdentifier {
            let view = SessionScrubberView(compact: fullWidth)
            view.onTaskTap = { [weak self] session in
                self?.openTask(session)
            }
            view.translatesAutoresizingMaskIntoConstraints = false
            let resolvedWidth = resolvedSessionWidth()
            let width = view.widthAnchor.constraint(equalToConstant: resolvedWidth)
            width.priority = TouchBarLayout.sessionPreferredPriority
            view.widthAnchor.constraint(
                greaterThanOrEqualToConstant: fullWidth
                    ? TouchBarLayout.compactCardWidth : TouchBarLayout.sessionMinimumWidth
            ).isActive = true
            width.isActive = true
            textWidthConstraints[identifier] = width
            sessionScrubber = view
            item.visibilityPriority = .high
            item.view = view
            view.setViewportWidth(resolvedWidth)
            view.apply(displayedSessions, focusedSessionID: activeSessionID)
            return item
        }
        return nil
    }

    private func approvalAction(for identifier: NSTouchBarItem.Identifier) -> ConversationApprovalAction? {
        switch identifier {
        case Self.approvalApprove: .approve
        case Self.approvalReject: .reject
        case Self.approvalChanges: .requestChanges
        default: nil
        }
    }

    private func makeSystemLevelButton(_ control: SystemLevel) -> NSTouchBarItem {
        let item = NSCustomTouchBarItem(identifier: control.buttonIdentifier)
        let button = NSButton(title: control.label, target: self, action: #selector(toggleSystemLevel(_:)))
        if let image = NSImage(systemSymbolName: control.symbol, accessibilityDescription: control.label) {
            button.image = image
            button.imagePosition = .imageOnly
        }
        button.identifier = NSUserInterfaceItemIdentifier(control.rawValue)
        button.setAccessibilityLabel(control.label)
        button.widthAnchor.constraint(equalToConstant: TouchBarLayout.systemControlWidth).isActive = true
        item.visibilityPriority = .high
        item.view = button
        return item
    }

    @objc private func toggleSystemLevel(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue, let control = SystemLevel(rawValue: raw) else { return }
        activeSystemLevel = activeSystemLevel == control ? nil : control
        if let activeSystemLevel { systemSliderItems[activeSystemLevel]?.refreshLevel() }
        updateMetricComposition()
    }

    @objc private func handleApprovalAction(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue,
              let action = ConversationApprovalAction(rawValue: raw) else { return }
        approvalAction?(action)
    }

    private func makePickerButton(title: String) -> NSButton {
        let button = NSButton(title: title, target: nil, action: nil)
        button.font = .monospacedSystemFont(ofSize: 10, weight: .semibold)
        button.bezelStyle = .rounded
        return button
    }

    private func refreshViews() {
        rateViews[Self.primaryIdentifier]?.apply(statusModel.primary)
        rateViews[Self.secondaryIdentifier]?.apply(statusModel.secondary)
        updateQuotaViews()
        sessionScrubber?.apply(displayedSessions, focusedSessionID: activeSessionID)
    }

    func updateQuotaClock(_ label: String, now: Date) {
        quotaClock = label
        quotaClockDate = now
        updateQuotaViews()
    }

    private func updateQuotaViews() {
        let windows: [(NSTouchBarItem.Identifier, RateWindow?)] = [
            (Self.primaryIdentifier, renderedStatus.usage.flatMap { $0.primaryAvailable ? $0.primary : nil }),
            (Self.secondaryIdentifier, renderedStatus.usage.flatMap { $0.secondaryAvailable ? $0.secondary : nil }),
        ]
        for (identifier, window) in windows {
            guard let view = rateViews[identifier] else { continue }
            let fraction = window.map {
                QuotaTimeDisplay.remainingFraction(
                    until: $0.resetsAt, windowMinutes: $0.windowMinutes, now: quotaClockDate
                )
            }
            view.updateClock(quotaClock, remainingFraction: fraction,
                             showsClock: window != nil || identifier == Self.secondaryIdentifier)
        }
    }

    private var isPrimaryAvailable: Bool {
        showsPrimaryQuota && renderedStatus.usage?.primaryAvailable != false
    }

    private var displayedSessions: [SessionCardViewModel] {
        statusModel.sessions
    }

    private func updateMetricComposition() {
        let width = resolvedSessionWidth()
        let slider = activeSystemLevel?.sliderIdentifier
        let identifiers: [NSTouchBarItem.Identifier]
        if approval == nil {
            identifiers = TouchBarLayout.metricItemIdentifiers(
                primaryAvailable: isPrimaryAvailable, fullWidth: fullWidth, systemSlider: slider
            )
        } else {
            identifiers = [Self.approvalQuestion, Self.approvalApprove, Self.approvalReject, Self.approvalChanges]
                + TouchBarLayout.trailingItems(fullWidth: fullWidth, systemSlider: slider)
        }
        // Reassigning an unchanged identifier list invalidates item views while this
        // private system-modal Touch Bar is presented. A normal 30-second data refresh
        // must update the existing views without rebuilding the composition.
        if touchBar.defaultItemIdentifiers != identifiers {
            touchBar.defaultItemIdentifiers = identifiers
        }
        updateWidthConstraint(
            for: Self.sessionIdentifier,
            constant: width
        )
    }

    private func resolvedSessionWidth() -> CGFloat {
        let available = TouchBarLayout.sessionWidth(
            primaryAvailable: isPrimaryAvailable,
            geometry: geometryReader.read(),
            fullWidth: fullWidth,
            showsSystemSlider: activeSystemLevel != nil
        )
        guard fullWidth else { return available }
        let contentWidth = CGFloat(max(1, displayedSessions.count)) * TouchBarLayout.compactCardWidth
        return min(available, contentWidth)
    }

    private func handleControlStripRestore() {
        // `NSTouchBarItem.isVisible` is not reliable for a private system-modal bar:
        // on hardware it can remain false while the item is visibly rendered. Keep
        // the geometry-derived composition authoritative across collapse/restore.
        updateMetricComposition()
        refreshViews()
        onExplicitRestore?()
    }

    private func updateWidthConstraint(
        for identifier: NSTouchBarItem.Identifier,
        constant: CGFloat
    ) {
        if identifier == Self.sessionIdentifier {
            sessionScrubber?.setViewportWidth(constant)
        }
        guard let constraint = textWidthConstraints[identifier],
              constraint.constant != constant else { return }
        constraint.constant = constant
    }

    private func openTask(_ session: SessionCardViewModel) {
        guard let openURL = session.openURL else { return }
        guard taskOpener.open(openURL) else {
            logger(
                "Could not open task "
                    + SanitizedDiagnostic.identifier(session.threadID ?? session.id) + "."
            )
            return
        }
        activeSessionID = session.id
        sessionScrubber?.apply(displayedSessions, focusedSessionID: session.id)
    }

}

@MainActor
final class RateMetricView: NSStackView {
    private let nameLabel = NSTextField(labelWithString: "")
    private let clockLabel = NSTextField(labelWithString: "")
    private let percentLabel = NSTextField(labelWithString: "")
    private let staleLabel = NSTextField(labelWithString: "•")
    private let progress = ProgressTrackView()
    var onTap: (@MainActor @Sendable () -> Void)?

    init(compact: Bool) {
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        orientation = .vertical
        spacing = 3
        alignment = .leading
        let details = [clockLabel, percentLabel, staleLabel]
        let header = compact ? NSStackView() : NSStackView(views: [nameLabel] + details)
        header.orientation = .horizontal
        header.spacing = compact ? 4 : 5
        if compact {
            header.distribution = .gravityAreas
            header.addView(nameLabel, in: .leading)
            for label in details { header.addView(label, in: .trailing) }
        } else {
            header.distribution = .fill
        }
        clockLabel.textColor = .secondaryLabelColor
        clockLabel.font = .systemFont(ofSize: 9, weight: .regular)
        clockLabel.lineBreakMode = .byTruncatingTail
        nameLabel.font = .systemFont(ofSize: 10, weight: .semibold)
        percentLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .bold)
        staleLabel.font = .monospacedSystemFont(ofSize: 11, weight: .bold)
        staleLabel.textColor = .systemYellow
        staleLabel.isHidden = true
        clockLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addArrangedSubview(header)
        addArrangedSubview(progress)
        header.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
        progress.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
        progress.heightAnchor.constraint(equalToConstant: 5).isActive = true
        addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(handleTap)))
    }

    required init?(coder: NSCoder) { nil }

    @objc private func handleTap() {
        onTap?()
    }

    override func accessibilityPerformPress() -> Bool {
        guard let onTap else { return false }
        onTap()
        return true
    }

    func apply(_ model: RateMetricViewModel) {
        setAccessibilityLabel(
            "Refresh \(model.label) quota" + (model.isStale ? ", data delayed" : "")
        )
        nameLabel.stringValue = model.label
        let resetHelp = model.resetText.hasPrefix("↻ ") ? "Quota resets " + model.resetText.dropFirst(2) : nil
        toolTip = resetHelp
        setAccessibilityHelp(resetHelp)
        percentLabel.stringValue = model.percentText
        percentLabel.textColor = model.color.systemColor
        staleLabel.isHidden = !model.isStale
        progress.fraction = model.progress
        progress.fillColor = model.color.systemColor
    }

    var resetTrackFraction: Double? { progress.remainingFraction }

    func updateClock(_ text: String, remainingFraction: Double?, showsClock: Bool) {
        clockLabel.isHidden = !showsClock
        clockLabel.stringValue = text
        clockLabel.setAccessibilityLabel("Local time " + text)
        progress.remainingFraction = remainingFraction
    }
}

@MainActor
private final class ProgressTrackView: NSView {
    var fraction: Double = 0 { didSet { needsDisplay = true } }
    var fillColor: NSColor = .systemGreen { didSet { needsDisplay = true } }
    var remainingFraction: Double? { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds, xRadius: 2.5, yRadius: 2.5)
        NSColor.quaternaryLabelColor.setFill()
        path.fill()
        let width = bounds.width * min(1, max(0, fraction))
        if width > 0 {
            fillColor.setFill()
            NSBezierPath(
                roundedRect: NSRect(x: 0, y: 0, width: width, height: bounds.height),
                xRadius: 2.5,
                yRadius: 2.5
            ).fill()
        }
        if let remainingFraction, remainingFraction > 0 {
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            QuotaResetTrack.fill(in: bounds, fraction: remainingFraction)
            NSGraphicsContext.restoreGraphicsState()
        }
    }
}

@MainActor
private final class SessionScrubberView: NSScrubber, NSScrubberDataSource, NSScrubberDelegate {
    private struct Viewport {
        let leadingIndex: Int
        let visibleIDs: [String]
    }

    private static let cardIdentifier = NSUserInterfaceItemIdentifier("codex.session-card")
    private var models: [SessionCardViewModel] = []
    private var orderedIDs: [String] = []
    private var focusedSessionID: String?
    private var viewportWidth = TouchBarLayout.sessionMinimumWidth
    private var visibleCardCount = 1
    private var visibleRange: NSRange?
    private var isInteracting = false
    private var pendingRefresh: (models: [SessionCardViewModel], focus: String?)?
    private let compact: Bool
    var onTaskTap: ((SessionCardViewModel) -> Void)?

    init(compact: Bool) {
        self.compact = compact
        super.init(frame: .zero)
        dataSource = self
        delegate = self
        scrubberLayout = NSScrubberProportionalLayout(numberOfVisibleItems: 1)
        mode = .free
        itemAlignment = .leading
        isContinuous = false
        showsArrowButtons = false
        showsAdditionalContentIndicators = true
        register(SessionScrubberItemView.self, forItemIdentifier: Self.cardIdentifier)
        heightAnchor.constraint(equalToConstant: 30).isActive = true
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Codex tasks, swipe horizontally and tap a card to open it")
    }

    required init(coder: NSCoder) {
        fatalError("SessionScrubberView does not support NSCoding")
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: 30)
    }

    func apply(_ models: [SessionCardViewModel], focusedSessionID: String?) {
        let ids = models.map(\.id)
        let identityChanged = ids != orderedIDs
        if isInteracting {
            pendingRefresh = (models, focusedSessionID)
            let updates = Dictionary(models.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            self.models = self.models.map { updates[$0.id] ?? $0 }
            refreshVisibleItems()
            return
        }

        let viewport = captureViewport()
        self.models = models
        let focusChanged = self.focusedSessionID != focusedSessionID
        self.focusedSessionID = focusedSessionID
        let layoutChanged = updateVisibleCardCount()
        if identityChanged || layoutChanged {
            orderedIDs = ids
            reloadPreservingViewport(viewport)
        } else {
            refreshVisibleItems()
            if focusChanged {
                updateSelection()
                restoreViewport(viewport)
            }
        }
    }

    override func layout() {
        super.layout()
        if bounds.width > 0 { setViewportWidth(bounds.width) }
    }

    func setViewportWidth(_ width: CGFloat) {
        // The geometry estimate is useful before attachment; once laid out,
        // only the actual allocation can tell us how many readable cards fit.
        let allocatedWidth = bounds.width > 0 ? bounds.width : width
        let minimum = compact ? TouchBarLayout.compactCardWidth : TouchBarLayout.sessionMinimumWidth
        viewportWidth = max(minimum, allocatedWidth)
        guard !isInteracting else { return }
        let viewport = captureViewport()
        guard updateVisibleCardCount() else { return }
        reloadPreservingViewport(viewport)
    }

    private func updateVisibleCardCount() -> Bool {
        let count = TouchBarLayout.visibleSessionCardCount(
            sessionWidth: viewportWidth,
            sessionCount: models.count,
            compact: compact
        )
        guard count != visibleCardCount else { return false }
        visibleCardCount = count
        scrubberLayout = NSScrubberProportionalLayout(numberOfVisibleItems: count)
        return true
    }

    private func refreshVisibleItems() {
        for index in models.indices {
            (itemViewForItem(at: index) as? SessionScrubberItemView)?.apply(models[index])
        }
    }

    private func updateSelection() {
        let index = orderedIDs.firstIndex(where: { $0 == focusedSessionID }) ?? -1
        if selectedIndex != index { selectedIndex = index }
    }

    private func captureViewport() -> Viewport? {
        guard orderedIDs.count > visibleCardCount else { return nil }
        let rect = scrubberLayout.visibleRect
        let indexes = scrubberLayout.layoutAttributesForItems(in: rect)
            .filter { $0.frame.maxX > rect.minX + 1 && $0.frame.minX < rect.maxX - 1 }
            .map(\.itemIndex).filter(orderedIDs.indices.contains).sorted()
        if let first = indexes.first {
            return Viewport(leadingIndex: first, visibleIDs: indexes.map { orderedIDs[$0] })
        }
        guard let visibleRange, orderedIDs.indices.contains(visibleRange.location), visibleRange.length > 0 else {
            return nil
        }
        let end = visibleRange.location + min(visibleRange.length, orderedIDs.count - visibleRange.location)
        return Viewport(leadingIndex: visibleRange.location, visibleIDs: Array(orderedIDs[visibleRange.location..<end]))
    }

    private func reloadPreservingViewport(_ viewport: Viewport?) {
        visibleRange = nil
        reloadData()
        updateSelection()
        restoreViewport(viewport)
    }

    private func restoreViewport(_ viewport: Viewport?) {
        guard let viewport, !orderedIDs.isEmpty else { return }
        let lastLeadingIndex = max(0, orderedIDs.count - visibleCardCount)
        let matchingIndex = viewport.visibleIDs.lazy.compactMap { self.orderedIDs.firstIndex(of: $0) }
            .first { $0 > 0 }
        let index = viewport.leadingIndex == 0 ? 0 : (matchingIndex ?? viewport.leadingIndex)
        scrollItem(at: min(index, lastLeadingIndex), to: .leading)
    }

    func scrubber(_ scrubber: NSScrubber, didChangeVisibleRange visibleRange: NSRange) {
        self.visibleRange = visibleRange
    }

    func didBeginInteracting(with scrubber: NSScrubber) { isInteracting = true }
    func didFinishInteracting(with scrubber: NSScrubber) { finishInteraction() }
    func didCancelInteracting(with scrubber: NSScrubber) { finishInteraction() }

    private func finishInteraction() {
        isInteracting = false
        if let pendingRefresh {
            self.pendingRefresh = nil
            apply(pendingRefresh.models, focusedSessionID: pendingRefresh.focus)
        } else {
            setViewportWidth(viewportWidth)
        }
    }

    func numberOfItems(for scrubber: NSScrubber) -> Int { models.count }

    func scrubber(_ scrubber: NSScrubber, viewForItemAt index: Int) -> NSScrubberItemView {
        guard let item = makeItem(
            withIdentifier: Self.cardIdentifier,
            owner: nil
        ) as? SessionScrubberItemView else {
            return SessionScrubberItemView(frame: .zero)
        }
        if compact { item.useCompactWidth() }
        item.apply(models[index])
        item.onTaskTap = onTaskTap
        return item
    }

    func scrubber(_ scrubber: NSScrubber, didSelectItemAt selectedIndex: Int) {
        guard models.indices.contains(selectedIndex) else { return }
        let model = models[selectedIndex]
        guard model.openURL != nil else { return }
        onTaskTap?(model)
    }
}

@MainActor
private final class SessionScrubberItemView: NSScrubberItemView {
    private let card = SessionCardView()

    var onTaskTap: ((SessionCardViewModel) -> Void)? {
        didSet { card.onTaskTap = onTaskTap }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        card.translatesAutoresizingMaskIntoConstraints = false
        addSubview(card)
        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            card.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            card.topAnchor.constraint(equalTo: topAnchor),
            card.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func useCompactWidth() {
        card.useCompactWidth()
    }

    func apply(_ model: SessionCardViewModel) {
        card.apply(model)
    }
}

@MainActor
private final class SessionCardView: NSView {
    private let backdrop = SessionBackdropView()
    private let dot = StatusDotView()
    private let stateLabel = NSTextField(labelWithString: "")
    private let taskLabel = NSTextField(labelWithString: "")
    private let elapsedLabel = NSTextField(labelWithString: "")
    private let modelLabel = NSTextField(labelWithString: "")
    private let contextLabel = NSTextField(labelWithString: "")
    private let cumulativeLabel = NSTextField(labelWithString: "")
    private let cumulativeSpacer = NSView()
    private let contextProgress = ProgressTrackView()
    private let details = NSStackView()
    private let separator = NSBox()
    private var representedModel: SessionCardViewModel?
    private lazy var minimumWidth = widthAnchor.constraint(
        greaterThanOrEqualToConstant: TouchBarLayout.sessionCardMinimumWidth
    )
    private lazy var contextTrackWidth = contextProgress.widthAnchor.constraint(equalToConstant: 38)
    var onTaskTap: ((SessionCardViewModel) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        minimumWidth.isActive = true
        heightAnchor.constraint(equalToConstant: 30).isActive = true

        stateLabel.font = .monospacedSystemFont(ofSize: 8, weight: .bold)
        stateLabel.identifier = NSUserInterfaceItemIdentifier("codex.task-state")
        taskLabel.font = .systemFont(ofSize: 9, weight: .semibold)
        taskLabel.lineBreakMode = .byTruncatingTail
        taskLabel.identifier = NSUserInterfaceItemIdentifier("codex.task-name")
        elapsedLabel.font = .monospacedDigitSystemFont(ofSize: 8, weight: .medium)
        elapsedLabel.textColor = .secondaryLabelColor
        elapsedLabel.identifier = NSUserInterfaceItemIdentifier("codex.task-elapsed")
        modelLabel.font = .monospacedSystemFont(ofSize: 8, weight: .semibold)
        modelLabel.textColor = .systemCyan
        modelLabel.lineBreakMode = .byTruncatingMiddle
        modelLabel.identifier = NSUserInterfaceItemIdentifier("codex.task-model-effort")
        contextLabel.font = .monospacedDigitSystemFont(ofSize: 9, weight: .semibold)
        contextLabel.alignment = .right
        contextLabel.identifier = NSUserInterfaceItemIdentifier("codex.task-context-percent")
        cumulativeLabel.font = .monospacedDigitSystemFont(ofSize: 8, weight: .medium)
        cumulativeLabel.textColor = .secondaryLabelColor
        cumulativeLabel.alignment = .right
        cumulativeLabel.identifier = NSUserInterfaceItemIdentifier("codex.task-cumulative-tokens")
        contextProgress.fillColor = .systemBlue
        contextProgress.identifier = NSUserInterfaceItemIdentifier("codex.task-context-progress")

        let header = NSStackView(views: [dot, stateLabel, taskLabel, elapsedLabel])
        header.distribution = .fill
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 4
        [modelLabel, contextProgress, contextLabel, cumulativeSpacer, cumulativeLabel]
            .forEach(details.addArrangedSubview)
        details.orientation = .horizontal
        details.alignment = .centerY
        details.spacing = 5
        details.identifier = NSUserInterfaceItemIdentifier("codex.task-details")
        let content = NSStackView(views: [header, details])
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 1
        content.translatesAutoresizingMaskIntoConstraints = false

        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        backdrop.frame = bounds
        backdrop.autoresizingMask = [.width, .height]
        addSubview(backdrop)
        addSubview(content)
        addSubview(separator)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: separator.leadingAnchor, constant: -7),
            content.centerYAnchor.constraint(equalTo: centerYAnchor),
            header.widthAnchor.constraint(equalTo: content.widthAnchor),
            details.widthAnchor.constraint(equalTo: content.widthAnchor),
            contextTrackWidth,
            contextProgress.heightAnchor.constraint(equalToConstant: 4),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),
            separator.topAnchor.constraint(equalTo: topAnchor, constant: 3),
            separator.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3),
            separator.widthAnchor.constraint(equalToConstant: 1),
        ])
        taskLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        taskLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        elapsedLabel.alignment = .right
        elapsedLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        elapsedLabel.setContentHuggingPriority(.required, for: .horizontal)
        modelLabel.setContentHuggingPriority(.required, for: .horizontal)
        contextLabel.setContentHuggingPriority(.required, for: .horizontal)
        contextLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        cumulativeLabel.setContentHuggingPriority(.required, for: .horizontal)
        cumulativeLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        cumulativeSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        contextProgress.setContentHuggingPriority(.required, for: .horizontal)
        setAccessibilityElement(true)
    }

    required init?(coder: NSCoder) { nil }

    func useCompactWidth() {
        minimumWidth.constant = TouchBarLayout.compactCardWidth - 8
        contextTrackWidth.constant = 12
        details.spacing = 2
        modelLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    override func accessibilityPerformPress() -> Bool {
        guard let representedModel,
              representedModel.openURL != nil else { return false }
        onTaskTap?(representedModel)
        return true
    }

    func apply(_ model: SessionCardViewModel) {
        representedModel = model
        stateLabel.stringValue = model.stateText
        taskLabel.stringValue = model.taskText
        taskLabel.toolTip = [model.taskText, model.cumulativeTokenHelp].compactMap { $0 }.joined(separator: "\n")
        cumulativeLabel.stringValue = model.cumulativeTokenText ?? ""
        cumulativeLabel.isHidden = model.cumulativeTokenText == nil
        cumulativeSpacer.isHidden = cumulativeLabel.isHidden
        cumulativeLabel.toolTip = model.cumulativeTokenHelp
        elapsedLabel.stringValue = model.elapsedText ?? ""
        elapsedLabel.isHidden = model.elapsedText == nil
        modelLabel.stringValue = model.modelDetailText
        modelLabel.isHidden = modelLabel.stringValue.isEmpty
        modelLabel.setAccessibilityLabel(
            model.modelEffortText.map { "Model and effort \($0) for \(model.taskText)" }
        )
        setAccessibilityRole(model.openURL == nil ? .group : .button)
        contextLabel.stringValue = model.contextPercent.map { "\($0)%" } ?? ""
        contextLabel.isHidden = model.contextPercent == nil
        contextProgress.fraction = model.contextProgress ?? 0
        contextProgress.isHidden = model.contextProgress == nil
        details.isHidden = modelLabel.isHidden && model.contextPercent == nil && cumulativeLabel.isHidden
        backdrop.apply(model)
        let color = model.stateColor
        dot.apply(
            state: model.state,
            color: color,
            isCompactingContext: model.isCompactingContext
        )
        stateLabel.textColor = color
        setAccessibilityLabel(
            [
                model.openURL == nil ? nil : "Open task",
                model.taskText,
                model.stateText,
                model.elapsedText.map { model.isCurrentElapsedTime ? "current turn elapsed \($0)" : "last turn took \($0)" },
                model.modelEffortText.map { "model and effort \($0)" },
                model.isFastMode ? "fast mode" : nil,
                model.contextPercent.map { "context \($0) percent" },
                model.cumulativeTokens.map { "\($0.formatted()) cumulative tokens" },
                model.isCompactingContext ? "compacting context" : nil,
            ]
                .compactMap { $0 }
                .joined(separator: ", ")
        )
    }


}

@MainActor
final class StatusDotView: NSView {
    private var previousState: SessionExecutionState?
    private var previousCompacting = false
    private var previousReduceMotion = false

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    private let dotLayer = CALayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 7).isActive = true
        heightAnchor.constraint(equalToConstant: 7).isActive = true
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        identifier = NSUserInterfaceItemIdentifier("codex.status-indicator")
        wantsLayer = true
        dotLayer.bounds = CGRect(x: 0, y: 0, width: 7, height: 7)
        dotLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        dotLayer.position = CGPoint(x: 3.5, y: 3.5)
        dotLayer.cornerRadius = 3.5
        layer?.addSublayer(dotLayer)
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dotLayer.position = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.commit()
    }

    func apply(
        state: SessionExecutionState,
        color: NSColor,
        isCompactingContext: Bool
    ) {
        isHidden = false
        dotLayer.isHidden = false
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        dotLayer.backgroundColor = color.cgColor
        dotLayer.shadowColor = color.cgColor
        guard previousState != state || previousCompacting != isCompactingContext
                || previousReduceMotion != reduceMotion else { return }
        previousState = state
        previousCompacting = isCompactingContext
        previousReduceMotion = reduceMotion
        dotLayer.removeAllAnimations()
        dotLayer.shadowOffset = .zero
        dotLayer.shadowRadius = 0
        dotLayer.shadowOpacity = 0
        dotLayer.opacity = 1
        dotLayer.cornerRadius = isCompactingContext ? 1 : 3.5

        guard !reduceMotion else { return }
        if isCompactingContext {
            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = 0.68
            scale.toValue = 1.16
            scale.duration = 0.58
            scale.autoreverses = true
            scale.repeatCount = .infinity
            scale.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            dotLayer.add(scale, forKey: "codex-compacting")
            return
        }
        switch state {
        case .working:
            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = 0.72
            scale.toValue = 1.18
            let opacity = CABasicAnimation(keyPath: "opacity")
            opacity.fromValue = 0.45
            opacity.toValue = 1
            let breathing = CAAnimationGroup()
            breathing.animations = [scale, opacity]
            breathing.duration = 0.9
            breathing.autoreverses = true
            breathing.repeatCount = .infinity
            breathing.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            dotLayer.add(breathing, forKey: "codex-working")
        case .syncing:
            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = 0.68
            scale.toValue = 1.08
            let opacity = CABasicAnimation(keyPath: "opacity")
            opacity.fromValue = 0.28
            opacity.toValue = 1
            let synchronizing = CAAnimationGroup()
            synchronizing.animations = [scale, opacity]
            synchronizing.duration = 1.15
            synchronizing.autoreverses = true
            synchronizing.repeatCount = .infinity
            synchronizing.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            dotLayer.add(synchronizing, forKey: "codex-syncing")
        case .waiting:
            dotLayer.shadowRadius = 4
            dotLayer.shadowOpacity = 0.9
            let attention = CAKeyframeAnimation(keyPath: "opacity")
            attention.values = [1, 0.22, 1, 0.22, 1]
            attention.keyTimes = [0, 0.16, 0.34, 0.52, 1]
            attention.duration = 1.35
            attention.repeatCount = .infinity
            attention.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            dotLayer.add(attention, forKey: "codex-waiting")
        case .error, .idle, .unknown:
            break
        }
    }
}
