import Foundation

/// Lyrics timed line by line, parsed from LRC.
struct SyncedLyrics: Equatable {
    struct Line: Equatable {
        /// Seconds into the song, with the file's [offset:] applied.
        var time: TimeInterval
        /// Empty for an instrumental break.
        var text: String
    }

    /// Sorted by time.
    let lines: [Line]

    /// How far ahead of the playback position a line shows, so it appears as the singer reaches it.
    static let lead: TimeInterval = 0.15

    /// Parses LRC text. Nil when it has no timed line.
    init?(lrc: String) {
        var lines: [Line] = []
        var offset: TimeInterval = 0
        for row in lrc.split(whereSeparator: \.isNewline) {
            var rest = row.drop { $0.isWhitespace }
            var times: [TimeInterval] = []
            while rest.first == "[", let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                if let time = Self.time(fromTag: tag) {
                    times.append(time)
                } else if tag.lowercased().hasPrefix("offset:"), let milliseconds = Double(tag.dropFirst(7).trimmingCharacters(in: .whitespaces)) {
                    // A positive offset shows the lyrics sooner.
                    offset = milliseconds / 1000
                }
                rest = rest[rest.index(after: close)...]
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            lines += times.map { Line(time: $0, text: text) }
        }
        guard !lines.isEmpty else { return nil }
        self.lines = lines.map { Line(time: $0.time - offset, text: $0.text) }.sorted { $0.time < $1.time }
    }

    /// The line being sung at `position`: the last one that starts at or before `position + lead`.
    /// Nil before the first line.
    func line(at position: TimeInterval) -> Line? {
        let target = position + Self.lead
        var low = 0
        var high = lines.count
        while low < high {
            let middle = (low + high) / 2
            if lines[middle].time <= target { low = middle + 1 } else { high = middle }
        }
        return low > 0 ? lines[low - 1] : nil
    }

    /// Reads "mm:ss", "mm:ss.xx" or "mm:ss:xx". Other tags, such as [ar:Artist], give nil.
    private static func time(fromTag tag: Substring) -> TimeInterval? {
        let parts = tag.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3,
              parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && ($0.isNumber || $0 == ".") } }),
              let minutes = Double(parts[0]), let seconds = Double(parts[1]) else { return nil }
        var time = minutes * 60 + seconds
        if parts.count == 3 {
            guard let fraction = Double("0." + parts[2]) else { return nil }
            time += fraction
        }
        return time
    }
}

/// The result of looking a song up, cached for the session.
enum LyricsLookup: Equatable {
    case found(SyncedLyrics)
    case notFound
}

/// Looks up synced lyrics on LRCLIB (lrclib.net).
enum LRCLIB {
    private struct Record: Decodable {
        var duration: Double?
        var syncedLyrics: String?
    }

    /// Asks for the exact song first, then searches by title and artist. Throws when LRCLIB cannot be reached,
    /// so a failed lookup is not cached as "no lyrics".
    static func lookUp(_ song: SongKey) async throws -> LyricsLookup {
        var exact = [URLQueryItem(name: "track_name", value: song.title),
                     URLQueryItem(name: "artist_name", value: song.artist),
                     URLQueryItem(name: "album_name", value: song.album)]
        if song.duration > 0 { exact.append(URLQueryItem(name: "duration", value: String(song.duration))) }
        if let record: Record = try await fetch("get", exact),
           let lyrics = record.syncedLyrics.flatMap(SyncedLyrics.init(lrc:)) {
            return .found(lyrics)
        }

        let search = [URLQueryItem(name: "track_name", value: song.title), URLQueryItem(name: "artist_name", value: song.artist)]
        let records: [Record] = try await fetch("search", search) ?? []
        // A recording of another length would show every line at the wrong moment.
        let candidates = records.filter { record in
            guard record.syncedLyrics != nil else { return false }
            guard song.duration > 0, let duration = record.duration else { return true }
            return abs(duration - Double(song.duration)) <= 3
        }
        let best = candidates.min { lhs, rhs in
            abs((lhs.duration ?? 0) - Double(song.duration)) < abs((rhs.duration ?? 0) - Double(song.duration))
        }
        guard let lyrics = best?.syncedLyrics.flatMap(SyncedLyrics.init(lrc:)) else { return .notFound }
        return .found(lyrics)
    }

    /// Nil on 404, which LRCLIB answers when it has no such song.
    private static func fetch<Value: Decodable>(_ endpoint: String, _ query: [URLQueryItem]) async throws -> Value? {
        var components = URLComponents(string: "https://lrclib.net/api/\(endpoint)")!
        components.queryItems = query
        var request = URLRequest(url: components.url!, timeoutInterval: 10)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        request.setValue("Mentra/\(version) (macOS)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 { return nil }
        guard status == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(Value.self, from: data)
    }
}
