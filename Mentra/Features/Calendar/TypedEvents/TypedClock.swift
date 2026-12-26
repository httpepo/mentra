import Foundation

struct PartOfDay {
    var usualMinute: Int

    static let dawn = PartOfDay(usualMinute: 5 * 60)
    static let morning = PartOfDay(usualMinute: 9 * 60)
    static let lateMorning = PartOfDay(usualMinute: 11 * 60)
    static let earlyAfternoon = PartOfDay(usualMinute: 14 * 60)
    static let afternoon = PartOfDay(usualMinute: 15 * 60)
    static let lateAfternoon = PartOfDay(usualMinute: 17 * 60)
    static let evening = PartOfDay(usualMinute: 19 * 60)

    func includes(_ minute: Int) -> Bool { abs(minute - usualMinute) <= 3 * 60 }
}

struct TypedTime {
    enum Style { case bare, colon, letterH, named }

    var minute: Int
    var style: Style
    var namesHalf = false
    var usesTwelveHours = false

    var isBare: Bool { style == .bare && !namesHalf }
    var isFixed: Bool { namesHalf || style == .named || minute < 60 || minute >= 13 * 60 }

    func half(isMorning: Bool) -> TypedTime {
        TypedTime(minute: minute < 13 * 60 ? minute % 720 + (isMorning ? 0 : 720) : minute, style: style, namesHalf: true)
    }

    func inPart(_ part: PartOfDay) -> TypedTime {
        let isAfterMidnight = part.usualMinute >= 18 * 60 && (minute < 5 * 60 || 720..<780 ~= minute)
        var time = half(isMorning: isAfterMidnight || part.usualMinute < 720)
        if isAfterMidnight { time.minute += 1440 }
        return time
    }

    func resolved(near usual: Int?, after earliest: Int? = nil) -> Int {
        guard !isFixed, minute < 720 else { return minute }
        let late = minute + 720
        if let usual { return abs(late - usual) < abs(minute - usual) ? late : minute }
        if style != .letterH, let earliest, minute < earliest, earliest <= late, late <= 21 * 60 { return late }
        let firstMorningHour = usesTwelveHours ? 7 : style == .colon ? 6 : 0
        return minute < firstMorningHour * 60 ? late : minute
    }
}

struct TypedClock {
    var start: TypedTime
    var end: TypedTime?

    func minutes(near usual: Int?, after earliest: Int? = nil) -> (start: Int, end: Int?) {
        guard let end else { return (start.resolved(near: usual, after: earliest), nil) }
        let from = startMinute(before: end, near: usual)
        var to = end.minute
        while to <= from { to += end.isFixed ? 1440 : 720 }
        return (from, to)
    }

    private func startMinute(before end: TypedTime, near usual: Int?) -> Int {
        let early = start.minute, late = early + 720
        if start.isFixed || early >= 720 { return early }
        if end.namesHalf || end.style == .named {
            let latest = end.minute > early ? end.minute : end.minute + 1440
            return late < latest ? late : early
        }
        if end.isFixed { return early }
        if usual != nil { return start.resolved(near: usual) }
        return start.style == .letterH || end.style == .letterH || early >= 7 * 60 ? early : late
    }
}

extension TypedSentence {
    private struct Moment {
        var clock: TypedClock
        var range: Range<Int>
        var certainty: Int
    }

    mutating func takeClock() -> TypedClock? {
        if let (clock, range) = first({ span(at: $0) }) {
            take(range, after: TypedVocabulary.clockLinks)
            return clock
        }
        var moments: [Moment] = []
        for index in words.indices where moments.last?.range.contains(index) != true {
            if let found = moment(at: index) { moments.append(found) }
        }
        guard let best = moments.max(by: { ($0.certainty, $1.range.lowerBound) < ($1.certainty, $0.range.lowerBound) }) else {
            return nil
        }
        take(best.range, after: TypedVocabulary.clockLinks)
        return best.clock
    }

