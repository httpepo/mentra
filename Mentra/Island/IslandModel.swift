import AppKit
import Observation

enum IslandPage: String, CaseIterable, Identifiable {
    case nowPlaying, calendar, weather, agent, shelf
    var id: Self { self }

    var title: String {
        switch self {
        case .nowPlaying: "Now Playing"
        case .calendar: "Calendar"
        case .weather: "Weather"
        case .agent: "Agents"
        case .shelf: "Shelf"
        }
    }
}

/// One island window's state. What it shows is derived, never stored twice:
/// the user's intent (hovering, expanded, page, a file drag over the island) plus the shared hub decide `presentation`.
@MainActor
@Observable
final class IslandModel {
    enum Presentation: Equatable {
        case idle
        case overlay(Overlay)
        case activity(LiveActivity)
        case expanded(IslandPage)
        case dropping(DropZone)

        /// Content with the same identity updates in place; a new identity cross-fades.
        var contentID: String {
            switch self {
            case .idle: "idle"
            case .overlay(let overlay): "overlay.\(overlay.kind.rawValue)"
            case .activity(let activity): "activity.\(activity)"
            case .expanded(let page): "expanded.\(page.rawValue)"
            case .dropping: "dropping"
            }
        }
    }

    let hub: Hub
    var metrics: NotchMetrics
    private(set) var isHovering = false
    private(set) var isExpanded = false
    private(set) var dropZone: DropZone?
    var page: IslandPage = .nowPlaying { didSet { pageBeforeEvent = nil } }
    /// True while the Now Playing page shows the playing app's queue in place of the song's name and progress.
    /// Every opening of the island starts on the song.
    var isShowingQueue = false
    var calendarPage = CalendarPageState()

    @ObservationIgnored private var hoverTask: Task<Void, Never>?
    @ObservationIgnored private var pageBeforeEvent: IslandPage?

    init(hub: Hub, metrics: NotchMetrics) {
        self.hub = hub
        self.metrics = metrics
    }

    var presentation: Presentation {
        if let dropZone { return .dropping(dropZone) }
        if isExpanded { return .expanded(pages.contains(page) ? page : .nowPlaying) }
        if let overlay = hub.overlays.current { return .overlay(overlay) }
        if let activity = hub.primaryActivity { return .activity(activity) }
        return .idle
    }

    var isTakingText: Bool { presentation == .expanded(.calendar) && calendarPage.side == .newEvent }

    var islandSize: IslandSize {
        switch presentation {
        case .idle: .notch
        case .overlay(let overlay): overlay.kind.islandSize
        case .activity: .compact
        case .expanded, .dropping: .expanded
        }
    }

    /// Extends above the screen edge so the very top row of pixels counts.
    func interactiveRect(on screenFrame: CGRect) -> CGRect {
        let body = metrics.size(for: islandSize)
        var rect = CGRect(x: screenFrame.midX - body.width / 2, y: screenFrame.maxY - body.height,
                          width: body.width, height: body.height + 8)
        if islandSize == .notch { rect = rect.insetBy(dx: -10, dy: -6) }
        return rect
    }

    var pages: [IslandPage] {
        var pages: [IslandPage] = [.nowPlaying]
        if hub.calendar.config.isEnabled { pages.append(.calendar) }
        if hub.weather.config.isEnabled { pages.append(.weather) }
        if hub.agent.hasSessions { pages.append(.agent) }
        if hub.shelf.hasItems { pages.append(.shelf) }
        return pages
    }

    // MARK: Intent

    func hoverChanged(_ hovering: Bool) {
        guard hovering != isHovering else { return }
        isHovering = hovering
        if !hovering { fileDragEnded() }
        hoverTask?.cancel()
        guard Prefs.get(Prefs.expandOnHover) else { return }
        if hovering, !isExpanded {
            hoverTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, !Task.isCancelled, self.isHovering, self.dropZone == nil else { return }
                self.expand()
            }
        } else if !hovering, isExpanded {
            collapseUnlessHovering(after: .milliseconds(200))
        }
    }

    private func collapseUnlessHovering(after delay: Duration) {
        hoverTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, !Task.isCancelled, !self.isHovering, !self.isTakingText else { return }
            self.collapse()
        }
    }

    func tap() {
        if isExpanded { collapse() } else { expand() }
    }

    func expand(on page: IslandPage? = nil) {
        if let page { self.page = page }
        guard !isExpanded else { return }
        if page == nil, hub.primaryActivity == .agent { self.page = .agent }
        if page == nil { turnToEvent(hub.primaryActivity == .calendar) }
        isShowingQueue = false
        calendarPage.reopen()
        isExpanded = true
        if Prefs.get(Prefs.haptics) {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
    }

    private func turnToEvent(_ isShowing: Bool) {
        if isShowing, page != .calendar {
            let earlier = page
            page = .calendar
            pageBeforeEvent = earlier
        } else if !isShowing, let pageBeforeEvent {
            page = pageBeforeEvent
        }
    }

    func collapse() {
        hoverTask?.cancel()
        isExpanded = false
    }

    func endNewEvent(on day: Date? = nil) {
        calendarPage.draft = ""
        calendarPage.side = .month
        if let day { calendarPage.select(day) }
        if !isHovering, Prefs.get(Prefs.expandOnHover) { collapseUnlessHovering(after: .milliseconds(1500)) }
    }

    /// Moves `step` pages along (positive = next), wrapping around.
    func flip(by step: Int) {
        let pages = pages
        guard pages.count > 1, let index = pages.firstIndex(of: page) ?? pages.firstIndex(of: .nowPlaying) else { return }
        page = pages[(index + step + pages.count) % pages.count]
        if Prefs.get(Prefs.haptics) {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }

    func fileDragMoved(over zone: DropZone) {
        guard zone != dropZone else { return }
        let feedback: NSHapticFeedbackManager.FeedbackPattern = dropZone == nil ? .levelChange : .alignment
        dropZone = zone
        if Prefs.get(Prefs.haptics) {
            NSHapticFeedbackManager.defaultPerformer.perform(feedback, performanceTime: .now)
        }
    }

    func fileDragEnded() {
        dropZone = nil
    }

    func filesDropped(_ urls: [URL], on zone: DropZone) {
        dropZone = nil
        guard !urls.isEmpty else { return }
        switch zone {
        case .shelf:
            hub.shelf.add(urls)
            expand(on: .shelf)
        case .airDrop:
            hub.shelf.airDrop(urls)
            collapse()
        }
    }
}
