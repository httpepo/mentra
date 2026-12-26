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
    /// The song's item in the app's queue, which queue commands name. Nil for apps without a queue.
    var itemID: QueueItemID?
    /// Nil for AAC, and for apps that report no format.
    var quality: AudioQuality?
    /// Nil when the app reports no transition into the next song.
    var transition: SongTransition?
    var isInTransition: Bool
    var publishedModes: PlayerModes

    var key: SongKey {
        SongKey(title: title, artist: artist, album: album, duration: Int((duration ?? 0).rounded()))
    }

    /// The moment the song hands over to the next one, in seconds into it: the start of its transition into the next
    /// song, else its end. Nil when the app reports neither.
    var handoverTime: TimeInterval? {
        transition?.start ?? duration
    }

    /// True while the app mixes this song into the next one so that both are heard. Dead-air removal is a
    /// transition too, but no mix is heard.
    var isMixing: Bool {
        isInTransition && transition?.isAudibleMix == true
    }

    /// How far the mix into the next song has come at `position`: 0 at the transition's start and 1 at its end,
    /// eased in and out so what follows it starts and settles gently. Nil while the song is not mixing.
    func mixProgress(at position: TimeInterval) -> Double? {
        guard isMixing, let transition else { return nil }
        let length = transition.end - transition.start
        let progress = length > 0 ? min(max((position - transition.start) / length, 0), 1) : 1
        return progress * progress * (3 - 2 * progress)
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

/// Apple Music's lossless and spatial formats. Nil (no badge) for AAC and for every other app.
enum AudioQuality: Equatable {
    /// ALAC up to 48 kHz.
    case lossless(bitDepth: Int, sampleRate: Double)
    /// ALAC above 48 kHz.
    case hiResLossless(bitDepth: Int, sampleRate: Double)
    /// An E-AC-3 or AC-4 stream, or spatial audio with more than two channels.
    case dolbyAtmos

    var title: String {
        switch self {
        case .lossless: "Lossless"
        case .hiResLossless: "Hi-Res Lossless"
        case .dolbyAtmos: "Dolby Atmos"
        }
    }

    /// The bit depth and sample rate of a lossless song, such as "24-bit/96 kHz", as far as the app reports them.
    var detail: String? {
        switch self {
        case .lossless(let bitDepth, let sampleRate), .hiResLossless(let bitDepth, let sampleRate):
            guard sampleRate > 0 else { return nil }
            let rate = String(format: "%g kHz", sampleRate / 1000)
            return bitDepth > 0 ? "\(bitDepth)-bit/\(rate)" : rate
        case .dolbyAtmos:
            return nil
        }
    }

    /// Reads the format the app reports for the song as it plays. `codec` is the FourCC's text, such as "alac" or
    /// "qaac". Apple's protected streams put a letter before the base format, as in "qaac" for AAC (measured), so
    /// the codec is matched by its last letters. `spatialized` counts only together with `multiChannel`, so stereo
    /// that is merely rendered spatially gets no badge.
    init?(codec: String, sampleRate: Double, bitDepth: Int, spatialized: Bool, multiChannel: Bool) {
        let format = codec.lowercased().filter { $0.isLetter || $0.isNumber }
        if format.hasSuffix("lac") {
            self = sampleRate > 48_000 ? .hiResLossless(bitDepth: bitDepth, sampleRate: sampleRate)
                                       : .lossless(bitDepth: bitDepth, sampleRate: sampleRate)
        } else if format.hasSuffix("ec3") || format.hasSuffix("ac4") || (spatialized && multiChannel) {
            self = .dolbyAtmos
        } else {
            return nil
        }
    }
}

/// When the playing app moves from this song to the next one, in seconds into this song: a mix both are heard in,
/// or a trim of the silence between them.
struct SongTransition: Equatable {
    var start: TimeInterval
    var end: TimeInterval
    /// Raw MediaRemote style. 3 is "Dead-Air Removal" (measured): silence trimmed, no audible mix.
    var style: Int

    var isAudibleMix: Bool { style != 3 }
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
        case (.playing(_, let since), .track(let track, isPlaying: true, _)):
            .playing(track, since: since)
        case (_, .track(let track, isPlaying: true, _)):
            .playing(track, since: now)
        case (.playing, .track(let track, isPlaying: false, _)):
            .paused(track, since: now)
        case (.paused(_, let since), .track(let track, isPlaying: false, _)):
            .paused(track, since: since)
        case (.stopped, .track(let track, isPlaying: false, _)), (.dormant, .track(let track, isPlaying: false, _)):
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
    /// `upNext` is nil when the app accepts no queue commands.
    case track(Track, isPlaying: Bool, upNext: UpNext?)

    var track: Track? {
        if case .track(let track, _, _) = self { track } else { nil }
    }

    var upNext: UpNext? {
        if case .track(_, _, let upNext) = self { upNext } else { nil }
    }

    /// Every decoded artwork in the report, the song's and its queue's, for the next line to reuse.
    var artworks: [Artwork] {
        guard case .track(let track, _, let upNext) = self else { return [] }
        return ([track.artwork] + (upNext?.items.map(\.artwork) ?? [])).compactMap { $0 }
    }

    /// The same report with the song moved to `position` at `now`, to show a seek before the app confirms it.
    func seeking(to position: TimeInterval, at now: Date) -> Report {
        guard case .track(var track, let isPlaying, let upNext) = self else { return self }
        track.elapsed = position
        track.reference = now
        return .track(track, isPlaying: isPlaying, upNext: upNext)
    }

    /// The same report with `command` applied to the queue, to show it before the app confirms it.
    func applying(_ command: QueueCommand) -> Report {
        guard case .track(let track, let isPlaying, let upNext?) = self else { return self }
        return .track(track, isPlaying: isPlaying, upNext: upNext.applying(command))
    }
}

extension Report {
    /// Parses one JSON line from MentraBridge (MentraBridge/MentraBridge.m lists its fields).
    /// `now` and `uptime` are this process's wall clock and system uptime, read together, which turn the line's
    /// uptime stamp into a date. An artwork in `previousArtworks` is reused when the line carries the same bytes,
    /// so the song's artwork and its queue's are not decoded again on every line.
    init(bridgeLine: Data, now: Date, uptime: TimeInterval, previousArtworks: [Artwork]) throws {
        let line = try JSONDecoder().decode(BridgeLine.self, from: bridgeLine)
        guard let title = line.title, !title.isEmpty else {
            self = .nothing
            return
        }
        func artwork(_ base64: String?) -> Artwork? {
            guard let data = base64.flatMap({ Data(base64Encoded: $0) }) else { return nil }
            return previousArtworks.first { $0.data == data } ?? Artwork(data: data)
        }
        let quality = line.audioFormat.flatMap { format in
            AudioQuality(codec: format.codec ?? "", sampleRate: format.sampleRate ?? 0, bitDepth: format.bitDepth ?? 0,
                         spatialized: format.spatialized ?? false, multiChannel: format.multiChannel ?? false)
        }
        let track = Track(title: title,
                          artist: line.artist ?? "",
                          album: line.album ?? "",
                          duration: line.duration.flatMap { $0 > 0 ? $0 : nil },
                          elapsed: line.elapsedTime ?? 0,
                          reference: now.addingTimeInterval((line.timestamp ?? uptime) - uptime),
                          rate: line.playbackRate ?? (line.playing ? 1 : 0),
                          bundleID: line.bundleIdentifier,
                          artwork: artwork(line.artworkData),
                          itemID: line.contentItemID.map(QueueItemID.init(raw:)),
                          quality: quality,
                          transition: line.transition.map { SongTransition(start: $0.start, end: $0.end, style: $0.style) },
                          isInTransition: line.inTransition ?? false,
                          publishedModes: PlayerModes(shuffle: line.shuffle, repeatMode: line.repeatMode))
        let names = Set(line.queueAbilities ?? [])
        let abilities = QueueAbilities(QueueAbilities.names.filter { names.contains($0.name) }.map(\.ability))
        let items = (line.queue ?? []).map { entry in
            QueueItem(id: QueueItemID(raw: entry.id), title: entry.title ?? "", artist: entry.artist ?? "",
                      album: entry.album ?? "", duration: entry.duration.flatMap { $0 > 0 ? $0 : nil },
                      artwork: artwork(entry.artworkData))
        }
        self = .track(track, isPlaying: line.playing, upNext: abilities.isEmpty ? nil : UpNext(items: items, abilities: abilities))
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
    var contentItemID: String?
    var inTransition: Bool?
    var audioFormat: AudioFormat?
    var transition: Transition?
    var queueAbilities: [String]?
    var queue: [QueueEntry]?
    var shuffle: Bool?
    var repeatMode: RepeatMode?

    struct AudioFormat: Decodable {
        var codec: String?
        var sampleRate: Double?
        var bitDepth: Int?
        var spatialized: Bool?
        var multiChannel: Bool?
    }

    struct Transition: Decodable {
        var start: Double
        var end: Double
        var style: Int
    }

    struct QueueEntry: Decodable {
        var id: String
        var title: String?
        var artist: String?
        var album: String?
        var duration: Double?
        var artworkData: String?
    }
}
