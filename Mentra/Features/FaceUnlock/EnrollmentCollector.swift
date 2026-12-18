import Foundation

/// What the enrollment sheet asks the user to do next.
enum EnrollmentGuidance: Equatable {
    case findFace
    case moveCloser
    case openEyes
    case lookStraight
    case turnSlowly
    case done
}

/// Picks enrollment samples from camera frames: one looking straight at the camera first, then frames
/// whose pose differs from every sample so far, so the template covers the head moving in a small circle.
struct EnrollmentCollector {
    static let target = 15
    static let straightYaw = 0.08
    static let poseSpacing = 0.04
    /// A frame counts after this long even without a new pose, so enrollment always finishes.
    static let fallbackInterval: TimeInterval = 1.5
    /// Eyes count as open at this fraction of the widest they have been. The first frames only set that width.
    static let openEyesFraction = 0.7
    static let warmUpFrames = 3
    /// A frame less similar than this to the first sample shows someone else, or a bad detection.
    static let sameFaceSimilarity: Float = 0.3

    private(set) var samples: [FaceTemplate.Sample] = []
    private var widestEyes = 0.0
    private var framesSeen = 0
    private var lastAccepted: Date?

    var progress: Double { min(Double(samples.count) / Double(Self.target), 1) }
    var isComplete: Bool { samples.count >= Self.target }

    func template(at date: Date) -> FaceTemplate? {
        isComplete ? FaceTemplate(samples: samples, enrolledAt: date) : nil
    }

    mutating func add(_ reading: FrameReading, at time: Date) -> EnrollmentGuidance {
        guard !isComplete else { return .done }
        guard case .face(let sighting) = reading else { return reading.isTooSmall ? .moveCloser : .findFace }
        framesSeen += 1
        widestEyes = max(widestEyes, sighting.eyeOpenness)
        let stage: EnrollmentGuidance = samples.isEmpty ? .lookStraight : .turnSlowly
        guard framesSeen > Self.warmUpFrames else { return stage }
        guard sighting.eyeOpenness >= Self.openEyesFraction * widestEyes else { return .openEyes }
        if let first = samples.first {
            let sameFace = first.embedding.similarity(to: sighting.embedding) >= Self.sameFaceSimilarity
            let newPose = samples.allSatisfy { $0.pose.distance(to: sighting.pose) >= Self.poseSpacing }
            let waited = lastAccepted.map { time.timeIntervalSince($0) >= Self.fallbackInterval } ?? true
            if sameFace, newPose || waited { accept(sighting, at: time) }
        } else if abs(sighting.pose.yaw) <= Self.straightYaw {
            accept(sighting, at: time)
        }
        return isComplete ? .done : (samples.isEmpty ? .lookStraight : .turnSlowly)
    }

    private mutating func accept(_ sighting: FaceSighting, at time: Date) {
        samples.append(FaceTemplate.Sample(embedding: sighting.embedding, pose: sighting.pose))
        lastAccepted = time
    }
}

private extension FrameReading {
    var isTooSmall: Bool {
        if case .faceTooSmall = self { return true }
        return false
    }
}
