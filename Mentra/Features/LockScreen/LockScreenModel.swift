import CoreGraphics
import Foundation

enum CardVisibility: Equatable {
    case shown
    case hidden(HiddenReason)

    static let fadeIn: TimeInterval = 0.2

    init(locked: Bool, displayAsleep: Bool, enabled: Bool, playback: Playback) {
        self = if !locked {
            .hidden(.unlocked)
        } else if displayAsleep {
            .hidden(.displayAsleep)
        } else if !enabled {
            .hidden(.disabled)
        } else if playback.track == nil {
            .hidden(.nothingPlaying)
        } else {
            .shown
        }
    }
}

enum HiddenReason: Equatable {
    case unlocked
    case displayAsleep
    case disabled
    case nothingPlaying

    var fadeOut: TimeInterval {
        self == .nothingPlaying ? 0.3 : 0
    }
}

struct CardGeometry: Equatable {
    var frame: CGRect
    var scale: CGFloat

    static let referenceWidth: CGFloat = 1512
    static let cardWidth: CGFloat = 380
    static let panelHeight: CGFloat = 250
    static let offsetRange: ClosedRange<Double> = -80...200

    init(screen: CGRect, offset: Double) {
        let scale = min(max(1 + (screen.width / Self.referenceWidth - 1) / 4, 0.9), 1.2)
        let size = CGSize(width: (Self.cardWidth * scale).rounded(), height: (Self.panelHeight * scale).rounded())
        let offset = CGFloat(min(max(offset, Self.offsetRange.lowerBound), Self.offsetRange.upperBound))
        frame = CGRect(x: (screen.midX - size.width / 2).rounded(), y: (screen.minY + screen.height / 5 + offset).rounded(),
                       width: size.width, height: size.height)
        self.scale = scale
    }
}

enum MusicActivity: Equatable {
    case playing
    case stopped(at: Date)
    case idle

    func updated(isPlaying: Bool, at now: Date) -> MusicActivity {
        if isPlaying { return .playing }
        if case .playing = self { return .stopped(at: now) }
        return self
    }
}

struct KeepAwakeRule: Equatable {
    var limit: TimeInterval

    static let grace: TimeInterval = 10

    func holdUntil(at now: Date, lockedSince: Date?, music: MusicActivity) -> Date? {
        guard let lockedSince else { return nil }
        let timeout = lockedSince + limit
        let end: Date
        switch music {
        case .idle: return nil
        case .playing: end = timeout
        case .stopped(let since): end = min(since + Self.grace, timeout)
        }
        return now < end ? end : nil
    }
}
