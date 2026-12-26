import Foundation

struct TypedSentence {
    struct Word {
        let text: Substring
        let key: String
        let isJoined: Bool
        var isTaken = false
    }

    private(set) var words: [Word] = []
    var part: PartOfDay?
    let now: Date
    let ownCalendar: Calendar
    let calendar: Calendar

    init(_ typed: String, now: Date, calendar: Calendar) {
        self.now = now
        ownCalendar = calendar
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        self.calendar = gregorian

        let text = typed.replacing(#/(\d)\s*([ap])\.\s?m\.?(?!\p{L})/#.ignoresCase()) { "\($0.1)\($0.2)m" }
        let address = #/:\/\/|\w@\w+\.\w|\w\.(?:com|net|org|io|app|br)\b/#.ignoresCase()
        let word = #/[cpsw]\/(?!\d)|\d{1,2}[:h]\d{2}(?!\d)|\d+(?:[.,]\d+)*|\p{L}[\p{L}\p{M}]*(?:['’]\p{L}+)*|\X/#.ignoresCase()
        for chunk in text.split(whereSeparator: \.isWhitespace) {
            if chunk.contains(address) {
                words.append(Word(text: chunk, key: "", isJoined: false))
                continue
            }
            for match in chunk.matches(of: word) {
                words.append(Word(text: match.output, key: Self.key(of: match.output), isJoined: match.range.lowerBound > chunk.startIndex))
            }
        }
    }

    private static func key(of word: Substring) -> String {
        switch word.lowercased() {
        case "à", "á": "à"
        case "às", "ás": "às"
        case let word: word.folding(options: .diacriticInsensitive, locale: nil).replacing("’", with: "'")
        }
    }

    private static let separators: Set = [",", ";", ":", "-", "–", "—", "|", "·", "@", "~", "/"]

    var title: String {
        let hasTaken = words.contains(where: \.isTaken)
        var kept: [Word] = []
        for (index, word) in words.enumerated() where !word.isTaken {
            let followsGap = index > 0 && words[index - 1].isTaken
            if followsGap, word.key == ")", kept.last?.key == "(" {
                kept.removeLast()
            } else if !hasTaken || !Self.separators.contains(word.key) || kept.last.map({ !Self.separators.contains($0.key) }) == true {
                let isJoined = word.isJoined && (!followsGap || [",", ")"].contains(word.key))
                kept.append(Word(text: word.text, key: word.key, isJoined: isJoined))
            }
        }
        while hasTaken, let last = kept.last, Self.separators.contains(last.key) { kept.removeLast() }
        let title = kept.reduce(into: "") { $0 += ($1.isJoined || $0.isEmpty ? "" : " ") + $1.text }
        return title.isEmpty ? EventDraft.untitled : title
    }
}

extension TypedSentence {
    func key(_ index: Int) -> String? {
        words.indices.contains(index) && !words[index].isTaken ? words[index].key : nil
    }

    func has(_ keys: Set<String>, at index: Int) -> Bool { key(index).map(keys.contains) ?? false }

    func hasJoined(_ keys: Set<String>, at index: Int) -> Bool { has(keys, at: index) && words[index].isJoined }

    func number(_ index: Int) -> Int? { key(index).flatMap { Int($0) } }

    func end(of phrases: [[String]], at index: Int) -> Int? {
        phrases.first { phrase in phrase.indices.allSatisfy { key(index + $0) == phrase[$0] } }.map { index + $0.count }
    }

    func isFree(_ index: Int) -> Bool { !words[index].isJoined || has(["(", "[", "@", "~", ",", ";", "c/", "p/", "s/", "w/"], at: index - 1) }

    func isTaken(_ index: Int) -> Bool { words.indices.contains(index) && words[index].isTaken }

    func followsTaken(_ index: Int) -> Bool { isTaken(has([","], at: index - 1) ? index - 2 : index - 1) }

    func isNoun(_ index: Int) -> Bool {
        guard let key = key(index), key.first?.isLetter == true else { return false }
        return !TypedVocabulary.links.contains(key) && !TypedVocabulary.temporal.contains(key)
    }

    func first<Value>(_ read: (Int) -> Value?) -> Value? {
        for index in words.indices { if let value = read(index) { return value } }
        return nil
    }

    mutating func take(_ range: Range<Int>, after links: [[String]] = []) {
        var first = range.lowerBound
        while let link = links.first(where: { end(of: [$0], at: first - $0.count) != nil }) { first -= link.count }
        for index in first..<range.upperBound { words[index].isTaken = true }
    }

    mutating func takePhrase(_ phrases: [[String]], after links: [[String]] = []) -> Bool {
        guard let range = first({ index in end(of: phrases, at: index).map { index..<$0 } }) else { return false }
        take(range, after: links)
        return true
    }
}

struct TypedDelay {
    var day: Date
    var moment: Date?
}

extension TypedSentence {
    mutating func takeAllDay() -> Bool { takePhrase(TypedVocabulary.allDay) }

