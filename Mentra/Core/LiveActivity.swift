import Foundation

/// Something ongoing that keeps the island open in its compact form, unlike a transient `Overlay`.
enum LiveActivity: Hashable {
    case nowPlaying
    case agent
    case calendar
}

/// A live activity that wants the compact island, with what the arbitration needs to rank it.
struct ActivityCandidate: Equatable {
    enum Urgency: Int, Comparable {
        /// Running in the background: music playing, an agent working.
        case ambient
        /// Wants the user: an agent waiting for permission or input.
        case attention

        static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    var activity: LiveActivity
    var urgency: Urgency
    /// When the activity last changed state (started, paused, needed attention).
    var since: Date
}

extension LiveActivity {
    /// Picks the one activity the compact island shows when several are live at once.
    static func primary(among candidates: [ActivityCandidate]) -> LiveActivity? {
        candidates.max { lhs, rhs in
            if lhs.urgency != rhs.urgency { return lhs.urgency < rhs.urgency }
            return lhs.since < rhs.since
        }?.activity
    }
}