    private func moment(at index: Int) -> Moment? {
        guard isFree(index), let (time, end) = time(at: index) else { return nil }
        let isAnotherEvents = has(["das", "for"], at: index - 1)
        let isCertain = time.namesHalf || time.style == .named || isAfterCertainLink(index)
        let opensTheSentence = index == 1 || followsTaken(index - 1)
        let isLinked = isCertain || has(TypedVocabulary.hourLinks, at: index - 1) && (opensTheSentence || !isNoun(end))
        switch time.style {
        case .bare where isMeasure(end) || !isLinked && (isNoun(end) || !followsTaken(index)): return nil
        case .letterH where has(TypedVocabulary.beforeALength, at: index - 1) || !isLinked && couldBeALength(time, at: index, end: end): return nil
        default: break
        }
        let isLoose = time.style == .letterH && time.minute % 60 == 0 && !followsTaken(index)
        let certainty = (isLinked ? 3 : isLoose ? 1 : 2) + (followsTaken(index) || isTaken(end) ? 1 : 0)
        return Moment(clock: TypedClock(start: time), range: index..<end, certainty: isAnotherEvents ? 1 : certainty)
    }

    private func couldBeALength(_ time: TypedTime, at index: Int, end: Int) -> Bool {
        if time.minute == 1440 { return true }
        if part != nil, followsTaken(index) || has(["0"], at: index) { return false }
        guard has(TypedVocabulary.wordsForHours, at: end - 1) else { return time.minute < 4 * 60 && key(index)?.hasPrefix("0") == false }
        return time.minute < (followsTaken(index) ? 5 : 13) * 60
    }

    private func span(at index: Int) -> (clock: TypedClock, range: Range<Int>)? {
        guard isFree(index), let (start, separator) = time(at: index) else { return nil }
        let opener = key(has(["as", "a", "às"], at: index - 1) ? index - 2 : index - 1) ?? ""
        let joins = ["between", "entre"].contains(opener) && has(["and", "e", "y"], at: separator)
        guard joins || has(TypedVocabulary.until, at: separator), !hasJoined(["a"], at: separator) else { return nil }
        guard key(separator) != "a" || key(separator + 1) != "las" || opener == "las" else { return nil }
        var second = separator + 1
        while has(["às", "as", "à", "a", "o", "ao", "las"], at: second) { second += 1 }
        guard let (end, last) = time(at: second) else { return nil }

        let clock = TypedClock(start: start, end: end)
        let isBesideADay = followsTaken(index) && !has(["a"], at: separator)
        if start.isBare, end.isBare, isNoun(last) && !isBesideADay || isMeasure(last) { return nil }
        let isOpened = ["between", "das", "entre", "from", "las"].contains(opener) || opener == "de" && isTaken(index - 2)
        return isOpened || isPlausible(clock, range: index..<last, separator: separator) ? (clock, index..<last) : nil
    }

    private func isPlausible(_ clock: TypedClock, range: Range<Int>, separator: Int) -> Bool {
        guard let end = clock.end, case let (from, to?) = clock.minutes(near: usualMinute) else { return false }
        let length = to - from, isLabel = has(TypedVocabulary.beforeALabel, at: range.lowerBound - 1)
        if clock.start.isBare, end.isBare {
            let isExpected = has(["às"], at: separator) || followsTaken(range.lowerBound) || isTaken(range.upperBound) || usualMinute != nil
            return isExpected && !isLabel && !isPlural(range.lowerBound - 1) && length <= 9 * 60
        }
        let isLooseDash = has(["-", "–", "—"], at: separator) && !words[separator].isJoined && end.style == .letterH
        guard isLooseDash || has(["às", "as"], at: separator) else { return true }
        if clock.start.isBare { return !isLabel && from >= 5 * 60 && length <= 14 * 60 }
        return from >= 6 * 60 || length <= 4 * 60
    }

    private func isPlural(_ index: Int) -> Bool {
        isNoun(index) && key(index).map { $0.count > 3 && $0.hasSuffix("s") && !$0.hasSuffix("ss") } ?? false
    }

    func isAfterCertainLink(_ index: Int) -> Bool {
        has(["às", "à", "@", "las", "~"], at: index - 1) || has(["la"], at: index - 1) && has(["a"], at: index - 2)
    }

    func time(at index: Int) -> (time: TypedTime, end: Int)? {
        guard let (time, end) = hour(at: index) else { return nil }
        guard let (part, next) = partOfDay(at: end) ?? partOfTheHour(at: end) else { return (time, end) }
        return (time.inPart(part), next)
    }