    mutating func takeDelay() -> TypedDelay? {
        guard let (range, amount) = first({ index in
            number(index - 1) == nil ? end(of: TypedVocabulary.delays, at: index).flatMap { amount(at: $0) }.map { (index..<$0.end, $0.amount) } : nil
        }) else { return nil }
        take(range)
        let date = calendar.date(byAdding: amount, to: now) ?? now
        let isWithinTheDay = amount.day == nil && amount.month == nil
        let moment = isWithinTheDay ? calendar.dateInterval(of: .minute, for: date)?.start : nil
        return TypedDelay(day: calendar.startOfDay(for: date), moment: moment)
    }

    mutating func takeLength() -> TimeInterval? {
        guard let (range, minutes) = first({ index in length(at: index).map { (index..<$0.end, $0.minutes) } }) else { return nil }
        take(range, after: TypedVocabulary.lengthLinks)
        return TimeInterval(minutes * 60)
    }

    private func length(at index: Int) -> (minutes: Int, end: Int)? {
        guard isFree(index), let (amount, end) = amount(at: index), amount.day == nil, amount.month == nil else { return nil }
        let minutes = (amount.hour ?? 0) * 60 + (amount.minute ?? 0)
        if has(["for", "during", "por", "durante"], at: index - 1) { return minutes > 0 ? (minutes, end) : nil }
        let isRelative = has(TypedVocabulary.beforeAnotherLength, at: index - 1) || has(TypedVocabulary.beforeAnotherLength, at: end)
        let isOneOfMany = (1...2).contains { has(TypedVocabulary.beforeALength, at: index - $0) }
        let isApart = index == 0 || isTaken(index - 1) || isTaken(end), isLinked = has(["de"], at: index - 1)
        guard !isRelative, !isOneOfMany, 1...(isLinked ? 24 : isApart ? 8 : 4) * 60 ~= minutes else { return nil }
        return (minutes, index == 0 && has(["de", "of"], at: end) ? end + 1 : end)
    }

    private func amount(at index: Int) -> (amount: DateComponents, end: Int)? {
        if let end = end(of: TypedVocabulary.halfHours, at: index) { return (DateComponents(minute: 30), end) }
        if let clock = key(index)?.wholeMatch(of: #/(\d{1,2})h(\d\d)/#) {
            return (DateComponents(hour: Int(clock.1), minute: Int(clock.2)), index + (hasJoined(["min"], at: index + 1) ? 2 : 1))
        }
        if let hours = key(index)?.wholeMatch(of: #/(\d{1,2})[.,](\d)/#), let whole = Int(hours.1), let tenth = Int(hours.2),
           has(TypedVocabulary.hours, at: index + 1) {
            return (DateComponents(minute: whole * 60 + tenth * 6), index + 2)
        }
        let counted = key(index).flatMap { TypedVocabulary.counts[$0] ?? TypedVocabulary.hourWords[$0] }
        guard let count = number(index) ?? counted, count < 1000 else { return nil }
        let unit = index + (hasJoined(["-"], at: index + 1) ? 2 : 1)
        if has(TypedVocabulary.minutes, at: unit) { return (DateComponents(minute: count), unit + 1) }
        if has(TypedVocabulary.hours, at: unit) {
            let half = end(of: TypedVocabulary.andAHalf, at: unit + 1)
            return (DateComponents(hour: count, minute: half == nil ? 0 : 30), half ?? unit + 1)
        }
        if has(TypedVocabulary.days, at: unit) { return (DateComponents(day: count), unit + 1) }
        if has(TypedVocabulary.weeks, at: unit) { return (DateComponents(day: count * 7), unit + 1) }
        return has(TypedVocabulary.wordsForMonths, at: unit) ? (DateComponents(month: count), unit + 1) : nil
    }
}

extension TypedSentence {
    mutating func takePartOfDay() {
        guard part == nil, let (found, range) = first({ index in partOfDay(at: index).map { ($0.part, index..<$0.end) } }) else { return }
        take(range, after: TypedVocabulary.partLinks)
        part = found
    }

    func partOfDay(at index: Int) -> (part: PartOfDay, end: Int)? {
        for (part, phrases) in TypedVocabulary.partsOfDay + (followsTaken(index) ? TypedVocabulary.partsAfterADay : []) {
            if let end = end(of: phrases, at: index) { return (part, end) }
        }
        return nil
    }

    var usualMinute: Int? {
        let meal = first { meal(at: $0) }
        if let part { return meal.flatMap { part.includes($0) ? $0 : nil } ?? part.usualMinute }
        return meal ?? first { partName(at: $0)?.usualMinute } ?? first { key($0).flatMap { TypedVocabulary.usualHours[$0] } }.map { $0 * 60 }
    }

    var impliedMinute: Int? {
        if part != nil { return usualMinute }
        return first { has(TypedVocabulary.beforeAnotherEvent, at: $0 - 1) ? nil : meal(at: $0) ?? partName(at: $0)?.usualMinute }
    }

    private func partName(at index: Int) -> PartOfDay? { key(index).flatMap { TypedVocabulary.partNames[$0] } }

    private func meal(at index: Int) -> Int? {
        if key(index) == "cena", (0..<index).contains(where: isNoun) { return nil }
        return TypedVocabulary.meals.first(where: { end(of: $0.phrases, at: index) != nil })?.minute
    }
}
