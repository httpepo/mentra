#if DEBUG
import AppKit
import Carbon.HIToolbox

@MainActor
struct CalendarDebug {
    let service: CalendarService
    let island: IslandWindowController

    private static let usage = "calendar needs sample \(SampleCalendar.Scene.allCases.map(\.rawValue).joined(separator: "|")) [MINUTES], day YYYY-MM-DD, "
        + "turn N, open N, close, check N, new, draft TEXT, type TEXT or press return|escape"

    func run(_ argument: String) {
        let fields = argument.split(separator: " ", maxSplits: 1).map(String.init)
        let value = fields.count > 1 ? fields[1] : ""
        switch fields.first {
        case "sample":
            let words = value.split(separator: " ")
            guard let scene = words.first.flatMap({ SampleCalendar.Scene(rawValue: String($0)) }) else { return NSLog("Mentra debug: \(Self.usage)") }
            for permission in [Permission.calendars, .reminders] {
                Permissions.shared.pretend(scene == .asking ? .notAsked : scene == .denied ? .denied : .allowed, page: permission.page)
            }
            service.debugUse(SampleCalendar(scene, startsIn: words.count > 1 ? Double(words[1]) ?? 8 : 8))
        case "day":
            guard let day = try? Date(value, strategy: .iso8601.year().month().day().dateSeparator(.dash)) else { return NSLog("Mentra debug: \(Self.usage)") }
            let parts = Calendar(identifier: .gregorian).dateComponents(in: .gmt, from: day)
            guard let local = Calendar.current.date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day)) else { return }
            island.model.calendarPage.select(local)
        case "turn": island.model.calendarPage.turnMonth(by: Int(value) ?? 1)
        case "open":
            if case .event(let event)? = item(value) { island.model.calendarPage.side = .event(event.id) }
        case "close": island.model.calendarPage.side = .month
        case "check":
            if case .reminder(let reminder)? = item(value) { service.setCompleted(!reminder.isCompleted, reminder: reminder.id) }
        case "new": island.model.calendarPage.startNewEvent()
        case "draft": island.model.calendarPage.draft = value
        case "type": value.forEach { press(String($0), code: 0) }
        case "press": press(value == "return" ? "\r" : "\u{1B}", code: value == "return" ? kVK_Return : kVK_Escape)
        default: NSLog("Mentra debug: \(Self.usage)")
        }
    }

    var state: String {
        let page = island.model.calendarPage
        let side = switch page.side {
        case .month: "month"
        case .event: "event"
        case .newEvent: "newEvent"
        }
        let draft = EventDraft(typed: page.draft, on: page.day, now: .now, calendar: .autoupdatingCurrent)
        let time = Date.ISO8601FormatStyle(timeZone: .current).year().month().day().time(includingFractionalSeconds: false)
        let typed = page.draft.isEmpty ? "none"
            : "\"\(draft.title)|\(draft.start.formatted(time))|\(draft.end.formatted(time))|\(draft.isAllDay ? "allDay" : "timed")\""
        let featured = service.featured.map { "\($0.isRunning ? "running" : "soon"):\"\($0.event.title)\"" } ?? "none"
        return "calendar=\(Permission.calendars.status) reminders=\(Permission.reminders.status) "
            + "day=\(page.day.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())) items=\(items.count) "
            + "side=\(side) draft=\(typed) featured=\(featured) takesText=\(island.model.isTakingText) fieldFocus=\(island.isTextFieldFocused)"
    }

    private var items: [AgendaItem] {
        let page = island.model.calendarPage
        return service.agenda(for: MonthGrid(containing: page.day, calendar: .autoupdatingCurrent))?[page.day] ?? []
    }

    private func item(_ position: String) -> AgendaItem? {
        guard let position = Int(position), items.indices.contains(position - 1) else { return nil }
        return items[position - 1]
    }

    private func press(_ characters: String, code: Int) {
        guard island.isTextFieldFocused else {
            return NSLog("Mentra debug: type and press need the form for a new event, with keyboard focus")
        }
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                             windowNumber: island.window.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters,
                             isARepeat: false, keyCode: UInt16(code)).map { NSApp.postEvent($0, atStart: false) }
        }
    }
}
#endif
