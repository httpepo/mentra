import Foundation

struct TypedDays {
    var first: Date
    var last: Date

    init(first: Date, last: Date? = nil) {
        self.first = first
        self.last = last ?? first
    }
}

extension TypedSentence {
    private struct Candidate {
        var days: TypedDays
        var range: Range<Int>
        var score: Int
        var staysInTitle = false
    }

    private enum Score {
        static let range = 9, date = 7, shortDate = 6
        static let weekday = 6, ordinalWeekday = 5, shortWeekday = 5, weekdayThatIsAWord = 4
        static let besideATime = 4, afterIn = 1, beforeANoun = -1, partOfAName = -3, wholeName = -20
    }

    mutating func takeDays() -> TypedDays? {
        if takePhrase(TypedVocabulary.nextWeekend, after: TypedVocabulary.dayLinks) { return weekend(after: 7) }
        let isNextWeek = takePhrase(TypedVocabulary.nextWeek, after: TypedVocabulary.dayLinks)
        let isNextMonth = takePhrase(TypedVocabulary.nextMonth, after: TypedVocabulary.dayLinks)
        if let best = bestCandidate(inNextWeek: isNextWeek, inNextMonth: isNextMonth) {
            if !best.staysInTitle { take(best) }
            return best.days
        }
        guard isNextWeek || isNextMonth else { return nil }
        return TypedDays(first: calendar.date(byAdding: isNextWeek ? .day : .month, value: isNextWeek ? 7 : 1, to: today) ?? today)
    }

    private func bestCandidate(inNextWeek: Bool, inNextMonth: Bool) -> Candidate? {
        var candidates: [Candidate] = []
        for index in words.indices where isFree(index) && !candidates.contains(where: { $0.range.contains(index) }) {
            if let found = dateCandidate(at: index, inNextMonth: inNextMonth), found.score > 0 { candidates.append(found) }
        }
        let weekdays = words.indices.filter { index in isFree(index) && !candidates.contains { $0.range.contains(index) } }
        candidates += weekdays.compactMap { weekdayCandidate(at: $0, inNextWeek: inNextWeek) }.filter { $0.score > 0 }
        return candidates.max { ($0.score, $1.range.lowerBound) < ($1.score, $0.range.lowerBound) }
    }

    private func dateCandidate(at index: Int, inNextMonth: Bool) -> Candidate? {
        if let (days, end) = range(at: index) { return candidate(days, at: index..<end, score: Score.range) }
        if let (day, end) = date(at: index, inNextMonth: inNextMonth) {
            return candidate(TypedDays(first: day), at: index..<end, score: isShortDate(at: index) ? Score.shortDate : Score.date)
        }
        if let (day, end) = relativeDay(at: index) { return candidate(TypedDays(first: day), at: index..<end, score: Score.date) }
        guard let end = end(of: TypedVocabulary.weekend, at: index), let days = weekend(after: 0) else { return nil }
        return candidate(days, at: index..<end, score: Score.date)
    }

    private func candidate(_ days: TypedDays, at range: Range<Int>, score: Int) -> Candidate {
        let isNumbered = number(range.lowerBound) != nil || has(["dia", "dias"], at: range.lowerBound)
        let whole = withNeighbors(range, of: days)
        return Candidate(days: days, range: whole, score: score + context(of: whole, isNumbered: isNumbered))
    }

    private func context(of range: Range<Int>, isNumbered: Bool) -> Int {
        let before = range.lowerBound - 1
        let isLabel = isNumbered && (has(TypedVocabulary.beforeALabel, at: before) || has(["na"], at: before))
        let isAddress = (1...2).contains { has(TypedVocabulary.streets, at: range.lowerBound - $0) }
        if isLabel || isAddress || has(["com", "con", "with", "c/", "w/"], at: before) { return Score.wholeName }

        var score = isBesideATime(range) ? Score.besideATime : isNoun(range.upperBound) ? Score.beforeANoun : 0
        if has(["em", "el", "in", "na", "nesta", "neste", "next", "no", "on", "this"], at: before) { score += Score.afterIn }
        if has(["da", "das", "de", "del", "do", "for", "of", "para", "pra", "pro"], at: before), isNoun(before - 1) { score += Score.partOfAName }
        return score
    }

    private func isBesideATime(_ range: Range<Int>) -> Bool {
        if partOfDay(at: range.upperBound) != nil { return true }
        var next = range.upperBound
        while has([",", "at", "@", "às", "as", "a", "las", "das", "from"], at: next) { next += 1 }
        if let (time, _) = time(at: next), !time.isBare || next > range.upperBound { return true }
        return (max(range.lowerBound - 4, 0)..<range.lowerBound).contains { index in
            time(at: index).map { $0.end == range.lowerBound && (!$0.time.isBare || isAfterCertainLink(index)) } ?? false
        }
    }

