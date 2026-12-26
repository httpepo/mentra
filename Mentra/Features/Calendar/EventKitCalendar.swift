import AppKit
import EventKit

actor EventKitCalendar: CalendarBackend {
    static let didChange = Notification.Name.EKEventStoreChanged

    private let queue = DispatchSerialQueue(label: "app.mentra.calendar", qos: .userInitiated)
    private lazy var store = EKEventStore()

    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    func access(to kind: CalendarInfo.Kind) -> CalendarAccess {
        switch EKEventStore.authorizationStatus(for: kind.entity) {
        case .fullAccess: .allowed
        case .notDetermined, .writeOnly: .notAsked
        case .denied, .restricted: .denied
        @unknown default: .denied
        }
    }

    func requestAccess(to kind: CalendarInfo.Kind) async {
        switch kind {
        case .events: _ = try? await store.requestFullAccessToEvents()
        case .reminders: _ = try? await store.requestFullAccessToReminders()
        }
        store.reset()
    }

    func calendars() -> [CalendarInfo] {
        [CalendarInfo.Kind.events, .reminders].filter { access(to: $0) == .allowed }.flatMap { kind in
            let defaultID = switch kind {
            case .events: store.defaultCalendarForNewEvents?.calendarIdentifier
            case .reminders: store.defaultCalendarForNewReminders()?.calendarIdentifier
            }
            return store.calendars(for: kind.entity)
                .map { CalendarInfo($0, kind: kind, isDefault: $0.calendarIdentifier == defaultID) }
                .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
        }
    }

    func events(in interval: DateInterval, hiding hidden: Set<CalendarInfo.ID>) -> [CalendarEvent] {
        guard !Task.isCancelled else { return [] }
        let calendars = visibleCalendars(.events, hiding: hidden)
        guard !calendars.isEmpty else { return [] }
        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: calendars)
        return store.events(matching: predicate).filter { !$0.isOff }.compactMap(CalendarEvent.init)
    }

    func reminders(in interval: DateInterval, hiding hidden: Set<CalendarInfo.ID>) async -> [CalendarReminder] {
        guard !Task.isCancelled else { return [] }
        let lists = visibleCalendars(.reminders, hiding: hidden)
        guard !lists.isEmpty else { return [] }
        let open = await reminders(matching: store.predicateForIncompleteReminders(
            withDueDateStarting: nil, ending: interval.end, calendars: lists))
        let day: TimeInterval = 24 * 3600
        let done = await reminders(matching: store.predicateForCompletedReminders(
            withCompletionDateStarting: min(interval.start, .now - 31 * day), ending: .now + day, calendars: lists))
        return open + done
    }

    func add(_ draft: EventDraft, to calendar: CalendarInfo.ID?) throws -> CalendarEvent {
        guard let calendar = calendar.flatMap(store.calendar(withIdentifier:)) ?? store.defaultCalendarForNewEvents else {
            throw CalendarError.noCalendar
        }
        let event = EKEvent(eventStore: store)
        event.isAllDay = draft.isAllDay
        event.title = draft.title
        event.startDate = draft.start
        event.endDate = draft.end
        event.calendar = calendar
        try store.save(event, span: .thisEvent, commit: true)
        guard let saved = CalendarEvent(event) else { throw CalendarError.noCalendar }
        return saved
    }

    func setCompleted(_ isCompleted: Bool, reminder: CalendarReminder.ID) throws {
        guard let reminder = store.calendarItem(withIdentifier: reminder) as? EKReminder else { throw CalendarError.missingReminder }
        reminder.isCompleted = isCompleted
        try store.save(reminder, commit: true)
    }

    private func visibleCalendars(_ kind: CalendarInfo.Kind, hiding hidden: Set<CalendarInfo.ID>) -> [EKCalendar] {
        store.calendars(for: kind.entity).filter { !hidden.contains($0.calendarIdentifier) }
    }

    private func reminders(matching predicate: NSPredicate) async -> [CalendarReminder] {
        await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { found in
                continuation.resume(returning: (found ?? []).compactMap(CalendarReminder.init))
            }
        }
    }
}

enum CalendarError: LocalizedError {
    case noCalendar, missingReminder

    var errorDescription: String? {
        switch self {
        case .noCalendar: "No calendar on this Mac accepts new events."
        case .missingReminder: "This reminder is no longer in Reminders."
        }
    }
}

private extension CalendarInfo.Kind {
    var entity: EKEntityType {
        switch self {
        case .events: .event
        case .reminders: .reminder
        }
    }
}

private extension CalendarInfo {
    init(_ calendar: EKCalendar, kind: Kind, isDefault: Bool = false) {
        self.init(id: calendar.calendarIdentifier, title: calendar.title, account: calendar.source?.title ?? "",
                  color: CalendarColor(calendar.color), kind: kind, isWritable: calendar.allowsContentModifications,
                  isDefault: isDefault)
    }
}

private extension CalendarColor {
    init(_ color: NSColor?) {
        let color = color?.usingColorSpace(.sRGB) ?? NSColor(srgbRed: 0.5, green: 0.5, blue: 0.5, alpha: 1)
        self.init(red: color.redComponent, green: color.greenComponent, blue: color.blueComponent)
    }
}

private extension EKEvent {
    var isOff: Bool {
        status == .canceled || attendees?.first(where: \.isCurrentUser)?.participantStatus == .declined
    }

    var appURL: URL? {
        let id = calendarItemIdentifier.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? calendarItemIdentifier
        var path = id
        if hasRecurrenceRules || isDetached, let start = startDate {
            let stamp = DateFormatter()
            stamp.locale = Locale(identifier: "en_US_POSIX")
            stamp.timeZone = isAllDay ? .current : .gmt
            stamp.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
            path = "\(stamp.string(from: start))/\(id)"
        }
        return URL(string: "ical://ekevent/\(path)?method=show&options=more")
    }
}

private extension CalendarEvent {
    init?(_ event: EKEvent) {
        guard let calendar = event.calendar, let start = event.startDate, let end = event.endDate else { return nil }
        let meeting = MeetingLink.first(in: [event.url?.absoluteString, event.location, event.notes])
        self.init(id: ID(item: event.calendarItemIdentifier, start: start), title: event.title.nonEmpty ?? EventDraft.untitled, end: end,
                  isAllDay: event.isAllDay, calendar: CalendarInfo(calendar, kind: .events),
                  location: event.location.nonEmpty, notes: EventNotes.readable(event.notes, without: meeting),
                  meeting: meeting, appURL: event.appURL)
    }
}

private extension CalendarReminder {
    init?(_ reminder: EKReminder) {
        guard let list = reminder.calendar, let components = reminder.dueDateComponents,
              let due = Calendar(identifier: .gregorian).date(from: components) else { return nil }
        self.init(id: reminder.calendarItemIdentifier, title: reminder.title.nonEmpty ?? "New Reminder", due: due, hasTime: components.hour != nil,
                  completed: reminder.isCompleted ? reminder.completionDate ?? due : nil, list: CalendarInfo(list, kind: .reminders))
    }
}

private extension String? {
    var nonEmpty: String? {
        let text = self?.trimmingCharacters(in: .whitespacesAndNewlines)
        return text?.isEmpty == false ? text : nil
    }
}
