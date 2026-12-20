import Foundation

/// The song after the shown one, which the island previews in the seconds before the shown song hands over to it.
struct UpNextPreview: OverlayPayload {
    var song: QueueItem
    /// When the shown song hands over to `song`. The countdown runs to it, and the overlay leaves then.
    var handover: Date
    /// The shown song's color, which the countdown ring takes.
    var tint: SongColor

    var symbolName: String { Self.symbol }
    var title: String { song.title }
    var meter: Double? { nil }
    var endsAt: Date? { handover }
}

extension UpNextPreview {
    static let symbol = "text.line.first.and.arrowtriangle.forward"
    /// Seconds before the handover that the preview appears.
    static let lead: TimeInterval = 10
    /// The least time a preview must have left to appear. A shorter one would leave before it could be read.
    static let shortest: TimeInterval = 3

    /// The preview of `song`, the song after `track`, which hands over to it at `handover`.
    init(song: QueueItem, after track: Track, handover: Date) {
        self.init(song: song, handover: handover, tint: track.artwork?.tint ?? .white)
    }

    /// When the preview shows for the song `playback` plays, judged at `now`: from `lead` seconds before the
    /// handover, or from `now` when that moment has passed, until the handover. Nil while the song is not playing,
    /// when its length is unknown, or when less than `shortest` seconds of the preview would be left.
    static func schedule(for playback: Playback, at now: Date) -> DateInterval? {
        guard case .playing(let track, _) = playback, track.rate > 0, let handoverTime = track.handoverTime else {
            return nil
        }
        let handover = track.reference.addingTimeInterval((handoverTime - track.elapsed) / track.rate)
        let start = max(handover.addingTimeInterval(-lead), now)
        guard handover.timeIntervalSince(start) >= shortest else { return nil }
        return DateInterval(start: start, end: handover)
    }

    /// A made-up song that hands over `lead` seconds from now, for the Debug menu.
    static var sample: UpNextPreview {
        UpNextPreview(song: QueueItem(id: QueueItemID(raw: "sample"), title: "Sample Song", artist: "Sample Artist",
                                      album: "", duration: 200, artwork: nil),
                      handover: .now + lead, tint: .white)
    }
}