    private mutating func take(_ candidate: Candidate) {
        let range = candidate.range
        if words[range].contains(where: { $0.key == "tonight" }) { part = .evening }
        take(range, after: TypedVocabulary.dayLinks + (number(range.lowerBound) == nil ? [] : [["a"], ["dias"]]))
        guard part == nil else { return }
        if let (found, end) = partOfDay(at: range.upperBound) {
            take(range.upperBound..<end)
            part = found
        } else if let index = (0..<range.lowerBound).last(where: { !isTaken($0) }), words[index + 1].key == "de", !has(["da"], at: index - 1),
                  let (found, _) = TypedVocabulary.partsAfterADay.first(where: { $0.1.contains([words[index].key]) }) {
            take(index..<index + 1, after: [["na"], ["no"], ["à"]])
            part = found
        }
    }

    private func withNeighbors(_ found: Range<Int>, of days: TypedDays) -> Range<Int> {
        let isInBrackets = has(["("], at: found.lowerBound - 1) && has([")"], at: found.upperBound)
        var range = isInBrackets ? found.lowerBound - 1..<found.upperBound + 1 : found
        let isCertain = namesAMonth(at: found.lowerBound)

        var gap = range.lowerBound
        while has([",", "-", "the", "dia", "el"], at: gap - 1) { gap -= 1 }
        let start = (max(gap - 3, 0)..<gap).first { endOfName(of: days.first, at: $0, isCertain: isCertain) == gap }
        range = (start ?? range.lowerBound)..<range.upperBound

        let next = range.upperBound + (has([",", "("], at: range.upperBound) ? 1 : 0)
        guard let end = endOfName(of: days.first, at: next, isCertain: isCertain) else { return range }
        let closesBrackets = has(["("], at: next - 1) && has([")"], at: end)
        return range.lowerBound..<(closesBrackets ? end + 1 : end)
    }

    private func endOfName(of day: Date, at index: Int, isCertain: Bool) -> Int? {
        if let found = relativeDay(at: index), found.day == day { return found.end }
        guard let found = weekday(at: index), isCertain || found.number == calendar.component(.weekday, from: day) else { return nil }
        return found.end
    }
}

extension TypedSentence {
    private static let listMarks: Set = ["/", ",", "&", "and", "e", "y"]

    private func range(at index: Int) -> (days: TypedDays, end: Int)? {
        let numeral = has(["dia", "dias"], at: index) ? index + 1 : index
        if let number = number(numeral), 1...31 ~= number, let second = endOfUntil(at: numeral + 1, from: number), let last = date(at: second),
           let first = previous(DateComponents(day: number), before: last.day) {
            return (TypedDays(first: first, last: last.day), last.end)
        }

        let date = date(at: index), number = date.map { calendar.component(.day, from: $0.day) }
        guard let first = date ?? relativeDay(at: index) ?? weekdayDate(at: index, after: today),
              let second = endOfUntil(at: first.end, from: number) else { return nil }
        if date != nil, first.day > today,
           let earlier = previous(calendar.dateComponents([.month, .day], from: first.day), before: first.day),
           let last = lastDay(at: second, after: earlier, isDate: true), today..<first.day ~= last.day {
            return (TypedDays(first: earlier, last: last.day), last.end)
        }
        return lastDay(at: second, after: first.day, isDate: date != nil).map { (TypedDays(first: first.day, last: $0.day), $0.end) }
    }

    private func lastDay(at index: Int, after day: Date, isDate: Bool) -> FoundDay? {
        if let found = date(at: index, after: day) ?? relativeDay(at: index) { return found.day > day ? found : nil }
        if let found = weekdayDate(at: index, after: day) { return found }
        let end = index + (hasJoined(TypedVocabulary.ordinals, at: index + 1) ? 2 : 1)
        guard isDate, let number = number(index), 1...31 ~= number, !has(TypedVocabulary.afterAnHour, at: end), partOfDay(at: end) == nil,
              !isNoun(end) || words[index].isJoined || number > ownCalendar.component(.day, from: day) else { return nil }
        return next(DateComponents(day: number), after: day).map { ($0, end) }
    }

    private func endOfUntil(at index: Int, from day: Int? = nil) -> Int? {
        if let last = endOfConsecutiveDays(at: index - 1, from: day) { return last }
        let isBetween = has(["and", "e", "y"], at: index) && (1...5).contains { has(["between", "entre"], at: index - $0) }
        guard isBetween || has(TypedVocabulary.untilDay, at: index) else { return nil }
        return has(["el", "o", "the"], at: index + 1) ? index + 2 : index + 1
    }

    private func endOfConsecutiveDays(at index: Int, from day: Int?) -> Int? {
        guard var day, number(index) == day else { return nil }
        var last = index
        while has(Self.listMarks, at: last + 1), number(last + 2) == day + 1 { (day, last) = (day + 1, last + 2) }
        return last > index && key(last - 1) != "," ? last : nil
    }

