import Foundation

/// Why a scan, or the unlock after it, did not go through.
enum ScanFailure: Error, Equatable {
    /// No face large enough to trust was in view.
    case noFace
    /// The face matched, but the scan never saw the blink or head turn it requires.
    case notLive
    /// A face was in view but never matched on two frames in a row.
    case noMatch
    /// The camera or the face model would not start, or the camera delivered no frame.
    case cameraUnavailable
    /// The keychain did not hand over the saved password.
    case passwordUnavailable
    /// The lock screen went away, or the scan was cancelled, before the unlock finished.
    case interrupted
    /// Mentra typed the saved password and the Mac stayed locked. Mentra forgets the password then,
    /// so a stale one can never cost more than one failed login.
    case passwordRejected
}

/// One camera frame as the matching rule sees it.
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

/// What one scan has seen so far, and the rule that turns it into a match: the score is at or above the
/// threshold on two frames in a row, and liveness has passed.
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

    /// Adds the next frame. Returns its score when this frame completes a match.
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

    /// Why the scan failed, if it ends now.
    var failure: ScanFailure {
        guard bestScore != nil else { return .noFace }
        return everMatched ? .notLive : .noMatch
    }
}

/// The pill's scan, from the click to the typed password.
enum ScanPhase: Equatable {
    case idle
    case scanning(started: Date)
    case matched(score: Float)
    case failed(ScanFailure)
    case typing
    case done
}