    private func partOfTheHour(at index: Int) -> (part: PartOfDay, end: Int)? {
        for (part, phrases) in TypedVocabulary.partsAfterAnHour { if let end = end(of: phrases, at: index) { return (part, end) } }
        return nil
    }

    private func hour(at index: Int) -> (time: TypedTime, end: Int)? {
        if let end = end(of: TypedVocabulary.midnight, at: index) { return (TypedTime(minute: 1440, style: .named), end) }
        for (minutes, phrases) in TypedVocabulary.minutesBeforeAnHour {
            guard let end = end(of: phrases, at: index), let hour = number(end) ?? key(end).flatMap({ TypedVocabulary.hourWords[$0] }),
                  1...12 ~= hour else { continue }
            return (TypedTime(minute: hour * 60 + minutes, style: .colon, usesTwelveHours: isEnglish), end + 1)
        }
        guard var (time, next) = end(of: TypedVocabulary.noon, at: index).map({ (TypedTime(minute: 720, style: .named), $0) })
            ?? digits(at: index).map({ ($0, index + 1) }) else { return nil }
        if time.style != .named {
            let namesHalf = has(["am", "pm"], at: next) || time.minute < 780 && hasJoined(["p"], at: next)
            if namesHalf { return (time.half(isMorning: key(next) == "am"), next + 1) }
            if has(TypedVocabulary.hours, at: next) { (time.style, time.usesTwelveHours, next) = (.letterH, false, next + 1) }
            if hasJoined(["min", "m"], at: next), time.style == .letterH { next += 1 }
            if has(["o'clock", "oclock"], at: next), time.style == .bare { (time.style, next) = (.colon, next + 1) }
        }
        for (minutes, phrases) in TypedVocabulary.minutesAfterAnHour where time.minute % 60 == 0 {
            if let end = end(of: phrases, at: next) { return (time.moved(by: minutes), end) }
        }
        return (time, next)
    }

    private func digits(at index: Int) -> TypedTime? {
        guard let key = key(index) else { return nil }
        if let hour = TypedVocabulary.hourWords[key], isAfterCertainLink(index) || has(["as", "at", "das"], at: index - 1) {
            return TypedTime(minute: hour * 60, style: .bare, usesTwelveHours: true)
        }
        if let number = Int(key), key.count > 2, key.count < 5, number % 100 < 60, 100..<1300 ~= number, hasJoined(["am", "pm"], at: index + 1) {
            return TypedTime(minute: number / 100 * 60 + number % 100, style: .colon)
        }
        let startsWithZero = key.hasPrefix("0")
        if let hour = Int(key), hour <= 24, key.count <= 2 {
            return TypedTime(minute: hour * 60, style: startsWithZero ? .letterH : .bare, usesTwelveHours: !startsWithZero)
        }
        guard let match = key.wholeMatch(of: #/(\d{1,2})([:h.])(\d\d)/#),
              let hour = Int(match.1), let minute = Int(match.3), hour < 24, minute < 60 else { return nil }
        let endsASpan = hasJoined(["-", "–"], at: index - 1) && number(index - 2) != nil
        let isBesideTheDay = followsTaken(index) || isTaken(index + 1)
        guard match.2 != "." || has(["am", "pm"], at: index + 1) || has(["at", "às"], at: index - 1) || endsASpan || isBesideTheDay else { return nil }
        let style = match.2 == "h" || startsWithZero ? TypedTime.Style.letterH : .colon
        let usesTwelveHours = style == .colon && hour < 7 && (has(["at"], at: index - 1) || hour == 6 && isEnglish)
        return TypedTime(minute: hour * 60 + minute, style: style, usesTwelveHours: usesTwelveHours)
    }

    private func isMeasure(_ index: Int) -> Bool {
        guard words.indices.contains(index), words[index].isJoined else { return false }
        return !has([",", ".", ";", ":", "!", "?", ")", "]"], at: index) || has([":"], at: index) && number(index + 1) != nil
    }
}

private extension TypedTime {
    func moved(by minutes: Int) -> TypedTime {
        var time = self
        time.minute += minutes
        return time
    }
}
