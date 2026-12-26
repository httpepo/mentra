import Foundation

enum CalendarAccess {
    case notAsked, allowed, denied
}

protocol CalendarBackend: Sendable {
    func access(to kind: CalendarInfo.Kind) async -> CalendarAccess
    func requestAccess(to kind: CalendarInfo.Kind) async
    func calendars() async -> [CalendarInfo]
    func events(in interval: DateInterval, hiding hidden: Set<CalendarInfo.ID>) async -> [CalendarEvent]
    func reminders(in interval: DateInterval, hiding hidden: Set<CalendarInfo.ID>) async -> [CalendarReminder]
    func add(_ draft: EventDraft, to calendar: CalendarInfo.ID?) async throws -> CalendarEvent
    func setCompleted(_ isCompleted: Bool, reminder: CalendarReminder.ID) async throws
}
