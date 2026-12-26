import Foundation
import NaturalLanguage

extension TypedSentence {
    typealias FoundDay = (day: Date, end: Int)
    private typealias FoundDate = (date: DateComponents, end: Int)

    var today: Date { calendar.startOfDay(for: now) }

    func date(at index: Int, after day: Date? = nil, inNextMonth: Bool = false) -> FoundDay? {
        guard let (date, end) = dateWithMonth(at: index) ?? numberedDay(at: index) else { return nil }
        if date.year != nil {
            guard let day = calendar.date(from: date), calendar.component(.day, from: day) == date.day else { return nil }
            return (day, end)
        }
        let endOfMonth = inNextMonth && date.month == nil ? ownCalendar.dateInterval(of: .month, for: now)?.end : nil
        return next(date, after: day ?? (endOfMonth ?? today).addingTimeInterval(-1)).map { ($0, end) }
    }

    func namesAMonth(at index: Int) -> Bool { dateWithMonth(at: index) != nil }

    func isShortDate(at index: Int) -> Bool { numericDate(at: index).map { $0.date.year == nil } ?? false }

    private func dateWithMonth(at index: Int) -> FoundDate? {
        numericDate(at: index) ?? dayAndMonth(at: index) ?? monthAndDay(at: index)
    }

    private func numericDate(at index: Int) -> FoundDate? {
        if let found = dottedDate(at: index) { return found }
        guard let first = number(index), hasJoined(["/", "-"], at: index + 1), let mark = key(index + 1),
              let second = number(index + 2), words[index + 2].isJoined else { return nil }
        let third = hasJoined([mark], at: index + 3) ? number(index + 4) : nil, end = index + (third == nil ? 3 : 5)
        if let third, 1970...2199 ~= first { return components(year: first, month: second, day: third, end: end) }

        let isHalf = (first, second) == (1, 2), isAroundTheClock = (first, second) == (24, 7)
        let isFraction = first < second && second < 5 && third == nil && isNoun(end) && (index > 0 || isHalf)
        let isDayAndMonth = first > 12 && second <= 12 && !has(TypedVocabulary.afterAnHour, at: end)
        guard mark == "/" || third.map({ 1970...2199 ~= $0 }) ?? isDayAndMonth, !isFraction, !isAroundTheClock || !isEnglish else { return nil }

        let isDayFirst = second <= 12 && (first > 12 || comesDayFirst)
        let year = third.map { $0 < 100 ? 2000 + $0 : $0 }
        return components(year: year, month: isDayFirst ? second : first, day: isDayFirst ? first : second, end: end)
    }

    private func dottedDate(at index: Int) -> FoundDate? {
        guard let match = key(index)?.wholeMatch(of: #/(\d{1,2})\.(\d{1,2})(?:\.(\d{4}))?/#),
              let day = Int(match.1), let month = Int(match.2) else { return nil }
        if let year = match.3 { return components(year: Int(year), month: month, day: day, end: index + 1) }
        let couldBeATime = time(at: index) != nil || has(["at", "às"], at: index - 1) || has(["am", "pm"], at: index + 1)
        return match.2.count == 2 && !couldBeATime && !isNoun(index + 1) ? components(month: month, day: day, end: index + 1) : nil
    }

    private func dayAndMonth(at index: Int) -> FoundDate? {
        guard let day = number(index) ?? (has(["primeiro", "primero"], at: index) ? 1 : nil) else { return nil }
        let afterDay = index + (hasJoined(TypedVocabulary.ordinals, at: index + 1) ? 2 : 1)
        let isLinked = has(["de", "del", "of", "/", "-"], at: afterDay), name = isLinked ? afterDay + 1 : afterDay
        guard let month = key(name).flatMap({ TypedVocabulary.months[$0] }) else { return nil }
        if !isLinked {
            let isAWord = has(TypedVocabulary.monthsThatAreWords, at: name) || key(name) == "may"
            if isAWord, isNoun(name + 1) || has(["of"], at: name + 1) { return nil }
            if has(["at", "for", "of", "to"], at: index - 1), monthAndDay(at: name) != nil { return nil }
        }
        let (year, end) = year(at: name + (hasJoined(["."], at: name + 1) ? 2 : 1))
        return components(year: year, month: month, day: day, end: end)
    }

    private func monthAndDay(at index: Int) -> FoundDate? {
        guard let month = key(index).flatMap({ TypedVocabulary.months[$0] }) else { return nil }
        let day = index + (hasJoined(["."], at: index + 1) ? 2 : 1)
        guard let number = number(day), !has(TypedVocabulary.afterAnHour, at: day + 1), !hasJoined(["/"], at: day + 1) else { return nil }
        if has(TypedVocabulary.monthsThatAreWords, at: index), isNoun(day + 1) { return nil }
        let followsItsDay = self.number(index - 1).map { 1...31 ~= $0 && isFree(index - 1) } ?? false
        if followsItsDay, !has(["at", "for", "of", "to"], at: index - 2) { return nil }
        let (year, end) = year(at: day + (hasJoined(TypedVocabulary.ordinals, at: day + 1) ? 2 : 1))
        return components(year: year, month: month, day: number, end: end)
    }

    private func numberedDay(at index: Int) -> FoundDate? {
        if has(["dia", "dias"], at: index) {
            if has(["primeiro"], at: index + 1) { return components(day: 1, end: index + 2) }
            if let found = numericDate(at: index + 1) ?? dayAndMonth(at: index + 1) { return found }
            let end = index + (hasJoined(TypedVocabulary.ordinals, at: index + 2) ? 3 : 2)
            return number(index + 1).flatMap { components(day: $0, end: end) }
        }
        guard let day = number(index) else { return nil }
        if hasJoined(["st", "nd", "rd", "th"], at: index + 1) {
            let isADay = has(["the"], at: index - 1) && has(["by", "on"], at: index - 2) && !has(TypedVocabulary.countedNouns, at: index + 2)
            return isADay || !isNoun(index + 2) ? components(day: day, end: index + 2) : nil
        }
        guard has(["el", "del"], at: index - 1), !isNoun(index + 1), !has(TypedVocabulary.afterAnHour, at: index + 1),
              time(at: index)?.time.isBare != false else { return nil }
        return components(day: day, end: index + 1)
    }

    private func year(at index: Int) -> (Int?, end: Int) {
        let next = has(["de", "del", "of", ",", "/", "-"], at: index) ? index + 1 : index
        guard let year = number(next) else { return (nil, index) }
        if 1970...2199 ~= year { return (year, next + 1) }
        return key(index) == "/" && year < 100 ? (2000 + year, next + 1) : (nil, index)
    }

    private func components(year: Int? = nil, month: Int? = nil, day: Int, end: Int) -> FoundDate? {
        1...31 ~= day && 1...12 ~= month ?? 1 ? (DateComponents(year: year, month: month, day: day), end) : nil
    }

    private var comesDayFirst: Bool {
        let format = DateFormatter.dateFormat(fromTemplate: "dM", options: 0, locale: ownCalendar.locale ?? .autoupdatingCurrent)
        return format?.first { "dM".contains($0) } == "d" || !isEnglish
    }

    var isEnglish: Bool {
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [.english, .portuguese, .spanish]
        recognizer.processString(words.map(\.text).joined(separator: " "))
        return recognizer.dominantLanguage == .english
    }
}

extension TypedSentence {
    func relativeDay(at index: Int) -> FoundDay? {
        guard key(index) != "manana" || !has(["la", "esta"], at: index - 1) else { return nil }
        for (offset, phrases) in TypedVocabulary.relativeDays {
            if let end = end(of: phrases, at: index), let day = calendar.date(byAdding: .day, value: offset, to: today) { return (day, end) }
        }
        return nil
    }

