import CoreGraphics
import Foundation

/// Whether the lock-screen card shows. One function of the lock, the display, the user's switch and the music
/// decides it, so no flag can drift from the others.
enum CardVisibility: Equatable {
    case shown
    case hidden(HiddenReason)

    /// Seconds the card takes to fade in.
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

/// Why the card is hidden. The reason decides how the card leaves.
enum HiddenReason: Equatable {
    case unlocked
    case displayAsleep
    case disabled
    /// No song: the app stopped reporting one or quit.
    case nothingPlaying

    /// Seconds the card takes to fade out. It leaves at once on unlock: a fade that outlives the lock screen
    /// looks broken.
    var fadeOut: TimeInterval {
        self == .nothingPlaying ? 0.3 : 0
    }
}

/// Where the card's panel goes on one screen, from the screen's frame and the user's offset alone.
struct CardGeometry: Equatable {
    /// The panel in screen coordinates. The card fills its width and sits at its bottom, so a lyric line grows
    /// the card upward and its bottom edge stays put.
    var frame: CGRect
    /// Multiplies every size in the card: 1 on a 1512-point-wide screen.
    var scale: CGFloat

    /// The screen width the card is designed for.
    static let referenceWidth: CGFloat = 1512
    /// The card's width at scale 1.
    static let cardWidth: CGFloat = 380
    /// The panel's height at scale 1: room for the tallest card, the one with a lyric line.
    static let panelHeight: CGFloat = 250
    /// The user's vertical offset in points. Positive moves the card up.
    static let offsetRange: ClosedRange<Double> = -80...200

    init(screen: CGRect, offset: Double) {
        // A quarter of the width ratio: a little larger on wide displays, a little smaller on narrow ones.
        let scale = min(max(1 + (screen.width / Self.referenceWidth - 1) / 4, 0.9), 1.2)
        let size = CGSize(width: (Self.cardWidth * scale).rounded(), height: (Self.panelHeight * scale).rounded())
        let offset = CGFloat(min(max(offset, Self.offsetRange.lowerBound), Self.offsetRange.upperBound))
        // A fifth of the screen height keeps the card's bottom well above the avatar and password field.
        frame = CGRect(x: (screen.midX - size.width / 2).rounded(), y: (screen.minY + screen.height / 5 + offset).rounded(),
                       width: size.width, height: size.height)
        self.scale = scale
    }
}

/// Whether music plays, as the keep-awake rule needs to know it.
enum MusicActivity: Equatable {
    case playing
    /// Stopped playing at this moment: paused, between songs, or the app went away.
    case stopped(at: Date)
    /// Not seen playing since Mentra started.
    case idle

    /// The activity after seeing, at `now`, whether music plays. Seeing the same thing twice changes nothing.
    func updated(isPlaying: Bool, at now: Date) -> MusicActivity {
        if isPlaying { return .playing }
        if case .playing = self { return .stopped(at: now) }
        return self
    }
}

/// When to keep the display awake for music on the lock screen: while locked and playing, through pauses shorter
/// than `grace`, and never past `limit` after the lock.
struct KeepAwakeRule: Equatable {
    /// How long after the lock the display may be held awake.
    var limit: TimeInterval

    /// A short pause or the gap between two songs keeps the display awake this long.
    static let grace: TimeInterval = 10

    /// When the hold ends unless something changes first, or nil to release the display now.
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
