import Foundation

enum LivenessCheck: Equatable {
    case blink
    case headTurn
    case blinkAndHeadTurn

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
