import Foundation

protocol CalendarBackend: Sendable {
    func accessChanged() async
    func calendars(_ kinds: [CalendarInfo.Kind]) async -> [CalendarInfo]
    func events(in interval: DateInterval, hiding hidden: Set<CalendarInfo.ID>) async -> [CalendarEvent]
    func reminders(in interval: DateInterval, hiding hidden: Set<CalendarInfo.ID>) async -> [CalendarReminder]
    func add(_ draft: EventDraft, to calendar: CalendarInfo.ID?) async throws -> CalendarEvent
    func setCompleted(_ isCompleted: Bool, reminder: CalendarReminder.ID) async throws
}
