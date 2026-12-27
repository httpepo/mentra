import Foundation

struct ScrobbleTrack: Equatable {
    var title: String
    var artist: String
    var album: String
    var duration: TimeInterval?

    var scrobbleAfter: TimeInterval? {
        guard let duration, duration > 30 else { return nil }
        return min(duration / 2, 240)
    }

    func isSameSong(as other: ScrobbleTrack) -> Bool {
        title == other.title && artist == other.artist && album == other.album
    }
}

extension ScrobbleTrack {
    init?(_ track: Track) {
        let title = track.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let artist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !artist.isEmpty else { return nil }
        self.init(title: title, artist: artist, album: track.album.trimmingCharacters(in: .whitespacesAndNewlines),
                  duration: track.duration)
    }
}

enum ScrobbleEvent: Equatable {
    case nowPlaying(ScrobbleTrack)
    case scrobble(ScrobbleTrack, startedAt: Date)
}

struct ScrobbleTracker {
    static let startOver: TimeInterval = 5

    private var play: Play?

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

    var scrobbleDue: TimeInterval? {
        guard let play, play.rate > 0, case .listening(_, let listened) = play.progress,
              let needed = play.song.scrobbleAfter else { return nil }
        return play.uptime + max(needed - listened, 0) / play.rate
    }

    private struct Play {
        var song: ScrobbleTrack
        var progress: Progress
        var position: TimeInterval
        var rate: Double
        var uptime: TimeInterval

        mutating func advance(to uptime: TimeInterval) {
            let played = max(uptime - self.uptime, 0) * rate
            self.uptime = uptime
            position = min(position + played, song.duration ?? .infinity)
            if case .listening(let startedAt, let listened) = progress {
                progress = .listening(startedAt: startedAt, listened: listened + played)
            }
        }

        mutating func scrobbleIfDue() -> ScrobbleEvent? {
            guard case .listening(let startedAt, let listened) = progress, let needed = song.scrobbleAfter,
                  listened >= needed else { return nil }
            progress = .scrobbled
            return .scrobble(song, startedAt: startedAt)
        }

        mutating func pause() {
            rate = 0
        }

        func continues(with song: ScrobbleTrack, at position: TimeInterval) -> Bool {
            let startedOver = position < ScrobbleTracker.startOver && self.position - position > ScrobbleTracker.startOver
            return self.song.isSameSong(as: song) && !startedOver
        }
    }

    private enum Progress: Equatable {
        case waiting
        case listening(startedAt: Date, listened: TimeInterval)
        case scrobbled
    }
}
