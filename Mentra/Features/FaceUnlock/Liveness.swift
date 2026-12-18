import Foundation

/// The motion a scan must see before it may unlock. A still photo shows neither a blink nor a head
/// turn, so there is no case that checks nothing.
enum LivenessCheck: Equatable {
    case blink
    case headTurn
    case blinkAndHeadTurn

    /// Turning the blink off leaves the head turn on, whatever the head-turn setting says.
    init(requireBlink: Bool, alsoRequireHeadTurn: Bool) {
        switch (requireBlink, alsoRequireHeadTurn) {
        case (true, false): self = .blink
        case (true, true): self = .blinkAndHeadTurn
        case (false, _): self = .headTurn
        }
    }

    func isSatisfied(blinked: Bool, turned: Bool) -> Bool {
        switch self {
        case .blink: blinked
        case .headTurn: turned
        case .blinkAndHeadTurn: blinked && turned
        }
    }
}

/// Sees one blink: the eye openness falls below 55% of the widest it has been during the scan, after at
/// least two open frames, then comes back to 80% of that widest value.
struct BlinkDetector {
    static let closedFraction = 0.55
    static let reopenedFraction = 0.8
    static let openFramesBeforeBlink = 2

    private(set) var hasBlinked = false
    private var widest = 0.0
    private var openFrames = 0
    private var isClosed = false

    mutating func add(openness: Double) {
        guard !hasBlinked else { return }
        if isClosed {
            hasBlinked = openness >= Self.reopenedFraction * widest
        } else if openFrames >= Self.openFramesBeforeBlink, openness < Self.closedFraction * widest {
            isClosed = true
        } else {
            widest = max(widest, openness)
            openFrames += 1
        }
    }
}

/// Sees a small head turn: the yaw, as the median of each three frames in a row so a single stray
/// frame cannot fake it, spans at least 0.12 during the scan. That is a turn of about 15°.
struct HeadTurnDetector {
    static let requiredSpan = 0.12

    private var recent: [Double] = []
    private var lowest = Double.infinity
    private var highest = -Double.infinity

    var hasTurned: Bool { highest - lowest >= Self.requiredSpan }

    mutating func add(yaw: Double) {
        recent = Array((recent + [yaw]).suffix(3))
        guard recent.count == 3 else { return }
        let median = recent.sorted()[1]
        lowest = min(lowest, median)
        highest = max(highest, median)
    }
}