    mutating func takeStay() -> DateInterval? {
        guard let (range, stay) = first({ index in isFree(index) ? stay(at: index).map { (index..<$0.end, $0.stay) } : nil }) else { return nil }
        take(range, after: TypedVocabulary.dayLinks)
        return stay
    }

    private func stay(at index: Int) -> (stay: DateInterval, end: Int)? {
        guard let first = date(at: index) ?? relativeDay(at: index) ?? weekdayDate(at: index, after: today),
              let start = linkedTime(at: first.end), let until = endOfUntil(at: start.end),
              let last = date(at: until) ?? relativeDay(at: until) ?? weekdayDate(at: until, after: first.day), last.day > first.day,
              let end = linkedTime(at: last.end) else { return nil }
        let begin = calendar.date(on: first.day, atMinute: start.time.resolved(near: nil))
        return (DateInterval(start: begin, end: calendar.date(on: last.day, atMinute: end.time.resolved(near: nil))), end.end)
    }

    func linkedTime(at index: Int) -> (time: TypedTime, end: Int)? {
        var index = index
        while has(["às", "as", "at", "@", "a", "las"], at: index) { index += 1 }
        return time(at: index).flatMap { $0.time.isBare && !isAfterCertainLink(index) ? nil : $0 }
    }
}

extension TypedSentence {
    private func weekdayCandidate(at index: Int, inNextWeek: Bool) -> Candidate? {
        guard let (number, end) = weekday(at: index), let score = scoreOfWeekday(at: index, end: end), !isListed(before: index) else { return nil }
        if let (day, end) = dayOfTheMonth(at: end, on: number) { return candidate(TypedDays(first: day), at: index..<end, score: Score.date) }
        guard let day = inNextWeek ? dayNextWeek(number) : next(DateComponents(weekday: number), after: today) else { return nil }
        let isRepeating = isOneOfMany(index, end: end)
        let range = index..<(isRepeating ? end : self.end(of: TypedVocabulary.comingUp, at: end) ?? end)
        return Candidate(days: TypedDays(first: day), range: range, score: score + context(of: range, isNumbered: false), staysInTitle: isRepeating)
    }

    private func dayNextWeek(_ weekday: Int) -> Date? {
        var week = Calendar(identifier: .iso8601)
        week.timeZone = calendar.timeZone
        guard let monday = week.dateInterval(of: .weekOfYear, for: now)?.start else { return nil }
        return calendar.date(byAdding: .day, value: 7 + (weekday + 5) % 7, to: monday)
    }

    private func scoreOfWeekday(at index: Int, end: Int) -> Int? {
        if has(TypedVocabulary.weekdaySuffixes, at: end - 1) || has(TypedVocabulary.beforeAWeekday, at: index - 1) { return Score.weekday }
        if TypedVocabulary.shortWeekdays[words[index].key] != nil { return scoreOfShortWeekday(at: index, end: end) }
        guard has(TypedVocabulary.ordinalWeekdays, at: index) || number(index) != nil, isNoun(end) else { return Score.weekday }
        let isAnOrdinal = number(index) != nil || has(TypedVocabulary.countedNouns, at: end)
            || has(["a", "da", "uma", "minha", "sua", "nossa", "pela", "à"], at: index - 1)
        return isAnOrdinal ? nil : Score.ordinalWeekday
    }

    private func scoreOfShortWeekday(at index: Int, end: Int) -> Int? {
        let word = words[index].text, isInitials = word.count > 2 && word.allSatisfy(\.isUppercase)
        if has(["às", "as", "@"], at: end) || time(at: end).map({ !$0.time.isBare }) ?? false { return Score.weekday }
        if isInitials && isNoun(end) || has(["the"], at: index - 1) { return nil }
        guard has(TypedVocabulary.shortWeekdaysThatAreWords, at: index), word != "Sat" else { return Score.shortWeekday }
        return !isNoun(end) || index == 0 && restNamesATime(index..<end) ? Score.weekdayThatIsAWord : nil
    }

    private func restNamesATime(_ range: Range<Int>) -> Bool {
        var rest = self
        rest.take(range)
        return rest.takeClock() != nil || rest.impliedMinute != nil
    }

    private func isListed(before index: Int) -> Bool { has(Self.listMarks, at: index - 1) && weekday(at: index - 2) != nil }

    private func isOneOfMany(_ index: Int, end: Int) -> Bool {
        let before = has(["as", "às", "os"], at: index - 1) ? index - 2 : index - 1
        return has(TypedVocabulary.beforeEveryWeekday, at: before) || has(TypedVocabulary.pluralWeekdays, at: index)
            || has(Self.listMarks, at: end) && weekday(at: end + 1) != nil
    }
}
