import AppKit

struct Track: Equatable {
    var title: String
    var artist: String
    var album: String
    var duration: TimeInterval?
    var elapsed: TimeInterval
    var reference: Date
    var rate: Double
    var bundleID: String?
    var artwork: Artwork?
    var itemID: QueueItemID?
    var quality: AudioQuality?
    var transition: SongTransition?
    var isInTransition: Bool
    var publishedModes: PlayerModes

    var key: SongKey {
        SongKey(title: title, artist: artist, album: album, duration: Int((duration ?? 0).rounded()))
    }

    var handoverTime: TimeInterval? {
        transition?.start ?? duration
    }

    var isMixing: Bool {
        isInTransition && transition?.isAudibleMix == true
    }

    func mixProgress(at position: TimeInterval) -> Double? {
        guard isMixing, let transition else { return nil }
        let length = transition.end - transition.start
        let progress = length > 0 ? min(max((position - transition.start) / length, 0), 1) : 1
        return progress * progress * (3 - 2 * progress)
    }

    func position(at date: Date) -> TimeInterval {
        clamped(elapsed + date.timeIntervalSince(reference) * rate)
    }

    fileprivate func clamped(_ position: TimeInterval) -> TimeInterval {
        min(max(position, 0), duration ?? .infinity)
    }
}

struct SongKey: Hashable {
    var title: String
    var artist: String
    var album: String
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

enum AudioQuality: Equatable {
    case lossless(bitDepth: Int, sampleRate: Double)
    case hiResLossless(bitDepth: Int, sampleRate: Double)
    case dolbyAtmos

    var title: String {
        switch self {
        case .lossless: "Lossless"
        case .hiResLossless: "Hi-Res Lossless"
        case .dolbyAtmos: "Dolby Atmos"
        }
    }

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

struct SongTransition: Equatable {
    var start: TimeInterval
    var end: TimeInterval
    var style: Int

    var isAudibleMix: Bool { style != 3 }
}

enum Playback: Equatable {
    case stopped
    case playing(Track, since: Date)
    case paused(Track, since: Date)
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

    func expired(at now: Date, linger: TimeInterval?) -> Playback {
        guard case .paused(let track, let since) = self, let linger, now >= since + linger else { return self }
        return .dormant(track)
    }

    func expiry(linger: TimeInterval?) -> Date? {
        guard case .paused(_, let since) = self, let linger else { return nil }
        return since + linger
    }
}

enum Report: Equatable {
    case nothing
    case track(Track, isPlaying: Bool, upNext: UpNext?)

    var track: Track? {
        if case .track(let track, _, _) = self { track } else { nil }
    }

    var upNext: UpNext? {
        if case .track(_, _, let upNext) = self { upNext } else { nil }
    }

    var artworks: [Artwork] {
        guard case .track(let track, _, let upNext) = self else { return [] }
        return ([track.artwork] + (upNext?.items.map(\.artwork) ?? [])).compactMap { $0 }
    }

    func seeking(to position: TimeInterval, at now: Date) -> Report {
        guard case .track(var track, let isPlaying, let upNext) = self else { return self }
        track.elapsed = position
        track.reference = now
        return .track(track, isPlaying: isPlaying, upNext: upNext)
    }

    func applying(_ command: QueueCommand) -> Report {
        guard case .track(let track, let isPlaying, let upNext?) = self else { return self }
        return .track(track, isPlaying: isPlaying, upNext: upNext.applying(command))
    }
}

extension Report {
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