    func weekend(after days: Int) -> TypedDays? {
        guard let sunday = next(DateComponents(weekday: 1), after: today.addingTimeInterval(-1)),
              let first = calendar.date(byAdding: .day, value: days - 1, to: sunday),
              let last = calendar.date(byAdding: .day, value: days, to: sunday) else { return nil }
        return TypedDays(first: max(first, today), last: last)
    }

    func weekday(at index: Int) -> (number: Int, end: Int)? {
        guard let name = key(index) else { return nil }
        let afterName: Int, found: Int?
        if let number = number(index), hasJoined(["ª", "a"], at: index + 1), !has(TypedVocabulary.beforeALabel, at: index - 1) {
            (afterName, found) = (index + 2, 2...6 ~= number ? number : nil)
        } else {
            let singular = has(TypedVocabulary.pluralWeekdays, at: index) ? String(name.dropLast()) : name
            (afterName, found) = (index + 1, TypedVocabulary.weekdays[singular] ?? TypedVocabulary.shortWeekdays[name])
        }
        let suffix = has(["-"], at: afterName) ? afterName + 1 : afterName
        return found.map { ($0, has(TypedVocabulary.weekdaySuffixes, at: suffix) ? suffix + 1 : afterName) }
    }

    func weekdayDate(at index: Int, after day: Date) -> FoundDay? {
        weekday(at: index).flatMap { found in next(DateComponents(weekday: found.number), after: day).map { ($0, found.end) } }
    }

    func dayOfTheMonth(at index: Int, on weekday: Int) -> FoundDay? {
        let index = end(of: [["the"], ["dia"], [",", "dia"]], at: index) ?? index
        let isOrdinal = hasJoined(["st", "nd", "rd", "th", "º"], at: index + 1), end = index + (isOrdinal ? 2 : 1)
        guard let number = number(index), 1...31 ~= number, isFree(index), !isNoun(index + 1) || isOrdinal,
              !has(TypedVocabulary.afterAnHour, at: index + 1), !hasJoined(["/", "-"], at: index + 1) else { return nil }

        let isNamed = isOrdinal || has(["dia"], at: index - 1) || number > 24
        let hasATime = words.indices.contains { $0 > index && linkedTime(at: $0) != nil }
        let opensASpan = has(TypedVocabulary.until, at: end) && time(at: end + 1).map { $0.time.minute > number * 60 } ?? false
        let isTheNextOne = next(DateComponents(weekday: weekday), after: today).map { calendar.component(.day, from: $0) } == number
        let isLikely = opensASpan ? isTheNextOne && has(["às", "as"], at: end) : hasATime || isTheNextOne && number > 12
        guard isNamed || isLikely else { return nil }
        return next(DateComponents(day: number, weekday: weekday), after: today.addingTimeInterval(-1)).map { ($0, end) }
    }

    func next(_ components: DateComponents, after day: Date) -> Date? { nearest(components, to: day, .forward) }

    func previous(_ components: DateComponents, before day: Date) -> Date? { nearest(components, to: day, .backward) }

    private func nearest(_ components: DateComponents, to day: Date, _ direction: Calendar.SearchDirection) -> Date? {
        let calendar = components.month == nil ? ownCalendar : calendar
        return calendar.nextDate(after: day, matching: components, matchingPolicy: .strict, direction: direction)
    }
}
