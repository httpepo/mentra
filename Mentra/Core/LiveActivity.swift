import Foundation

enum LiveActivity: Hashable {
    case nowPlaying
    case agent
    case calendar
}

struct ActivityCandidate: Equatable {
    enum Urgency: Int, Comparable {
        case ambient
        case attention

        static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    var activity: LiveActivity
    var urgency: Urgency
    var since: Date
}

extension LiveActivity {
    static func primary(among candidates: [ActivityCandidate]) -> LiveActivity? {
        candidates.max { lhs, rhs in
            if lhs.urgency != rhs.urgency { return lhs.urgency < rhs.urgency }
            return lhs.since < rhs.since
        }?.activity
    }
}
