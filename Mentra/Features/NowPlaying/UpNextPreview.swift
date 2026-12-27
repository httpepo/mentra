import Foundation

struct UpNextPreview: OverlayPayload {
    var song: QueueItem
    var handover: Date
    var tint: SongColor

    var symbolName: String { Self.symbol }
    var title: String { song.title }
    var meter: Double? { nil }
    var endsAt: Date? { handover }
}

extension UpNextPreview {
    static let symbol = "text.line.first.and.arrowtriangle.forward"
    static let lead: TimeInterval = 10
    static let shortest: TimeInterval = 3

    init(song: QueueItem, after track: Track, handover: Date) {
        self.init(song: song, handover: handover, tint: track.artwork?.tint ?? .white)
    }

    static func schedule(for playback: Playback, at now: Date) -> DateInterval? {
        guard case .playing(let track, _) = playback, track.rate > 0, let handoverTime = track.handoverTime else {
            return nil
        }
        let handover = track.reference.addingTimeInterval((handoverTime - track.elapsed) / track.rate)
        let start = max(handover.addingTimeInterval(-lead), now)
        guard handover.timeIntervalSince(start) >= shortest else { return nil }
        return DateInterval(start: start, end: handover)
    }

    static var sample: UpNextPreview {
        UpNextPreview(song: QueueItem(id: QueueItemID(raw: "sample"), title: "Sample Song", artist: "Sample Artist",
                                      album: "", duration: 200, artwork: nil),
                      handover: .now + lead, tint: .white)
    }
}
