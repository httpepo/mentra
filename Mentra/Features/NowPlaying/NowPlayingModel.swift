import AppKit

/// One song as the playing app reports it. The position is computed from `elapsed`, `reference` and `rate`,
/// never stored per tick.
struct Track: Equatable {
    var title: String
    var artist: String
    var album: String
    /// Nil when the app does not know it, as for a live stream.
    var duration: TimeInterval?
    /// The playback position at `reference`.
    var elapsed: TimeInterval
    var reference: Date
    /// 1 at normal speed.
    var rate: Double
    /// The app that reported the song.
    var bundleID: String?
    var artwork: Artwork?

    var key: SongKey {
        SongKey(title: title, artist: artist, album: album, duration: Int((duration ?? 0).rounded()))
    }

    /// The position at `date` while the song plays.
    func position(at date: Date) -> TimeInterval {
        clamped(elapsed + date.timeIntervalSince(reference) * rate)
    }

    fileprivate func clamped(_ position: TimeInterval) -> TimeInterval {
        min(max(position, 0), duration ?? .infinity)
    }
}

/// Identifies a song across reports, for caching its lyrics and noticing when the song changes.
struct SongKey: Hashable {
    var title: String
    var artist: String
    var album: String
    /// Whole seconds, 0 when unknown.
    var duration: Int
}

struct Artwork: Equatable {
    let data: Data
    let image: NSImage
    let tint: SongColor

    init?(data: Data) {
        guard let image = NSImage(data: data) else { return nil }
        self.data = data
        self.image = image
        tint = SongColor(artwork: data)
    }

    static func == (lhs: Artwork, rhs: Artwork) -> Bool { lhs.data == rhs.data }
}

/// The music state the island shows.
enum Playback: Equatable {
    case stopped
    /// `since` is when playback last started.
    case playing(Track, since: Date)
    /// Paused recently enough to keep the compact island open. `since` is when it paused.
    case paused(Track, since: Date)
    /// Paused for longer than the Collapse on Pause delay, or already paused when Mentra first saw it.
    /// The expanded island still shows it; the compact island does not.
    case dormant(Track)

    var track: Track? {
        switch self {
        case .stopped: nil
        case .playing(let track, _), .paused(let track, _), .dormant(let track): track
        }
    }

    var isPlaying: Bool {
        if case .playing = self { true } else { false }
    }

    func position(at date: Date) -> TimeInterval {
        switch self {
        case .stopped: 0
        case .playing(let track, _): track.position(at: date)
        case .paused(let track, _), .dormant(let track): track.clamped(track.elapsed)
        }
    }

    var activity: ActivityCandidate? {
        switch self {
        case .playing(_, let since), .paused(_, let since):
            ActivityCandidate(activity: .nowPlaying, urgency: .ambient, since: since)
        case .stopped, .dormant:
            nil
        }
    }

    /// The state after the bridge reports `report` at `now`. Applying the same report twice changes nothing.
    func applying(_ report: Report, at now: Date) -> Playback {
        switch (self, report) {
        case (_, .nothing):
            .stopped
        case (.playing(_, let since), .track(let track, isPlaying: true)):
            .playing(track, since: since)
        case (_, .track(let track, isPlaying: true)):
            .playing(track, since: now)
        case (.playing, .track(let track, isPlaying: false)):
            .paused(track, since: now)
        case (.paused(_, let since), .track(let track, isPlaying: false)):
            .paused(track, since: since)
        case (.stopped, .track(let track, isPlaying: false)), (.dormant, .track(let track, isPlaying: false)):
            .dormant(track)
        }
    }

    /// The state at `now` when a pause keeps the compact island for `linger` seconds (nil: until playback changes).
    func expired(at now: Date, linger: TimeInterval?) -> Playback {
        guard case .paused(let track, let since) = self, let linger, now >= since + linger else { return self }
        return .dormant(track)
    }

    /// When `expired(at:linger:)` will next change the state, if ever.
    func expiry(linger: TimeInterval?) -> Date? {
        guard case .paused(_, let since) = self, let linger else { return nil }
        return since + linger
    }
}

/// What one line from MentraBridge says.
enum Report: Equatable {
    case nothing
    case track(Track, isPlaying: Bool)

    var track: Track? {
        if case .track(let track, _) = self { track } else { nil }
    }

    /// The same report with the song moved to `position` at `now`, to show a seek before the app confirms it.
    func seeking(to position: TimeInterval, at now: Date) -> Report {
        guard case .track(var track, let isPlaying) = self else { return self }
        track.elapsed = position
        track.reference = now
        return .track(track, isPlaying: isPlaying)
    }
}

extension Report {
    /// Parses one JSON line from MentraBridge (MentraBridge/MentraBridge.m lists its fields).
    /// `now` and `uptime` are this process's wall clock and system uptime, read together, which turn the line's
    /// uptime stamp into a date. `previousArtwork` is reused when the artwork is unchanged, which skips decoding.
    init(bridgeLine: Data, now: Date, uptime: TimeInterval, previousArtwork: Artwork?) throws {
        let line = try JSONDecoder().decode(BridgeLine.self, from: bridgeLine)
        guard let title = line.title, !title.isEmpty else {
            self = .nothing
            return
        }
        let artworkData = line.artworkData.flatMap { Data(base64Encoded: $0) }
        let artwork = artworkData.flatMap { $0 == previousArtwork?.data ? previousArtwork : Artwork(data: $0) }
        let track = Track(title: title,
                          artist: line.artist ?? "",
                          album: line.album ?? "",
                          duration: line.duration.flatMap { $0 > 0 ? $0 : nil },
                          elapsed: line.elapsedTime ?? 0,
                          reference: now.addingTimeInterval((line.timestamp ?? uptime) - uptime),
                          rate: line.playbackRate ?? (line.playing ? 1 : 0),
                          bundleID: line.bundleIdentifier,
                          artwork: artwork)
        self = .track(track, isPlaying: line.playing)
    }
}

private struct BridgeLine: Decodable {
    var title: String?
    var artist: String?
    var album: String?
    var duration: Double?
    var elapsedTime: Double?
    var timestamp: Double?
    var playbackRate: Double?
    var playing: Bool
    var bundleIdentifier: String?
    var artworkData: String?
}
