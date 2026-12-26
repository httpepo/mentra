#if DEBUG
import Foundation

actor SampleCalendar: CalendarBackend {
    enum Scene: String, CaseIterable {
        case running, soon, crowded, empty, asking, denied, failing
    }

    private var access: CalendarAccess
    private let refusesNewEvents: Bool
    private var events: [CalendarEvent]
    private var reminders: [CalendarReminder]

    private static let work = CalendarInfo(id: "sample-work", title: "Work", account: "Google", color: .init(red: 0.72, green: 0.48, blue: 1),
                                           kind: .events, isWritable: true, isDefault: false)
    private static let personal = CalendarInfo(id: "sample-personal", title: "Personal", account: "iCloud",
                                               color: .init(red: 1, green: 0.72, blue: 0.25), kind: .events, isWritable: true, isDefault: true)
    private static let launches = CalendarInfo(id: "sample-launches", title: "Launches", account: "Google",
                                               color: .init(red: 0.1, green: 0.2, blue: 0.55), kind: .events, isWritable: true, isDefault: false)
    private static let holidays = CalendarInfo(id: "sample-holidays", title: "Holidays", account: "Subscribed",
                                               color: .init(red: 0.38, green: 0.84, blue: 0.46), kind: .events, isWritable: false, isDefault: false)
    private static let errands = CalendarInfo(id: "sample-errands", title: "Errands", account: "iCloud", color: .init(red: 1, green: 0.42, blue: 0.42),
                                              kind: .reminders, isWritable: true, isDefault: true)

    init(_ scene: Scene, startsIn lead: Double = 8, now: Date = .now) {
        access = scene == .asking ? .notAsked : scene == .denied ? .denied : .allowed
        refusesNewEvents = scene == .failing
        guard scene != .empty else {
            events = []
            reminders = []
            return
        }
        let calendar = Calendar.autoupdatingCurrent
        let minute = calendar.dateInterval(of: .minute, for: now)?.start ?? now
        let today = calendar.startOfDay(for: now)
        func event(_ title: String, _ calendar: CalendarInfo, from start: Double, minutes: Double, location: String? = nil,
                   notes: String? = nil) -> CalendarEvent {
            let start = minute.addingTimeInterval(start * 60)
            return CalendarEvent(id: .init(item: title, start: start), title: title, end: start.addingTimeInterval(minutes * 60), isAllDay: false,
                                 calendar: calendar, location: location, notes: EventNotes.readable(notes, without: MeetingLink.first(in: [notes])),
                                 meeting: MeetingLink.first(in: [location, notes]))
        }
        events = [
            CalendarEvent(id: .init(item: "Quarter close", start: today), title: "Quarter close",
                          end: today.addingTimeInterval(86399), isAllDay: true, calendar: Self.holidays),
            event("Stand-up", Self.work, from: -120, minutes: 15),
            event("Design sync", Self.work, from: scene == .soon ? lead : -18, minutes: 45,
                  notes: "Review the new onboarding flow and pick the final palette for the calendar.\nhttps://meet.google.com/abc-defg-hij"),
            event("Launch review", Self.launches, from: 240, minutes: 60, location: "https://us02web.zoom.us/j/8123456789"),
        ]
        reminders = [CalendarReminder(id: "Send the press kit", title: "Send the press kit", due: minute.addingTimeInterval(180 * 60),
                                      hasTime: true, completed: nil, list: Self.errands)]
        if scene == .crowded {
            events += (1...9).map { event("Interview \($0) with a candidate whose name is long", Self.personal, from: Double($0) * 12 + 30, minutes: 10) }
        }
        let owners = [Self.work, Self.launches, Self.personal]
        for offset in Array(-24...(-1)) + Array(1...24) where offset % 4 != 0 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            for index in 0..<(1 + abs(offset) % 3) {
                let start = day.addingTimeInterval(Double(9 + index * 2) * 3600)
                events.append(CalendarEvent(id: .init(item: "Meeting \(offset).\(index)", start: start), title: "Meeting \(index + 1)",
                                            end: start.addingTimeInterval(3600), isAllDay: false, calendar: owners[(abs(offset) + index) % 3]))
            }
        }
    }

    func access(to kind: CalendarInfo.Kind) -> CalendarAccess { access }

    func requestAccess(to kind: CalendarInfo.Kind) { access = .allowed }

    func calendars() -> [CalendarInfo] { [Self.work, Self.launches, Self.personal, Self.holidays, Self.errands] }

    func events(in interval: DateInterval, hiding hidden: Set<CalendarInfo.ID>) -> [CalendarEvent] {
        events.filter { !hidden.contains($0.calendar.id) && $0.start < interval.end && $0.end > interval.start }
    }

    func reminders(in interval: DateInterval, hiding hidden: Set<CalendarInfo.ID>) -> [CalendarReminder] {
        reminders.filter { !hidden.contains($0.list.id) && $0.due < interval.end }
    }

    func add(_ draft: EventDraft, to calendar: CalendarInfo.ID?) throws -> CalendarEvent {
        guard !refusesNewEvents else { throw CalendarError.noCalendar }
        let owner = calendars().first { $0.id == calendar } ?? Self.personal
        let event = CalendarEvent(id: .init(item: UUID().uuidString, start: draft.start), title: draft.title, end: draft.end,
                                  isAllDay: draft.isAllDay, calendar: owner)
        events.append(event)
        return event
    }

    func setCompleted(_ isCompleted: Bool, reminder: CalendarReminder.ID) throws {
        guard let index = reminders.firstIndex(where: { $0.id == reminder }) else { throw CalendarError.missingReminder }
        reminders[index].completed = isCompleted ? .now : nil
    }
}
#endif
