import Foundation
import Observation

extension Prefs {
    static let calendarPageEnabled = PrefKey("calendar.pageEnabled", true)
    static let calendarShowsInNotch = PrefKey("calendar.showsInNotch", true)
    static let calendarShowsReminders = PrefKey("calendar.showsReminders", false)
    static let calendarHidden = PrefKey("calendar.hidden", [CalendarInfo.ID]())
    static let calendarForNewEvents = PrefKey("calendar.forNewEvents", "")
}

extension Array: PrefValue where Element == String {
    init?(storedValue: Any) { guard let value = storedValue as? [String] else { return nil }; self = value }
    var storedValue: Any { self }
}

struct CalendarConfig: Equatable {
    var isEnabled: Bool
    var showsInNotch: Bool
    var showsReminders: Bool
    var hidden: Set<CalendarInfo.ID>

    static var current: CalendarConfig {
        CalendarConfig(isEnabled: Prefs.get(Prefs.calendarPageEnabled),
                       showsInNotch: Prefs.get(Prefs.calendarShowsInNotch),
                       showsReminders: Prefs.get(Prefs.calendarShowsReminders),
                       hidden: Set(Prefs.get(Prefs.calendarHidden)))
    }
}

@MainActor
@Observable
final class CalendarService {
    private(set) var config = CalendarConfig.current
    private(set) var calendars: [CalendarInfo] = []
    private(set) var featured: FeaturedEvent?
    private var agendas: [Date: Agenda] = [:]

    @ObservationIgnored private var backend: any CalendarBackend
    @ObservationIgnored private var shown: [MonthGrid] = []
    @ObservationIgnored private var recentMonths: [Date] = []
    @ObservationIgnored private var edition = 0
    @ObservationIgnored private var editions: [Date: Int] = [:]
    @ObservationIgnored private var needsLoading = false
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var loadedAccess: Access?
    @ObservationIgnored private var laterReload: Task<Void, Never>?
    @ObservationIgnored private var nextChange: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init(backend: any CalendarBackend = EventKitCalendar()) {
        self.backend = backend
    }

    func start() {
        guard observers.isEmpty else { return }
        observe(UserDefaults.didChangeNotification) { $0.apply(.current) }
        observe(EventKitCalendar.didChange) { $0.reloadSoon() }
        observe(Permissions.didRefresh) { if let loaded = $0.loadedAccess, $0.access != loaded { $0.reload() } }
        for name in [Notification.Name.NSCalendarDayChanged, .NSSystemTimeZoneDidChange, .NSSystemClockDidChange] {
            observe(name) { $0.reload() }
        }
        reload()
    }

    var activity: ActivityCandidate? {
        featured.map { ActivityCandidate(activity: .calendar, urgency: .ambient, since: $0.since) }
    }

    func agenda(for grid: MonthGrid) -> Agenda? { agendas[grid.month] }

    func show(_ grids: [MonthGrid]) {
        shown = grids
        let months = grids.map(\.month)
        recentMonths = Array((months + recentMonths.filter { !months.contains($0) }).prefix(4))
        let kept = agendas.filter { recentMonths.contains($0.key) || $0.key == thisMonth.month }
        if kept.count < agendas.count { agendas = kept }
        load()
    }

    func refresh() { reload() }

    func setShowsReminders(_ on: Bool) {
        Prefs.set(Prefs.calendarShowsReminders, on)
        apply(.current)
        if on, Permission.reminders.status == .notAsked { Permission.reminders.allow() }
    }

    func setShown(_ isShown: Bool, calendar: CalendarInfo.ID) {
        let hidden = isShown ? config.hidden.subtracting([calendar]) : config.hidden.union([calendar])
        Prefs.set(Prefs.calendarHidden, hidden.sorted())
        apply(.current)
    }

    func add(_ draft: EventDraft, to calendar: CalendarInfo.ID?) async throws -> CalendarEvent {
        let event = try await backend.add(draft, to: calendar)
        reload()
        return event
    }

    func setCompleted(_ isCompleted: Bool, reminder: CalendarReminder.ID) {
        Task {
            try? await backend.setCompleted(isCompleted, reminder: reminder)
            reload()
        }
    }

    #if DEBUG
    func debugUse(_ backend: any CalendarBackend) {
        self.backend = backend
        reload()
    }
    #endif

    private func observe(_ name: Notification.Name, _ handler: @escaping @MainActor (CalendarService) -> Void) {
        observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { handler(self) } }
        })
    }

    private func apply(_ new: CalendarConfig) {
        guard new != config else { return }
        config = new
        reload()
    }

    private var thisMonth: MonthGrid { MonthGrid(containing: .now, calendar: .autoupdatingCurrent) }

    private var nextGrid: MonthGrid? {
        let grids = shown + [thisMonth]
        return grids.first { agendas[$0.month] == nil } ?? grids.first { editions[$0.month] != edition }
    }

    private func reloadSoon() {
        laterReload?.cancel()
        laterReload = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            reload()
        }
    }

    private func reload() {
        laterReload?.cancel()
        edition += 1
        load()
    }

    private func load() {
        needsLoading = true
        guard loading == nil else { return }
        loading = Task {
            while needsLoading {
                needsLoading = false
                let access = access
                if access != loadedAccess {
                    if loadedAccess != nil { await backend.accessChanged() }
                    loadedAccess = access
                    edition += 1
                }
                if config.isEnabled, access.events { await readCalendars(access) } else { forgetCalendars() }
                updateFeatured()
            }
            loading = nil
        }
    }

    private struct Access: Equatable {
        let events, reminders: Bool
    }

    private var access: Access { Access(events: Permission.calendars.isAllowed, reminders: Permission.reminders.isAllowed) }

    private func readCalendars(_ access: Access) async {
        let calendars = await backend.calendars(access.reminders ? [.events, .reminders] : [.events])
        if calendars != self.calendars { self.calendars = calendars }
        let edition = edition
        while edition == self.edition, let grid = nextGrid {
            let agenda = await fetch(grid, reminders: config.showsReminders && access.reminders)
            editions[grid.month] = edition
            if agenda != agendas[grid.month] { agendas[grid.month] = agenda }
        }
    }

    private func forgetCalendars() {
        if !agendas.isEmpty { agendas = [:] }
        if !calendars.isEmpty { calendars = [] }
    }

    private func fetch(_ grid: MonthGrid, reminders wantsReminders: Bool) async -> Agenda {
        let events = await backend.events(in: grid.interval, hiding: config.hidden)
        let reminders = wantsReminders ? await backend.reminders(in: grid.interval, hiding: config.hidden) : []
        return Agenda(events: events, reminders: reminders, in: grid, now: .now, calendar: .autoupdatingCurrent)
    }

    private func updateFeatured() {
        nextChange?.cancel()
        let now = Date.now
        let events = config.showsInNotch ? agendas[thisMonth.month]?.events ?? [] : []
        let featured = FeaturedEvent(among: events, at: now)
        if featured != self.featured { self.featured = featured }
        guard let change = FeaturedEvent.nextChange(among: events, after: now) else { return }
        nextChange = Task { [weak self] in
            try? await Task.sleep(for: .seconds(change.timeIntervalSinceNow))
            guard !Task.isCancelled else { return }
            self?.updateFeatured()
        }
    }
}
