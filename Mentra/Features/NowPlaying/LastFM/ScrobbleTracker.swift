import Foundation

/// A song as Last.fm receives it.
struct ScrobbleTrack: Equatable {
    var title: String
    var artist: String
    var album: String
    /// Nil when the app does not report it.
    var duration: TimeInterval?

    /// How long the song must play to count as listened to: half its length or 4 minutes, whichever is shorter.
    /// Nil for a song of 30 seconds or less, or of unknown length, which is never scrobbled.
    var scrobbleAfter: TimeInterval? {
        guard let duration, duration > 30 else { return nil }
        return min(duration / 2, 240)
    }

    /// Whether `other` is the same song, maybe with a length the app reported later.
    func isSameSong(as other: ScrobbleTrack) -> Bool {
        title == other.title && artist == other.artist && album == other.album
    }
}

extension ScrobbleTrack {
    /// Last.fm takes no song without a title and an artist, so such a song gives nil.
    init?(_ track: Track) {
        let title = track.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let artist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !artist.isEmpty else { return nil }
        self.init(title: title, artist: artist, album: track.album.trimmingCharacters(in: .whitespacesAndNewlines),
                  duration: track.duration)
    }
}

/// What the tracker finds in the playback, for Last.fm.
enum ScrobbleEvent: Equatable {
    /// A song started playing.
    case nowPlaying(ScrobbleTrack)
    /// A song has played long enough to count as listened to. `startedAt` is when it started playing.
    case scrobble(ScrobbleTrack, startedAt: Date)
}

/// Decides, from the playback Mentra sees, when a song starts playing and when it has played long enough to
/// scrobble, by Last.fm's rules: a song longer than 30 seconds counts once it has played for half its length or
/// 4 minutes, whichever comes first. Only time spent playing counts, measured on the system uptime, so pauses,
/// seeks and the Mac's sleep add nothing. The same song again is a new play when it starts over from the beginning.
struct ScrobbleTracker {
    /// A jump back of more than this many seconds that lands within this many seconds of the start starts the song
    /// over.
    static let startOver: TimeInterval = 5

    private var play: Play?

    /// Feeds the playback as it is at `date`, with `uptime` the system uptime at that moment, and returns what
    /// happened since the last call, in order. Feeding the same playback again returns nothing.
    mutating func observe(_ playback: Playback, at date: Date, uptime: TimeInterval) -> [ScrobbleEvent] {
        var events: [ScrobbleEvent] = []
        play?.advance(to: uptime)
        if let scrobble = play?.scrobbleIfDue() { events.append(scrobble) }
        guard let track = playback.track, let song = ScrobbleTrack(track) else {
            play?.pause()
            return events
        }
        let position = playback.position(at: date)
        let rate = playback.isPlaying ? max(track.rate, 0) : 0
        var play = self.play.flatMap { $0.continues(with: song, at: position) ? $0 : nil }
            ?? Play(song: song, progress: .waiting, position: position, rate: 0, uptime: uptime)
        play.song = song
        play.position = position
        play.rate = rate
        if rate > 0, play.progress == .waiting {
            play.progress = .listening(startedAt: date.addingTimeInterval(-position / rate), listened: 0)
            events.append(.nowPlaying(song))
        }
        if let scrobble = play.scrobbleIfDue() { events.append(scrobble) }
        self.play = play
        return events
    }

    /// The uptime at which the playing song will have played long enough to scrobble, if it plays on as it does
    /// now. Observe again then. Nil while no song is on its way to a scrobble.
    var scrobbleDue: TimeInterval? {
        guard let play, play.rate > 0, case .listening(_, let listened) = play.progress,
              let needed = play.song.scrobbleAfter else { return nil }
        return play.uptime + max(needed - listened, 0) / play.rate
    }

    /// One song from the moment it shows until another song shows or it starts over.
    private struct Play {
        var song: ScrobbleTrack
        var progress: Progress
        /// The position at the latest observation.
        var position: TimeInterval
        /// How fast the position moves: 0 while paused or stopped.
        var rate: Double
        /// The system uptime at the latest observation.
        var uptime: TimeInterval

        /// Adds the time played since the latest observation and moves the position on.
        mutating func advance(to uptime: TimeInterval) {
            let played = max(uptime - self.uptime, 0) * rate
            self.uptime = uptime
            position = min(position + played, song.duration ?? .infinity)
            if case .listening(let startedAt, let listened) = progress {
                progress = .listening(startedAt: startedAt, listened: listened + played)
            }
        }

        /// The scrobble, the first time the play has lasted long enough. A length that became known late can make
        /// it due without more time played.
        mutating func scrobbleIfDue() -> ScrobbleEvent? {
            guard case .listening(let startedAt, let listened) = progress, let needed = song.scrobbleAfter,
                  listened >= needed else { return nil }
            progress = .scrobbled
            return .scrobble(song, startedAt: startedAt)
        }

        /// Stops counting time while nothing that can scrobble shows, keeping the play in case its song shows again.
        mutating func pause() {
            rate = 0
        }

        /// Whether `song` at `position` is this play going on: the same song, not jumped back to its beginning.
        func continues(with song: ScrobbleTrack, at position: TimeInterval) -> Bool {
            let startedOver = position < ScrobbleTracker.startOver && self.position - position > ScrobbleTracker.startOver
            return self.song.isSameSong(as: song) && !startedOver
        }
    }

    private enum Progress: Equatable {
        /// Seen but not played yet, as a song that was paused when Mentra started.
        case waiting
        /// Announced as playing, since `startedAt`, and played for `listened` seconds.
        case listening(startedAt: Date, listened: TimeInterval)
        /// Scrobbled. The play reports nothing more.
        case scrobbled
    }
}
