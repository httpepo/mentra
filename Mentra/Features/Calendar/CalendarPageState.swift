import Foundation

struct CalendarPageState: Equatable {
    enum Side: Equatable {
        case month
        case event(CalendarEvent.ID)
        case newEvent
    }

    private(set) var day: Date
    private(set) var grid: MonthGrid
    var side = Side.month
    var draft = "" { didSet { draftDay = draft.isEmpty ? nil : day } }
    private var draftDay: Date?

    init(now: Date = .now) {
        day = Calendar.autoupdatingCurrent.startOfDay(for: now)
        grid = MonthGrid(containing: now, calendar: .autoupdatingCurrent)
    }

    mutating func reopen() {
        show(.now)
        side = .month
    }

    mutating func select(_ date: Date) {
        show(date)
        if draftDay != nil { draftDay = day }
    }

    mutating func startNewEvent() {
        if let draftDay, draftDay >= Calendar.autoupdatingCurrent.startOfDay(for: .now) { show(draftDay) }
        side = .newEvent
    }

    private mutating func show(_ date: Date) {
        day = Calendar.autoupdatingCurrent.startOfDay(for: date)
        grid = MonthGrid(containing: date, calendar: .autoupdatingCurrent)
    }

    mutating func turnMonth(by step: Int) {
        guard let month = Calendar.autoupdatingCurrent.date(byAdding: .month, value: step, to: grid.month) else { return }
        grid = MonthGrid(containing: month, calendar: .autoupdatingCurrent)
    }
}
