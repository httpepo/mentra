import Foundation

struct CalendarColor: Hashable {
    var red: Double
    var green: Double
    var blue: Double
}

struct CalendarInfo: Identifiable, Hashable {
    enum Kind: Hashable {
        case events, reminders
    }

    var id: String
    var title: String
    var account: String
    var color: CalendarColor
    var kind: Kind
    var isWritable: Bool
    var isDefault: Bool
}

struct CalendarEvent: Identifiable, Hashable {
    struct ID: Hashable {
        var item: String
        var start: Date
    }

    var id: ID
    var title: String
    var end: Date
    var isAllDay: Bool
    var calendar: CalendarInfo
    var location: String?
    var notes: String?
    var meeting: MeetingLink?
    var appURL: URL?

    var start: Date { id.start }

    func isRunning(at now: Date) -> Bool { !isAllDay && start <= now && now < end }
}

struct CalendarReminder: Identifiable, Hashable {
    var id: String
    var title: String
    var due: Date
    var hasTime: Bool
    var completed: Date?
    var list: CalendarInfo

    var isCompleted: Bool { completed != nil }

    func isOverdue(at now: Date, calendar: Calendar) -> Bool {
        !isCompleted && due < (hasTime ? now : calendar.startOfDay(for: now))
    }
}

enum AgendaItem: Identifiable, Hashable {
    enum ID: Hashable {
        case event(CalendarEvent.ID)
        case reminder(CalendarReminder.ID)
    }

    case event(CalendarEvent)
    case reminder(CalendarReminder)

    var id: ID {
        switch self {
        case .event(let event): .event(event.id)
        case .reminder(let reminder): .reminder(reminder.id)
        }
    }
}

struct MonthGrid: Hashable {
    let month: Date
    let days: [Date]
    let interval: DateInterval

    init(containing date: Date, calendar: Calendar) {
        let month = calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
        let leadingDays = (calendar.component(.weekday, from: month) - calendar.firstWeekday + 7) % 7
        let days = (0...42).map { index in
            calendar.startOfDay(for: calendar.date(byAdding: .day, value: index - leadingDays, to: month) ?? month)
        }
        self.month = month
        self.days = Array(days.dropLast())
        interval = DateInterval(start: days[0], end: days[42])
    }
}

struct Agenda: Equatable {
    let events: [CalendarEvent]
    private let itemsByDay: [Date: [AgendaItem]]

    init(events: [CalendarEvent], reminders: [CalendarReminder], in grid: MonthGrid, now: Date, calendar: Calendar) {
        self.events = events
        let today = calendar.startOfDay(for: now)
        let remindersByDay = Dictionary(grouping: reminders) { reminder in
            let day = calendar.startOfDay(for: reminder.due)
            let wasDoneEarlier = reminder.completed.map { $0 < today } ?? false
            return wasDoneEarlier ? day : max(day, today)
        }
        let nextDays = grid.days.dropFirst() + [grid.interval.end]
        itemsByDay = Dictionary(uniqueKeysWithValues: zip(grid.days, nextDays).map { day, nextDay in
            let items = events.filter { $0.start < nextDay && ($0.end > day || $0.start == day) }.map(AgendaItem.event)
                + (remindersByDay[day] ?? []).map(AgendaItem.reminder)
            return (day, items.sorted { $0.order(on: day) < $1.order(on: day) })
        })
    }

    subscript(day: Date) -> [AgendaItem] { itemsByDay[day] ?? [] }

    func colors(on day: Date) -> [CalendarColor] {
        self[day].reduce(into: []) { colors, item in
            guard let color = item.markColor, !colors.contains(color), colors.count < 3 else { return }
            colors.append(color)
        }
    }
}

private extension AgendaItem {
    var markColor: CalendarColor? {
        switch self {
        case .event(let event): event.calendar.color
        case .reminder(let reminder): reminder.isCompleted ? nil : reminder.list.color
        }
    }

    func order(on day: Date) -> (Int, Date, String) {
        switch self {
        case .event(let event): event.isAllDay ? (0, day, event.title) : (2, max(event.start, day), event.title)
        case .reminder(let reminder): reminder.hasTime ? (2, max(reminder.due, day), reminder.title) : (1, day, reminder.title)
        }
    }
}

struct FeaturedEvent: Equatable {
    static let lead: TimeInterval = 10 * 60
    private static let longest: TimeInterval = 24 * 3600

    var event: CalendarEvent
    var isRunning: Bool

    var since: Date { isRunning ? event.start : event.start - Self.lead }

    init?(among events: [CalendarEvent], at now: Date) {
        let current = events.filter { Self.isEligible($0) && $0.start - Self.lead <= now && now < $0.end }
            .map { FeaturedEvent(event: $0, isRunning: $0.start <= now) }
        guard let latest = current.max(by: { ($0.since, $1.event.end) < ($1.since, $0.event.end) }) else { return nil }
        self = latest
    }

    private init(event: CalendarEvent, isRunning: Bool) {
        self.event = event
        self.isRunning = isRunning
    }

    static func nextChange(among events: [CalendarEvent], after now: Date) -> Date? {
        events.filter(isEligible).flatMap { [$0.start - lead, $0.start, $0.end] }.filter { $0 > now }.min()
    }

    private static func isEligible(_ event: CalendarEvent) -> Bool {
        !event.isAllDay && event.end.timeIntervalSince(event.start) < longest
    }
}
