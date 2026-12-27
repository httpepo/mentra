import Foundation

enum ScanFailure: Error, Equatable {
    case noFace
    case notLive
    case noMatch
    case cameraUnavailable
    case passwordUnavailable
    case interrupted
    case passwordRejected
}

enum FrameObservation: Equatable {
    case noFace
    case face(score: Float, eyeOpenness: Double, yaw: Double)

    init(_ reading: FrameReading, against template: FaceTemplate) {
        guard case .face(let sighting) = reading else {
            self = .noFace
            return
        }
        self = .face(score: template.score(sighting.embedding), eyeOpenness: sighting.eyeOpenness,
                     yaw: sighting.pose.yaw)
    }
}

struct ScanEvidence {
    static let consecutiveFramesToMatch = 2

    let threshold: Float
    let liveness: LivenessCheck
    private(set) var bestScore: Float?
    private var blink = BlinkDetector()
    private var turn = HeadTurnDetector()
    private var consecutiveMatches = 0
    private var everMatched = false

    init(threshold: Float, liveness: LivenessCheck) {
        self.threshold = threshold
        self.liveness = liveness
    }

    var isLive: Bool { liveness.isSatisfied(blinked: blink.hasBlinked, turned: turn.hasTurned) }

    mutating func add(_ frame: FrameObservation) -> Float? {
        guard case .face(let score, let eyeOpenness, let yaw) = frame else {
            consecutiveMatches = 0
            return nil
        }
        blink.add(openness: eyeOpenness)
        turn.add(yaw: yaw)
        bestScore = max(bestScore ?? score, score)
        consecutiveMatches = score >= threshold ? consecutiveMatches + 1 : 0
        let matched = consecutiveMatches >= Self.consecutiveFramesToMatch
        everMatched = everMatched || matched
        return matched && isLive ? score : nil
    }

    var failure: ScanFailure {
        guard bestScore != nil else { return .noFace }
        return everMatched ? .notLive : .noMatch
    }
}

enum ScanPhase: Equatable {
    case idle
    case scanning(started: Date)
    case matched(score: Float)
    case failed(ScanFailure)
    case typing
    case done
}
