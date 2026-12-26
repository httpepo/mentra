import Foundation

struct EventDraft: Equatable {
    var title: String
    var start: Date
    var end: Date
    var isAllDay: Bool

    static let untitled = "New Event"
}

extension EventDraft {
    init(typed text: String, on selectedDay: Date, now: Date, calendar: Calendar) {
        var sentence = TypedSentence(text, now: now, calendar: calendar)
        if let stay = sentence.takeStay() {
            (title, start, end, isAllDay) = (sentence.title, stay.start, stay.end, false)
            return
        }

        let delay = sentence.takeDelay()
        let fillsDay = sentence.takeAllDay()
        let days = sentence.takeDays()
        let clock = fillsDay ? nil : sentence.takeClock()
        sentence.takePartOfDay()

        let first = days?.first ?? delay?.day ?? calendar.startOfDay(for: selectedDay), last = days?.last ?? first
        var begin = delay?.moment, finish: Date?
        if let clock {
            let isToday = calendar.isDate(first, inSameDayAs: now)
            let (from, to) = clock.minutes(near: sentence.usualMinute, after: isToday ? calendar.minute(of: now) : nil)
            begin = calendar.date(on: first, atMinute: from)
            finish = to.map { calendar.date(on: first, atMinute: $0) }
        } else if begin == nil, !fillsDay, first == last, let minute = sentence.impliedMinute {
            begin = calendar.date(on: first, atMinute: minute)
        }

        start = begin ?? first
        end = begin.map { finish ?? $0.addingTimeInterval(sentence.takeLength() ?? 3600) } ?? last
        isAllDay = begin == nil
        title = sentence.title
    }
}

extension Calendar {
    func date(on day: Date, atMinute minute: Int) -> Date {
        let day = date(byAdding: .day, value: minute / 1440, to: startOfDay(for: day)) ?? day
        return date(bySettingHour: minute % 1440 / 60, minute: minute % 60, second: 0, of: day) ?? day
    }

    fileprivate func minute(of date: Date) -> Int { component(.hour, from: date) * 60 + component(.minute, from: date) }
}
